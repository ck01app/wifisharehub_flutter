package com.ck01app.wifisharehub

import android.app.Activity
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.provider.Settings
import androidx.annotation.NonNull
import com.ck01app.wifisharehub.vpn.WifiShareVpnService
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val proxyChannelName = "com.ck01app.wifisharehub/proxy"
    private val wifiJoinChannelName = "com.ck01app.wifisharehub/wifi_join"
    private val wifiEventsChannelName = "com.ck01app.wifisharehub/wifi_events"
    private val vpnChannelName = "com.ck01app.wifisharehub/vpn"
    private val vpnStatusChannelName = "com.ck01app.wifisharehub/vpn_status"

    // 與 Activity 同生命週期；applicationContext 內部已使用避免洩漏
    private lateinit var wifiJoinManager: WifiJoinManager

    // ── VPN 授權流程暫存（等待系統同意彈窗返回）────────────────────────────
    private var pendingVpnResult: MethodChannel.Result? = null
    private var pendingVpnHostIp: String? = null
    private var pendingVpnSocks5Port: Int = WifiShareVpnService.DEFAULT_SOCKS5_PORT
    private var vpnEventSink: EventChannel.EventSink? = null
    private var wifiEventSink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        wifiJoinManager = WifiJoinManager(this)

        // ── Proxy Channel（既有邏輯，未變更） ──────────────────────
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, proxyChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startProxy" -> {
                        val port = call.argument<Int>("port") ?: 8080
                        if (ProxyService.isRunning) {
                            result.error(
                                "PROXY_ALREADY_RUNNING",
                                "Proxy is already running",
                                null,
                            )
                            return@setMethodCallHandler
                        }
                        val intent = Intent(this, ProxyService::class.java).apply {
                            action = ProxyService.ACTION_START
                            putExtra(ProxyService.EXTRA_PORT, port)
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        result.success(mapOf("port" to port))
                    }
                    "stopProxy" -> {
                        val intent = Intent(this, ProxyService::class.java).apply {
                            action = ProxyService.ACTION_STOP
                        }
                        startService(intent)
                        result.success(true)
                    }
                    "getStatus" -> {
                        result.success(
                            mapOf(
                                "running" to ProxyService.isRunning,
                                "port" to ProxyService.actualPort,
                                "ssid" to ProxyService.hotspotSsid,
                                "password" to ProxyService.hotspotPassword,
                                "ip" to ProxyService.hotspotIp,
                                "vpnActive" to ProxyService.vpnActive,
                                "clients" to (
                                        ProxyService.activeTracker?.getClients() ?: emptyList<Any>()
                                        ),
                            ),
                        )
                    }
                    else -> result.notImplemented()
                }
            }

        // ── Wi-Fi Join Channel（步驟十新增） ───────────────────────
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, wifiJoinChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "join" -> {
                        val ssid = call.argument<String>("ssid")
                        val password = call.argument<String>("password")
                        if (ssid.isNullOrBlank()) {
                            result.error("unknown", "ssid is required", null)
                            return@setMethodCallHandler
                        }
                        wifiJoinManager.join(ssid, password ?: "") { outcome ->
                            // WifiJoinManager 已在主執行緒回呼
                            result.success(outcome)
                        }
                    }
                    "forget" -> {
                        val ssid = call.argument<String>("ssid")
                        if (ssid.isNullOrBlank()) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        wifiJoinManager.forget(ssid) { outcome ->
                            result.success(outcome)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // ── Wi-Fi 事件 Channel（步驟十一 Sub-step 7）────────────────
        // 目前僅推送 "lost"：已加入的 Host 熱點在連線期間中斷。
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, wifiEventsChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    wifiEventSink = events
                    wifiJoinManager.onWifiLost = {
                        runOnUiThread { wifiEventSink?.success("lost") }
                    }
                }

                override fun onCancel(arguments: Any?) {
                    wifiJoinManager.onWifiLost = null
                    wifiEventSink = null
                }
            })

        // ── VPN Channel（步驟十一 Sub-step 6）────────────────────────
        // startVpn 成功回傳只代表「已送出啟動請求」；真正的 active 由
        // EventChannel 推送，因為系統同意彈窗是非同步的。
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, vpnChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startVpn" -> {
                        val hostIp = call.argument<String>("hostIp")
                        val socks5Port = call.argument<Int>("socks5Port")
                            ?: WifiShareVpnService.DEFAULT_SOCKS5_PORT
                        if (hostIp.isNullOrBlank()) {
                            result.error("badArgs", "hostIp is required", null)
                            return@setMethodCallHandler
                        }
                        if (pendingVpnResult != null) {
                            result.error(
                                "IN_PROGRESS",
                                "A VPN start request is already pending",
                                null,
                            )
                            return@setMethodCallHandler
                        }
                        // prepare() 回傳非 null 表示需要使用者同意（系統 VPN 授權彈窗）
                        val consentIntent = VpnService.prepare(this@MainActivity)
                        if (consentIntent != null) {
                            pendingVpnResult = result
                            pendingVpnHostIp = hostIp
                            pendingVpnSocks5Port = socks5Port
                            startActivityForResult(consentIntent, REQUEST_VPN_CONSENT)
                        } else {
                            WifiShareVpnService.start(this@MainActivity, hostIp, socks5Port)
                            result.success(null)
                        }
                    }
                    "stopVpn" -> {
                        WifiShareVpnService.stop(this@MainActivity)
                        result.success(null)
                    }
                    // 步驟十一 Sub-step 7：開啟系統 VPN 設定頁（fallback bottom sheet 用）
                    "openVpnSettings" -> {
                        try {
                            val intent = Intent(Settings.ACTION_VPN_SETTINGS)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                        } catch (_: Exception) {
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // ── VPN 狀態 EventChannel ─────────────────────────────────
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, vpnStatusChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    vpnEventSink = events
                    WifiShareVpnService.statusListener = { state, detail ->
                        runOnUiThread {
                            vpnEventSink?.success(mapOf("state" to state, "detail" to detail))
                        }
                    }
                    // 立即補送目前狀態，避免 Dart 較晚訂閱時錯過 active
                    events?.success(
                        mapOf(
                            "state" to if (WifiShareVpnService.isActive) "active" else "idle",
                            "detail" to null,
                        ),
                    )
                }

                override fun onCancel(arguments: Any?) {
                    WifiShareVpnService.statusListener = null
                    vpnEventSink = null
                }
            })
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_VPN_CONSENT) return
        val result = pendingVpnResult ?: return
        val hostIp = pendingVpnHostIp
        val port = pendingVpnSocks5Port
        pendingVpnResult = null
        pendingVpnHostIp = null
        if (resultCode == Activity.RESULT_OK && hostIp != null) {
            WifiShareVpnService.start(this, hostIp, port)
            result.success(null)
        } else {
            result.error("userDenied", "User denied VPN consent", null)
        }
    }

    private companion object {
        const val REQUEST_VPN_CONSENT = 4101
    }
}