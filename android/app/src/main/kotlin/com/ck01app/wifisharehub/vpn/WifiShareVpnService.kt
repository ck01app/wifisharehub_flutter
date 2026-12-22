package com.ck01app.wifisharehub.vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.VpnService
import android.net.IpPrefix
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.util.Log
import java.io.File
import java.net.InetAddress

/**
 * 客戶端本地 VPN 服務（步驟十一 Sub-step 6）。
 *
 * 語義：捕捉本機所有 App 流量並重導向至 Host 的 SOCKS5 代理（1080）。
 * 本服務不建立對外隧道，出口路徑完全由 Host 決定。
 *
 * 原生層：hev-socks5-tunnel 2.20.0。JNI 方法由 hev-jni.c 的 JNI_OnLoad
 * 以 RegisterNatives 綁定到本類別（見 CMakeLists.txt 的 PKGNAME/CLSNAME）。
 *
 * 注意（HyperOS 2 / Android 14）：VpnService 若不是前台服務會被系統在
 * 約 1 秒內銷毀，因此 startTunnel() 一開頭即 startForeground()。
 */
class WifiShareVpnService : VpnService() {

    companion object {
        private const val TAG = "WifiShareVpnService"

        const val ACTION_START = "com.ck01app.wifisharehub.vpn.START"
        const val ACTION_STOP = "com.ck01app.wifisharehub.vpn.STOP"
        const val EXTRA_HOST_IP = "hostIp"
        const val EXTRA_SOCKS5_PORT = "socks5Port"

        const val DEFAULT_SOCKS5_PORT = 1080
        /** 必須與 YAML 的 tunnel.ipv4 完全一致，否則隧道會秒退。 */
        const val TUN_ADDRESS = "10.0.0.2"
        const val TUN_PREFIX_LENGTH = 32
        const val TUN_MTU = 1500
        private const val TUN_DNS = "8.8.8.8"
        private const val SESSION_NAME = "Wifi Share Hub"
        private const val CONFIG_FILE_NAME = "vpn-config.yml"
        private const val LOG_FILE_NAME = "vpn-tunnel.log"

        private const val CHANNEL_ID = "wifishare_vpn_tunnel"
        private const val NOTIFICATION_ID = 4201

        /** 狀態事件回呼：(state, detail)。由 MainActivity 設定。 */
        @Volatile
        var statusListener: ((String, String?) -> Unit)? = null

        /** 隧道是否已確認運行中。 */
        @Volatile
        var isActive: Boolean = false
            private set

        private val mainHandler = Handler(Looper.getMainLooper())

        fun start(context: Context, hostIp: String, socks5Port: Int) {
            val intent = Intent(context, WifiShareVpnService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_HOST_IP, hostIp)
                putExtra(EXTRA_SOCKS5_PORT, socks5Port)
            }
            context.startService(intent)
        }

        fun stop(context: Context) {
            val intent = Intent(context, WifiShareVpnService::class.java).apply {
                action = ACTION_STOP
            }
            context.startService(intent)
        }

        private fun emit(state: String, detail: String? = null) {
            mainHandler.post { statusListener?.invoke(state, detail) }
        }
    }

    private var tunInterface: ParcelFileDescriptor? = null
    private var nativeLoaded = false
    private var startPending = false
    private var foregroundStarted = false

    // ── JNI（由 hev-jni.c 的 JNI_OnLoad 綁定）──────────────────────────────
    private external fun TProxyStartService(configPath: String, fd: Int): Boolean
    private external fun TProxyStopService(): Boolean
    private external fun TProxyIsRunning(): Boolean
    private external fun TProxyGetStats(): LongArray

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> {
                val hostIp = intent.getStringExtra(EXTRA_HOST_IP)
                val port = intent.getIntExtra(EXTRA_SOCKS5_PORT, DEFAULT_SOCKS5_PORT)
                if (hostIp.isNullOrBlank()) {
                    Log.e(TAG, "Missing hostIp; refusing to start tunnel")
                    emit("failed", "badArgs")
                    stopSelf()
                } else {
                    startTunnel(hostIp, port)
                }
            }
            ACTION_STOP -> stopTunnel()
        }
        return START_NOT_STICKY
    }

    private fun startTunnel(hostIp: String, socks5Port: Int) {
        if (isActive || startPending) {
            Log.w(TAG, "Tunnel already active or starting; ignoring start")
            return
        }
        startPending = true

        // HyperOS / Android 14：VpnService 不是前台服務會被約 1 秒內銷毀。
        // 先升前台，再進行任何建立 TUN 的動作。
        promoteToForeground()

        emit("connecting")

        // 1) 建立系統 TUN（授權已由 MainActivity 的 VpnService.prepare 取得）
        val builder = Builder()
            .setSession(SESSION_NAME)
            .setMtu(TUN_MTU)
            .addAddress(TUN_ADDRESS, TUN_PREFIX_LENGTH)
            .addRoute("0.0.0.0", 0)
            .addDnsServer(TUN_DNS)
            .setBlocking(true)

        // 硬排除：發往 Host SOCKS5 的流量完全不進 TUN，避免路由迴圈。
        // API 33+ 才有 excludeRoute；Redmi Note 11T Pro 是 Android 14，支援。
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                builder.excludeRoute(IpPrefix(InetAddress.getByName(hostIp), 32))
                Log.d(TAG, "excludeRoute added for $hostIp/32")
            } else {
                Log.w(TAG, "excludeRoute unavailable on API ${Build.VERSION.SDK_INT}")
            }
        } catch (e: Exception) {
            Log.w(TAG, "excludeRoute failed", e)
        }

        val pfd = try {
            builder.establish()
        } catch (e: Exception) {
            Log.e(TAG, "establish() threw", e)
            null
        }
        if (pfd == null) {
            // 使用者未同意、或系統拒絕建立介面
            Log.e(TAG, "establish() returned null")
            failAndCleanup()
            return
        }
        tunInterface = pfd

        // 2) 寫入 YAML（tunnel.ipv4 / tunnel.mtu 必須與 Builder 一致）
        val configFile = try {
            writeConfig(hostIp, socks5Port)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to write config", e)
            failAndCleanup()
            return
        }

        // 3) 載入 .so 並啟動 native 隧道（背景執行緒，立即返回）
        try {
            ensureNativeLoaded()
            if (!TProxyStartService(configFile.absolutePath, pfd.fd)) {
                Log.e(TAG, "TProxyStartService returned false")
                failAndCleanup()
                return
            }
        } catch (e: UnsatisfiedLinkError) {
            Log.e(TAG, "Native library load failed (JNI_OnLoad 目標類別不符?)", e)
            failAndCleanup()
            return
        } catch (e: Exception) {
            Log.e(TAG, "Native start threw", e)
            failAndCleanup()
            return
        }

        // 4) 確認隧道執行緒沒有秒退：設定檔錯誤時 hev 會立即結束且無任何 UI 訊號
        mainHandler.postDelayed({
            if (!startPending) return@postDelayed
            val running = try {
                TProxyIsRunning()
            } catch (_: Throwable) {
                false
            }
            if (running) {
                startPending = false
                isActive = true
                Log.d(TAG, "Tunnel active -> $hostIp:$socks5Port")
                emit("active")
            } else {
                Log.e(
                    TAG,
                    "Tunnel exited immediately; check tunnel.ipv4/mtu " +
                            "and ${File(filesDir, LOG_FILE_NAME).absolutePath}",
                )
                failAndCleanup()
            }
        }, 300)
    }

    private fun failAndCleanup() {
        startPending = false
        isActive = false
        try {
            if (nativeLoaded) TProxyStopService()
        } catch (_: Throwable) {
        }
        try {
            tunInterface?.close()
        } catch (_: Exception) {
        }
        tunInterface = null
        stopForegroundCompat()
        emit("failed", "tunnelFailed")
        stopSelf()
    }

    private fun stopTunnel(terminalState: String? = "stopped") {
        startPending = false
        val wasRunning = isActive
        isActive = false
        // 先停原生執行緒（它仍持有 TUN fd），再關閉 fd
        try {
            if (nativeLoaded) TProxyStopService()
        } catch (e: Throwable) {
            Log.w(TAG, "TProxyStopService failed", e)
        }
        try {
            tunInterface?.close()
        } catch (_: Exception) {
        }
        tunInterface = null
        stopForegroundCompat()
        if (terminalState != null && wasRunning) emit(terminalState)
        stopSelf()
    }

    /**
     * 系統撤銷（使用者從設定關閉 VPN、或其他 App 啟動 VPN）。
     * 此處不做 UI 導航，只發事件；級聯清理由 Connecting 頁處理（Sub-step 7）。
     */
    override fun onRevoke() {
        Log.w(TAG, "onRevoke: tunnel revoked by system")
        stopTunnel(terminalState = "revoked")
    }

    override fun onDestroy() {
        startPending = false
        if (isActive) {
            try {
                if (nativeLoaded) TProxyStopService()
            } catch (_: Throwable) {
            }
        }
        isActive = false
        try {
            tunInterface?.close()
        } catch (_: Exception) {
        }
        tunInterface = null
        stopForegroundCompat()
        super.onDestroy()
    }

    private fun ensureNativeLoaded() {
        if (nativeLoaded) return
        System.loadLibrary("wifishare_vpn")
        nativeLoaded = true
    }

    // ── 前台服務與通知 ────────────────────────────────────────────────
    private fun promoteToForeground() {
        if (foregroundStarted) return
        try {
            ensureNotificationChannel()
            val notification = buildNotification()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            foregroundStarted = true
        } catch (e: Exception) {
            // 前台升級失敗不應阻塞隧道；記錄後繼續。
            Log.w(TAG, "startForeground failed; tunnel may be reclaimed by OS", e)
        }
    }

    private fun stopForegroundCompat() {
        if (!foregroundStarted) return
        try {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } catch (_: Exception) {
        }
        foregroundStarted = false
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(NotificationManager::class.java)
        if (nm.getNotificationChannel(CHANNEL_ID) == null) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "VPN Tunnel",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Shown while the local all-app tunnel is active."
                setShowBadge(false)
            }
            nm.createNotificationChannel(channel)
        }
    }

    @Suppress("DEPRECATION")
    private fun buildNotification(): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this)
        }
        return builder
            .setContentTitle("Wifi Share Hub")
            .setContentText("All-app tunnel active")
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .build()
    }

    /**
     * 產生 hev-socks5-tunnel 的 YAML 設定。
     * tunnel.ipv4 / tunnel.mtu 必須與上方 Builder 的值一致——不一致時隧道
     * 會在數毫秒內結束，且不會有任何 Android 層錯誤訊息。
     */
    private fun writeConfig(hostIp: String, socks5Port: Int): File {
        val configFile = File(filesDir, CONFIG_FILE_NAME)
        val logFile = File(filesDir, LOG_FILE_NAME)
        val yaml = buildString {
            appendLine("tunnel:")
            appendLine("  name: tun0")
            appendLine("  mtu: $TUN_MTU")
            appendLine("  ipv4: $TUN_ADDRESS")
            appendLine("  icmp: 'off'")
            appendLine("socks5:")
            appendLine("  address: $hostIp")
            appendLine("  port: $socks5Port")
            appendLine("  udp: 'udp'")
            appendLine("misc:")
            appendLine("  log-file: ${logFile.absolutePath}")
            appendLine("  log-level: debug")
            appendLine("  connect-timeout: 10000")
        }
        configFile.writeText(yaml)
        return configFile
    }
}