package com.ck01app.wifisharehub

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiConfiguration
import android.net.wifi.WifiManager
import android.net.wifi.WifiNetworkSpecifier
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.annotation.RequiresApi
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Client Wi-Fi 自動加入管理器。
 *
 * API 29+ ：WifiNetworkSpecifier（App-scoped 連線，需系統對話框批准）
 * API 24–28：WifiManager.addNetwork（裝置層級）
 *
 * 執行緒模型：所有對外回呼（onResult）一律在主執行緒被呼叫。
 *
 * 與 Dart 端的介面：
 *   - join(ssid, password) → 回傳 "success" / "userDenied" / "invalidCredentials"
 *                              / "timeout" / "unknown"
 *   - forget(ssid)          → 回傳 "success" / "forgetFailed"
 *
 * 注意：
 *   1. API 29+ 為 App-scoped 連線，只有本 App 會走此 Wi-Fi；
 *      其他 App 要到步驟十一 VpnService 才會被導向 Host。
 *   2. onAvailable 後立即 bindProcessToNetwork(network)，讓 Dart 端
 *      Socket.connect 能路由到此 Wi-Fi（否則可能走 cellular 導致失敗）。
 *   3. 認證失敗時 API 29+ 仍可能先觸發 onAvailable 再 onLost，
 *      由 Dart 層的 Proxy 可達性檢查作為最終防線。
 */
class WifiJoinManager(context: Context) {

    private val appContext: Context = context.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile private var activeCallback: ConnectivityManager.NetworkCallback? = null
    @Volatile private var pendingJoinResult: ((String) -> Unit)? = null
    @Volatile private var joinGeneration: Long = 0L
    /** 步驟十一 Sub-step 7：已加入的 Wi-Fi 在連線期間中斷時回呼。 */
    @Volatile var onWifiLost: (() -> Unit)? = null

    fun join(ssid: String, password: String, onResult: (String) -> Unit) {
        // 若前次 join 未完成，先回報 unknown，避免 Flutter Future 永久卡死
        pendingJoinResult?.invoke("unknown")

        val gen = ++joinGeneration
        pendingJoinResult = onResult

        // 先清掉先前的 callback，避免累積
        cancelActive()

        // 以 generation 包裹，避免舊 callback 在 join 重入時重複回報
        val safeOnResult: (String) -> Unit = { code ->
            if (gen == joinGeneration) {
                pendingJoinResult = null
                onResult(code)
            }
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            joinModern(ssid, password, safeOnResult)
        } else {
            joinLegacy(ssid, password, safeOnResult)
        }
    }

    fun forget(ssid: String, onResult: (String) -> Unit) {
        cancelActive()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            // Specifier 連線由 unregisterNetworkCallback 自動釋放
            onResult("success")
            return
        }

        // API 24–28：移除 WifiConfiguration
        try {
            @Suppress("DEPRECATION")
            val wifiManager = appContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            @Suppress("DEPRECATION")
            val configured = wifiManager.configuredNetworks ?: emptyList()
            val quoted = "\"$ssid\""
            var removed = false
            for (conf in configured) {
                if (conf.SSID == quoted) {
                    @Suppress("DEPRECATION")
                    wifiManager.removeNetwork(conf.networkId)
                    removed = true
                }
            }
            if (removed) {
                @Suppress("DEPRECATION")
                wifiManager.saveConfiguration()
            }
            onResult("success")
        } catch (_: Exception) {
            onResult("forgetFailed")
        }
    }

    private fun cancelActive() {
        val cm = appContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        // 解除 process 綁定（若先前有）
        try {
            cm.bindProcessToNetwork(null)
        } catch (_: Exception) {
        }
        // 步驟十一 Sub-step 7：先清空 activeCallback 再 unregister，
        // 避免 unregister 觸發的 onLost 被誤判為「連線中斷」。
        val cb = activeCallback
        activeCallback = null
        if (cb != null) {
            try {
                cm.unregisterNetworkCallback(cb)
            } catch (_: Exception) {
            }
        }
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun joinModern(
        ssid: String,
        password: String,
        onResult: (String) -> Unit,
    ) {
        val cm = appContext.getSystemService(Context.CONNECTIVITY_SERVICE)
                as ConnectivityManager

        val specifierBuilder = WifiNetworkSpecifier.Builder().setSsid(ssid)
        if (password.isNotEmpty()) {
            specifierBuilder.setWpa2Passphrase(password)
        }
        val specifier = specifierBuilder.build()

        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            // Host 熱點通常無直接上網，移除 INTERNET 需求才不會被系統過濾掉
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .setNetworkSpecifier(specifier)
            .build()

        val completed = AtomicBoolean(false)

        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                if (!completed.compareAndSet(false, true)) return
                // 綁定 process，讓 Dart 端 Socket.connect 走此 Wi-Fi
                try {
                    cm.bindProcessToNetwork(network)
                } catch (_: Exception) {
                }
                mainHandler.post { onResult("success") }
            }

            override fun onUnavailable() {
                if (!completed.compareAndSet(false, true)) return
                activeCallback = null
                // 涵蓋使用者拒絕、對話框取消、SSID 不存在、逾時等情況
                mainHandler.post { onResult("userDenied") }
            }

            override fun onLost(network: Network) {
                // 步驟十一 Sub-step 7：連線中斷 → 通知 Dart 做級聯清理。
                // 主動 forget 時 cancelActive() 已先將 activeCallback 設為 null。
                if (activeCallback === this) {
                    activeCallback = null
                    mainHandler.post { onWifiLost?.invoke() }
                }
            }
        }

        activeCallback = callback

        try {
            // 30 秒逾時；逾時會觸發 onUnavailable
            cm.requestNetwork(request, callback, 30_000)
        } catch (_: Exception) {
            activeCallback = null
            completed.set(true)
            mainHandler.post { onResult("unknown") }
        }
    }

    @Suppress("DEPRECATION")
    private fun joinLegacy(
        ssid: String,
        password: String,
        onResult: (String) -> Unit,
    ) {
        val wifiManager = appContext.getSystemService(Context.WIFI_SERVICE)
                as WifiManager
        val cm = appContext.getSystemService(Context.CONNECTIVITY_SERVICE)
                as ConnectivityManager

        val conf = WifiConfiguration().apply {
            SSID = "\"$ssid\""
            if (password.isNotEmpty()) {
                preSharedKey = "\"$password\""
                allowedKeyManagement.set(WifiConfiguration.KeyMgmt.WPA_PSK)
            } else {
                allowedKeyManagement.set(WifiConfiguration.KeyMgmt.NONE)
            }
        }

        val netId = try {
            wifiManager.addNetwork(conf)
        } catch (_: Exception) {
            mainHandler.post { onResult("unknown") }
            return
        }

        if (netId == -1) {
            mainHandler.post { onResult("invalidCredentials") }
            return
        }

        val completed = AtomicBoolean(false)
        val targetQuoted = "\"$ssid\""

        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                if (completed.get()) return
                val currentSsid = try {
                    wifiManager.connectionInfo?.ssid ?: ""
                } catch (_: Exception) {
                    ""
                }
                if (currentSsid == targetQuoted) {
                    if (!completed.compareAndSet(false, true)) return
                    mainHandler.post { onResult("success") }
                }
            }

            override fun onLost(network: Network) {
                // 步驟十一 Sub-step 7：目標網路中斷。
                if (completed.get() && activeCallback === this) {
                    val currentSsid = try {
                        wifiManager.connectionInfo?.ssid ?: ""
                    } catch (_: Exception) {
                        ""
                    }
                    if (currentSsid != targetQuoted) {
                        activeCallback = null
                        mainHandler.post { onWifiLost?.invoke() }
                    }
                }
            }
        }

        activeCallback = callback

        try {
            cm.registerNetworkCallback(
                NetworkRequest.Builder()
                    .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                    .build(),
                callback,
            )
        } catch (_: Exception) {
            activeCallback = null
            mainHandler.post { onResult("unknown") }
            return
        }

        val enabled = try {
            wifiManager.enableNetwork(netId, true)
        } catch (_: Exception) {
            false
        }

        if (!enabled) {
            try { cm.unregisterNetworkCallback(callback) } catch (_: Exception) { }
            activeCallback = null
            completed.set(true)
            mainHandler.post { onResult("unknown") }
            return
        }

        wifiManager.reconnect()

        // 15 秒連線逾時
        mainHandler.postDelayed({
            if (completed.compareAndSet(false, true)) {
                try { cm.unregisterNetworkCallback(callback) } catch (_: Exception) { }
                activeCallback = null
                onResult("timeout")
            }
        }, 15_000)
    }
}