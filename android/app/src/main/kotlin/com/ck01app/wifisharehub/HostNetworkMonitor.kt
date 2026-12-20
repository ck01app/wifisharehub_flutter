package com.ck01app.wifisharehub

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.util.Log

/**
 * 監控 Host 裝置是否正在使用 VPN 作為其網際網路出口。
 *
 * 判定原則：
 *   - 只要 ConnectivityManager 中存在任一帶有 TRANSPORT_VPN 的 Network，
 *     即視為 vpnActive = true。
 *   - 不要求 NET_CAPABILITY_VALIDATED：使用者開啟 VPN 的那一刻，
 *     UI 就應該反映「VPN 已開啟」，即使 VPN 伺服器還在連線中。
 *     若 VPN 實際上無法上網，那是 VPN App 的問題，非本 App 的責任。
 *   - 涵蓋 full-tunnel（如 Clash、v2rayNG 的 TUN 模式）與
 *     split-tunnel（僅部分 App 走 VPN）兩種情境，符合一般使用者
 *     對「我開了 VPN」的認知。
 *
 * 生命週期：
 *   - 由 ProxyService 在 startProxy 時建立並 start()。
 *   - 由 ProxyService 在 stopProxy 時 stop()。
 *   - 變更以回呼方式即時通知呼叫端，避免輪詢。
 *
 * 執行緒：所有 callback 由 ConnectivityManager 在 Binder 執行緒回呼，
 * 呼叫端應確保其處理邏輯為執行緒安全（ProxyService 使用 @Volatile）。
 */
class HostNetworkMonitor(
    context: Context,
    private val onVpnStateChanged: (Boolean) -> Unit,
) {
    companion object {
        private const val TAG = "HostNetworkMonitor"
    }

    private val appContext = context.applicationContext
    private val cm =
        appContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager

    private var callback: ConnectivityManager.NetworkCallback? = null

    @Volatile
    var vpnActive: Boolean = false
        private set

    fun start() {
        if (callback != null) return

        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                refresh(trigger = true)
            }

            override fun onLost(network: Network) {
                refresh(trigger = true)
            }

            override fun onCapabilitiesChanged(
                network: Network,
                caps: NetworkCapabilities,
            ) {
                refresh(trigger = true)
            }
        }
        callback = cb

        try {
            cm.registerNetworkCallback(
                NetworkRequest.Builder()
                    .addTransportType(NetworkCapabilities.TRANSPORT_VPN)
                    .build(),
                cb,
            )
        } catch (e: Exception) {
            Log.e(TAG, "registerNetworkCallback failed", e)
        }

        // 初始狀態查詢：registerNetworkCallback 只保證「未來」的變更，
        // 若 VPN 在 start() 之前就已開啟，需要主動查詢一次。
        refresh(trigger = true)
    }

    fun stop() {
        callback?.let {
            try {
                cm.unregisterNetworkCallback(it)
            } catch (_: Exception) {
                // 已被系統解除註冊（例如程序重啟）— 忽略
            }
        }
        callback = null

        if (vpnActive) {
            vpnActive = false
            onVpnStateChanged(false)
        }
    }

    private fun refresh(trigger: Boolean) {
        val newValue = try {
            cm.allNetworks.any { network ->
                val caps = cm.getNetworkCapabilities(network) ?: return@any false
                caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
            }
        } catch (e: Exception) {
            Log.e(TAG, "allNetworks enumeration failed", e)
            return
        }

        if (newValue != vpnActive) {
            vpnActive = newValue
            Log.d(TAG, "VPN state changed: $newValue")
            if (trigger) onVpnStateChanged(newValue)
        }
    }
}