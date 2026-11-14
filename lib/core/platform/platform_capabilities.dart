// lib/core/platform/platform_capabilities.dart
//
// 平台能力偵測（Single Source of Truth）
//
// 所有「當前平台是否支援 X」的判斷都應該集中在這個類別，
// 禁止在 UI 或 Feature 層直接使用 Platform.isXxx / kIsWeb。
//
// 未來如需依據平台版本、硬體能力進一步細分，
// 也應該擴充在這個檔案，保持判斷邏輯的可測試性。

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

/// 平台能力偵測。
///
/// 使用方式：
/// ```dart
/// if (PlatformCapabilities.canBeHost) {
///   // 顯示 Host 卡片
/// }
/// ```
class PlatformCapabilities {
  const PlatformCapabilities._();

  // ─── 基本分類 ──────────────────────────────────────────────

  /// 是否為行動端 App（Android 或 iOS）。
  static bool get isMobile =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// 是否為桌面端（Windows / macOS / Linux）。
  static bool get isDesktop =>
      !kIsWeb &&
          (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  // ─── Host 相關能力 ────────────────────────────────────────

  /// 當前平台是否能作為 Host（分享者）。
  ///
  /// 目前核心流程以 Android 為基準：
  ///   - Android：可透過 Foreground Service 建立熱點 + 本地 Proxy（完整功能）。
  ///   - iOS：Apple 不允許 App 程式化開啟 Personal Hotspot，
  ///          僅存在「使用者手動開熱點」的半自動方案，目前暫不實作。
  ///   - 桌面：無對應的熱點 API。
  ///
  /// 因此這個 getter 目前僅在 Android 上回傳 true。
  static bool get canBeHost => !kIsWeb && Platform.isAndroid;

  // ─── Client 相關能力 ──────────────────────────────────────

  /// 當前平台是否能透過 `wifi_iot` 自動加入 Wi-Fi 網路。
  ///
  /// 僅 Android 與 iOS 支援；桌面端沒有等價 API，
  /// 必須走 `/client/manual` 手動輸入 Proxy 的路徑。
  static bool get canAutoJoinWifi =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// 當前平台是否能建立 Local VPN 攔截全機流量
  /// （Android `VpnService` / iOS `NetworkExtension`）。
  ///
  /// 桌面端沒有等價機制，必須依賴系統層的 Proxy 設定
  /// 或手動配置。
  static bool get canRunLocalVpn =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);
}