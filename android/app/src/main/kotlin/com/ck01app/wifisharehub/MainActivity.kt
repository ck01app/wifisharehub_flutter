package com.ck01app.wifisharehub

import android.content.Intent
import android.os.Build
import androidx.annotation.NonNull
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val channelName = "com.ck01app.wifisharehub/proxy"

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startProxy" -> {
                        val port = call.argument<Int>("port") ?: 8080
                        if (ProxyService.isRunning) {
                            result.error("PROXY_ALREADY_RUNNING", "Proxy is already running", null)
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
                                "clients" to (ProxyService.activeServer?.getClients() ?: emptyList<Map<String, Any>>())
                            )
                        )
                    }

                    else -> result.notImplemented()
                }
            }
    }
}