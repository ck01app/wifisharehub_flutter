// lib/core/wifi/wifi_join_unsupported.dart
//
// 不支援 Wi-Fi 自動加入的平台（Windows / macOS / Linux）。
// 這些平台走手動 Proxy 引導流程（步驟十二 / 十三），
// 因此 join/forget 直接回傳 / 略過即可。

import 'wifi_join_service.dart';

class WifiJoinUnsupported implements WifiJoinService {
  const WifiJoinUnsupported();

  @override
  Future<WifiJoinResult> join({
    required String ssid,
    required String password,
  }) async {
    return WifiJoinResult.platformUnsupported;
  }

  @override
  Future<void> forget({required String ssid}) async {
    // No-op：無原生設定可移除
  }
}