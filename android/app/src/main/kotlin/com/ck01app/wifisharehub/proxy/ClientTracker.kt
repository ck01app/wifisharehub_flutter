package com.ck01app.wifisharehub.proxy

import android.util.Log
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit

/**
 * 共用的活躍 Client 追蹤器。
 *
 * 設計目標：
 *   - HTTP proxy (NettyProxyServer) 與 SOCKS5 proxy (Socks5ProxyServer)
 *     共用同一個實例，讓 Active Client List 反映兩種協定的活動。
 *   - 以 IPv4 來源位址為 key，同一 IP 的多個連線自動聚合為一筆記錄
 *     （交接文件 Client List 決策 #5–#7）。
 *   - TTL 120 秒、清理間隔 30 秒，與先前行為完全一致。
 *
 * 執行緒安全：所有對外方法皆可由任意執行緒呼叫；
 * 內部使用 ConcurrentHashMap，record() 為高頻寫入路徑。
 */
class ClientTracker {

    companion object {
        private const val TAG = "ClientTracker"
        // 步驟十一調整：縮短 TTL 與清理間隔，讓 Client 斷線後 ~10–15 秒內從
        // Active Client List 消失。依據 iPhone 實測，行動裝置即使螢幕閒置仍會
        // 持續產生背景流量（APNs、mDNS、iCloud 等），因此短 TTL 不會造成閃爍。
        private const val TTL_MS = 10_000L
        private const val CLEANUP_INTERVAL_MS = 5_000L
    }

    private val registry = ConcurrentHashMap<String, Long>()
    private var cleanupExecutor: ScheduledExecutorService? = null

    /** 啟動背景清理排程。重複呼叫安全（第二次起為 no-op）。 */
    fun start() {
        if (cleanupExecutor != null) return
        val exec = Executors.newSingleThreadScheduledExecutor { r ->
            Thread(r, "proxy-client-cleanup").apply { isDaemon = true }
        }
        exec.scheduleAtFixedRate({
            try {
                val cutoff = System.currentTimeMillis() - TTL_MS
                registry.entries.removeIf { it.value < cutoff }
            } catch (e: Exception) {
                Log.e(TAG, "Client cleanup failed", e)
            }
        }, CLEANUP_INTERVAL_MS, CLEANUP_INTERVAL_MS, TimeUnit.MILLISECONDS)
        cleanupExecutor = exec
    }

    /** 停止清理排程並清空 registry。 */
    fun stop() {
        cleanupExecutor?.shutdownNow()
        cleanupExecutor = null
        registry.clear()
    }

    /**
     * 記錄某個 IPv4 來源的活動時間。
     *
     * 呼叫端負責過濾非 IPv4（IPv6）位址；本方法不檢查。
     * 對同一 IP 的高頻呼叫只會覆寫 lastSeen，符合交接文件決策 #7 的語義
     * （「正在使用代理的客戶端」而非連線數統計）。
     */
    fun record(ip: String) {
        registry[ip] = System.currentTimeMillis()
    }

    /**
     * 回傳目前仍活躍的 Client 列表（已過濾 TTL、依 lastSeen 降序）。
     * 每筆包含 "ip" (String) 與 "lastSeenEpochMs" (Long)。
     * 格式與重構前 NettyProxyServer.getClients() 完全相同，
     * Dart 端 MethodChannelProxyService._parseClients 無需修改。
     */
    fun getClients(): List<Map<String, Any>> {
        val now = System.currentTimeMillis()
        return registry.entries
            .filter { now - it.value <= TTL_MS }
            .sortedByDescending { it.value }
            .map { mapOf("ip" to it.key, "lastSeenEpochMs" to it.value) }
    }
}