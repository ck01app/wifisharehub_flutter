// lib/core/wifi/wifi_join_android.dart
//
// Android Wi-Fi 加入實作：以 MethodChannel 呼叫原生 WifiJoinManager.kt。
//
// 原生側行為：
//   - API 29+：WifiNetworkSpecifier（App-scoped 連線，需要系統對話框批准）
//   - API 24–28：WifiManager.addNetwork 舊路徑（裝置層級）
//
// 注意：API 29+ 為 App-scoped 連線，只有本 App 會走此 Wi-Fi；
// 其他 App 的流量要等步驟十一 VpnService 才會被導向 Host。
// 對應交接文件「階段十/十一設計約束 #29」。

import 'package:flutter/services.dart';

import 'wifi_join_service.dart';

const MethodChannel _channel =
MethodChannel('com.ck01app.wifisharehub/wifi_join');

class WifiJoinAndroid implements WifiJoinService {
  const WifiJoinAndroid();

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
      // 原生以 PlatformException(code) 表達預期失敗
      return wifiJoinResultFromCode(e.code);
    } on MissingPluginException {
      // 原生尚未註冊（單元測試或未完成部署）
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
      // 依「任一步失敗不阻塞後續」約束忽略
    } on MissingPluginException {
      // 忽略
    } catch (_) {
      // 忽略
    }
  }
}