package com.ck01app.wifisharehub

import android.content.Intent
import android.os.Build
import androidx.annotation.NonNull
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val proxyChannelName = "com.ck01app.wifisharehub/proxy"
    private val wifiJoinChannelName = "com.ck01app.wifisharehub/wifi_join"

    // 與 Activity 同生命週期；applicationContext 內部已使用避免洩漏
    private lateinit var wifiJoinManager: WifiJoinManager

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
                                        ProxyService.activeTracker?.getClients()
                                            ?: emptyList<Map<String, Any>>()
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
    }
}