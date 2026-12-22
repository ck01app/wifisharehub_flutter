package com.ck01app.wifisharehub

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import java.net.Inet4Address

class HotspotManager(private val context: Context) {
    private val TAG = "HotspotManager"
    private var reservation: WifiManager.LocalOnlyHotspotReservation? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private var detectedHotspotIp: String? = null

    data class HotspotInfo(val ssid: String, val password: String, val ip: String)

    fun startHotspot(onResult: (HotspotInfo?, Exception?) -> Unit) {
        val wifiManager = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        val connectivityManager = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val mainHandler = Handler(Looper.getMainLooper())
        detectedHotspotIp = null

        // 获取当前 Wi-Fi (wlan0) 的 IP，用于排除
        val wlanIp = getInterfaceIp("wlan0")

        // 构建 NetworkRequest：只需匹配 Wi-Fi 传输类型即可
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .build()

        networkCallback = object : ConnectivityManager.NetworkCallback() {
            override fun onLinkPropertiesChanged(network: Network, linkProperties: LinkProperties) {
                val ip = linkProperties.linkAddresses
                    .firstOrNull { it.address is Inet4Address }
                    ?.address?.hostAddress
                if (ip != null && ip != wlanIp && !ip.startsWith("10.")) {
                    // 如果热点网段本身就是 10.x，可以注释掉这行或调整判断逻辑
                    detectedHotspotIp = ip
                }
            }
        }

        try {
            connectivityManager.registerNetworkCallback(request, networkCallback!!)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to register network callback", e)
        }

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                wifiManager.startLocalOnlyHotspot(object : WifiManager.LocalOnlyHotspotCallback() {
                    override fun onStarted(res: WifiManager.LocalOnlyHotspotReservation) {
                        reservation = res
                        var ssid = "Unknown"
                        var password = ""

                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            val config = res.softApConfiguration
                            ssid = config.ssid?.replace("\"", "") ?: "Unknown"
                            password = config.passphrase ?: ""
                        } else {
                            @Suppress("DEPRECATION")
                            val config = res.wifiConfiguration
                            ssid = config?.SSID?.replace("\"", "") ?: "Unknown"
                            @Suppress("DEPRECATION")
                            password = config?.preSharedKey?.replace("\"", "") ?: ""
                        }

                        // 延迟 2 秒，确保 NetworkCallback 有时间拿到 IP
                        mainHandler.postDelayed({
                            val ip = detectedHotspotIp ?: getHotspotIpPolling(wlanIp)
                            Log.d(TAG, "Hotspot started: SSID=$ssid, Password=$password, IP=$ip")
                            onResult(HotspotInfo(ssid, password, ip), null)
                        }, 2000)
                    }

                    override fun onFailed(reason: Int) {
                        Log.e(TAG, "Failed to start hotspot: $reason")
                        cleanupNetworkCallback(connectivityManager)
                        onResult(null, Exception("Hotspot start failed with reason: $reason"))
                    }

                    override fun onStopped() {
                        Log.d(TAG, "Hotspot stopped")
                    }
                }, mainHandler)
            } else {
                onResult(null, Exception("Android version < 8.0 not supported"))
            }
        } catch (e: Exception) {
            Log.e(TAG, "Exception starting hotspot", e)
            cleanupNetworkCallback(connectivityManager)
            onResult(null, e)
        }
    }

    fun stopHotspot() {
        reservation?.close()
        reservation = null
        val connectivityManager = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        cleanupNetworkCallback(connectivityManager)
    }

    private fun cleanupNetworkCallback(cm: ConnectivityManager) {
        networkCallback?.let {
            try { cm.unregisterNetworkCallback(it) } catch (_: Exception) {}
        }
        networkCallback = null
    }

    private fun getInterfaceIp(interfaceName: String): String? {
        try {
            val ni = java.net.NetworkInterface.getByName(interfaceName) ?: return null
            for (addr in ni.inetAddresses) {
                if (addr is Inet4Address && !addr.isLoopbackAddress) {
                    return addr.hostAddress
                }
            }
        } catch (e: Exception) {
            Log.e(TAG, "Error getting IP for $interfaceName", e)
        }
        return null
    }

    private fun getHotspotIpPolling(wlanIp: String?): String {
        for (i in 0 until 10) {
            try {
                val interfaces = java.net.NetworkInterface.getNetworkInterfaces()
                for (ni in interfaces) {
                    if (ni.isLoopback || !ni.isUp) continue
                    // 修改为：同时排除 tun 和 ppp 等 VPN 接口
                    if (ni.name.startsWith("wlan0") || ni.name.startsWith("ccmni") ||
                        ni.name.startsWith("rmnet") || ni.name.startsWith("tun") ||
                        ni.name.startsWith("ppp")) continue
                    for (addr in ni.inetAddresses) {
                        if (addr is Inet4Address && !addr.isLoopbackAddress) {
                            val ip = addr.hostAddress ?: continue
                            if (ip != wlanIp) {
                                Log.d(TAG, "Polling found IP: $ip on ${ni.name}")
                                return ip
                            }
                        }
                    }
                }
            } catch (e: Exception) {
                Log.e(TAG, "Polling error", e)
            }
            try { Thread.sleep(500) } catch (_: InterruptedException) {}
        }
        Log.w(TAG, "Polling failed to find hotspot IP")
        return ""
    }
}