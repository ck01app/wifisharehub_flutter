// lib/core/wifi/wifi_join_ios.dart
//
// iOS Wi-Fi 加入實作：以 MethodChannel 呼叫原生 AppDelegate.swift。
//
// 原生側行為：
//   - 使用 NEHotspotConfigurationManager，joinOnce = false
//   - 需要在 Runner.entitlements 開啟
//     com.apple.developer.networking.HotspotConfiguration
//   - 需要在 Info.plist 加入 NSLocalNetworkUsageDescription
//
// 對應交接文件「iOS Client 可自動化」決策 #22 與步驟十二點五。

import 'package:flutter/services.dart';

import 'wifi_join_service.dart';

const MethodChannel _channel =
MethodChannel('com.ck01app.wifisharehub/wifi_join');

class WifiJoinIos implements WifiJoinService {
  const WifiJoinIos();

  @override
  Future<WifiJoinResult> join({
    required String ssid,
    required String password,
  }) async {
    try {
      final raw = await _channel.invokeMethod<String>('join', {
        'ssid': ssid,
        'password': password,
      });
      return wifiJoinResultFromCode(raw);
    } on PlatformException catch (e) {
      return wifiJoinResultFromCode(e.code);
    } on MissingPluginException {
      return WifiJoinResult.platformUnsupported;
    } catch (_) {
      return WifiJoinResult.unknown;
    }
  }

  @override
  Future<void> forget({required String ssid}) async {
    try {
      await _channel.invokeMethod<void>('forget', {'ssid': ssid});
    } on PlatformException {
      // 忽略
    } on MissingPluginException {
      // 忽略
    } catch (_) {
      // 忽略
    }
  }
}