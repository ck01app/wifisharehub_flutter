package com.ck01app.wifisharehub

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.Network
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.app.NotificationCompat
import com.ck01app.wifisharehub.proxy.ClientTracker
import com.ck01app.wifisharehub.proxy.NettyProxyServer
import com.ck01app.wifisharehub.proxy.Socks5ProxyServer

class ProxyService : Service() {

    companion object {
        const val ACTION_START = "com.ck01app.wifisharehub.proxy.START"
        const val ACTION_STOP = "com.ck01app.wifisharehub.proxy.STOP"
        const val EXTRA_PORT = "port"
        const val CHANNEL_ID = "proxy_service_channel"
        const val NOTIFICATION_ID = 1001
        private const val SOCKS5_PORT = 1080

        @Volatile var isRunning: Boolean = false
            private set
        @Volatile var actualPort: Int? = null
            private set

        // 保存熱點資訊供 MethodChannel 查詢
        @Volatile var hotspotSsid: String? = null
        @Volatile var hotspotPassword: String? = null
        @Volatile var hotspotIp: String? = null

        // 步驟十一：Host 是否使用 VPN 作為出口。
        @Volatile var vpnActive: Boolean = false
            private set

        // 目前運行中的 Client 追蹤器，供 MainActivity.getStatus 查詢 clients。
        @Volatile var activeTracker: ClientTracker? = null
            private set
    }

    private var proxyServer: NettyProxyServer? = null
    private var socks5Server: Socks5ProxyServer? = null
    private var clientTracker: ClientTracker? = null
    private var hotspotManager: HotspotManager? = null
    private var hostNetworkMonitor: HostNetworkMonitor? = null
    private var processBoundToHotspot: Boolean = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> {
                val port = intent.getIntExtra(EXTRA_PORT, 8080)
                startProxy(port)
            }
            ACTION_STOP -> {
                stopProxy()
                stopSelf()
            }
        }
        return START_NOT_STICKY
    }

    private fun startProxy(port: Int) {
        if (isRunning) return
        try {
            val notification = buildNotification()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            val tracker = ClientTracker().also { it.start() }
            clientTracker = tracker
            hostNetworkMonitor = HostNetworkMonitor(applicationContext) { isVpn ->
                vpnActive = isVpn
            }.also { it.start() }
            hotspotManager = HotspotManager(applicationContext)
            hotspotManager?.startHotspot { info, error ->
                if (error != null) {
                    Log.e("ProxyService", "Hotspot failed", error)
                    stopForeground(STOP_FOREGROUND_REMOVE)
                    stopSelf()
                    return@startHotspot
                }
                if (info != null) {
                    hotspotSsid = info.ssid
                    hotspotPassword = info.password
                    hotspotIp = info.ip

                    // 步驟十一：把進程默認網路綁到熱點（ap0），讓 inbound socket
                    // 的回復包走熱點接口而不是 activeNetwork。
                    val hotspotNetwork = bindProcessToHotspotNetwork(info.ip)

                    // 熱點啟動成功後，再啟動 Netty
                    val server = NettyProxyServer(applicationContext, tracker)
                    val ok = server.start(port)
                    if (ok) {
                        proxyServer = server
                        // 步驟十一 Sub-step 6：啟動 SOCKS5（Client 本地 VPN 的上游）。
                        // 與 Netty 共用同一個 EventLoopGroup 與 ClientTracker。
                        val group = server.sharedEventLoopGroup
                        if (group == null) {
                            Log.e("ProxyService", "No shared EventLoopGroup; SOCKS5 not started")
                        } else {
                            val socks = Socks5ProxyServer(
                                eventLoopGroup = group,
                                clientTracker = tracker,
                                bindIp = "0.0.0.0",
                                bindPort = SOCKS5_PORT,
                                context = applicationContext,
                            )
                            if (socks.start()) {
                                socks5Server = socks
                                Log.d("ProxyService", "SOCKS5 started on ${info.ip}:$SOCKS5_PORT")
                            } else {
                                Log.e("ProxyService", "SOCKS5 start failed; client VPN will not work")
                            }
                        }
                        activeTracker = tracker
                        isRunning = true
                        actualPort = port
                        Log.d(
                            "ProxyService",
                            "Proxy & Hotspot fully started (hotspot network bound=$processBoundToHotspot)"
                        )
                    } else {
                        Log.e("ProxyService", "Netty start failed")
                        stopForeground(STOP_FOREGROUND_REMOVE)
                        stopSelf()
                    }
                }
            }
        } catch (e: Exception) {
            Log.e("ProxyService", "Exception starting proxy", e)
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
        }
    }

    /**
     * 將進程默認網路綁定到熱點（ap0）的 Network，並返回該 Network。
     * 遍歷所有 network 的 LinkProperties，找到與 hotspotIp 對應的那個 network。
     * 找不到時只記錄 warning，不阻塞後續流程。
     */
    private fun bindProcessToHotspotNetwork(hotspotIp: String): Network? {
        try {
            val cm = applicationContext.getSystemService(
                Context.CONNECTIVITY_SERVICE
            ) as ConnectivityManager
            val hotspotNetwork = findHotspotNetwork(cm, hotspotIp)
            if (hotspotNetwork == null) {
                Log.w(
                    "ProxyService",
                    "hotspot network not found for $hotspotIp; " +
                            "inbound replies may route via activeNetwork"
                )
                return null
            }
            val bound = cm.bindProcessToNetwork(hotspotNetwork)
            if (bound) {
                processBoundToHotspot = true
                Log.d("ProxyService", "bindProcessToNetwork(hotspot $hotspotIp) -> true")
            } else {
                Log.w("ProxyService", "bindProcessToNetwork(hotspot $hotspotIp) -> false")
            }
            return hotspotNetwork
        } catch (e: Exception) {
            Log.w("ProxyService", "bindProcessToHotspotNetwork failed", e)
            return null
        }
    }

    /**
     * 遍歷所有 Network，找到 LinkAddress 包含 hotspotIp 的那個。
     */
    private fun findHotspotNetwork(cm: ConnectivityManager, hotspotIp: String): Network? {
        return try {
            for (network in cm.allNetworks) {
                val lp = cm.getLinkProperties(network) ?: continue
                for (addr in lp.linkAddresses) {
                    if (addr.address.hostAddress == hotspotIp) {
                        return network
                    }
                }
            }
            null
        } catch (e: Exception) {
            Log.w("ProxyService", "findHotspotNetwork failed", e)
            null
        }
    }

    private fun stopProxy() {
        hotspotManager?.stopHotspot()
        hotspotManager = null
        hotspotSsid = null
        hotspotPassword = null
        hotspotIp = null
        activeTracker = null
        // 步驟十一 Sub-step 6：Socks5 與 Netty 共用 EventLoopGroup，必須先停 Socks5
        socks5Server?.stop()
        socks5Server = null
        proxyServer?.stop()
        proxyServer = null
        clientTracker?.stop()
        clientTracker = null
        hostNetworkMonitor?.stop()
        hostNetworkMonitor = null
        vpnActive = false
        // 步驟十一：解除進程默認網路的熱點綁定
        if (processBoundToHotspot) {
            try {
                val cm = applicationContext.getSystemService(
                    Context.CONNECTIVITY_SERVICE
                ) as ConnectivityManager
                cm.bindProcessToNetwork(null)
                Log.d("ProxyService", "bindProcessToNetwork(null) restored")
            } catch (e: Exception) {
                Log.w("ProxyService", "bindProcessToNetwork(null) failed", e)
            }
            processBoundToHotspot = false
        }
        isRunning = false
        actualPort = null
        stopForeground(STOP_FOREGROUND_REMOVE)
    }

    override fun onDestroy() {
        stopProxy()
        super.onDestroy()
    }

    private fun buildNotification(): Notification {
        val stopIntent = Intent(this, ProxyService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPending = PendingIntent.getService(
            this,
            1,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Wifi Share Hub")
            .setContentText("Local proxy is running")
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setOngoing(true)
            .addAction(0, "Stop", stopPending)
            .build()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Proxy Service",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Shows local proxy running status"
            }
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.createNotificationChannel(channel)
        }
    }
}