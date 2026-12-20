// lib/core/wifi/wifi_join_service.dart
//
// Client Wi-Fi 自動加入的平台抽象層。
//
// 設計原則：
//   1. 可預期的失敗以 enum 回傳，不拋例外給呼叫端。
//   2. 平台實作刻意保持無狀態；狀態由 Riverpod controller 管理。
//   3. 原生尚未實作時（MissingPluginException）回傳 platformUnsupported，
//      讓 App 在缺少原生層時仍可優雅降級。
//
// 對應原生 MethodChannel：'com.ck01app.wifisharehub/wifi_join'
//   - Android：WifiJoinManager.kt
//   - iOS：AppDelegate.swift (NEHotspotConfigurationManager)

enum WifiJoinResult {
  success,
  alreadyConnected,
  userDenied,
  invalidCredentials,
  hostNotFound, // 掃描時找不到 SSID
  timeout,
  proxyUnreachable, // Wi-Fi 已連上，但 Host proxy 不可達
  forgetFailed,
  platformUnsupported,
  unknown,
}

/// 將原生回傳的狀態字串（或 PlatformException.code）轉為 [WifiJoinResult]。
WifiJoinResult wifiJoinResultFromCode(String? code) {
  switch (code) {
    case 'success':
      return WifiJoinResult.success;
    case 'alreadyConnected':
      return WifiJoinResult.alreadyConnected;
    case 'userDenied':
      return WifiJoinResult.userDenied;
    case 'invalidCredentials':
      return WifiJoinResult.invalidCredentials;
    case 'hostNotFound':
      return WifiJoinResult.hostNotFound;
    case 'timeout':
      return WifiJoinResult.timeout;
    case 'forgetFailed':
      return WifiJoinResult.forgetFailed;
    default:
      return WifiJoinResult.unknown;
  }
}

abstract class WifiJoinService {
  /// 加入指定的 Wi-Fi 網路。
  /// 不拋例外；所有結果以 [WifiJoinResult] 表達。
  Future<WifiJoinResult> join({
    required String ssid,
    required String password,
  });

  /// 移除先前由 [join] 加入的網路設定。
  /// 依交接文件「級聯清理」約束，清理失敗不應阻塞後續流程。
  Future<void> forget({required String ssid});
}