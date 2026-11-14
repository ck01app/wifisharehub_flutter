// lib/router/routes.dart
//
// 應用程式路由路徑與名稱常數。
//
// 所有 `context.go(...)`、`context.push(...)`、`GoRoute(path: ...)`
// 都應該引用這裡的常數，禁止在 UI 層或路由配置中硬編碼字串路徑。
//
// 命名慣例：
//   - `xxxPath`：路徑字串，如 '/host/setup'
//   - `xxxName`：路由名稱，如 'hostSetup'
//   - 兩者成對出現，未來要改名時一起改，避免只改一半。

/// 應用程式所有路由路徑與名稱的常數集合。
class AppRoutes {
  const AppRoutes._();

  // ─── Home ──────────────────────────────────────────────────

  /// 首頁（雙卡片：Host / Client）。
  static const String homePath = '/';
  static const String homeName = 'home';

  // ─── Host ──────────────────────────────────────────────────

  /// Host 設定頁（SSID / 密碼 / Port 設定）。
  /// 僅 Android 可見，由 GoRouter redirect 守門。
  static const String hostSetupPath = '/host/setup';
  static const String hostSetupName = 'hostSetup';

  /// Host 分享中頁（顯示 QR Code + 前景服務狀態）。
  static const String hostActivePath = '/host/active';
  static const String hostActiveName = 'hostActive';

  // ─── Client ────────────────────────────────────────────────

  /// Client 掃描 QR Code 頁。
  static const String clientScanPath = '/client/scan';
  static const String clientScanName = 'clientScan';

  /// Client 連線中頁（連 Wi-Fi + 啟動 VPN 轉發的進度）。
  static const String clientConnectingPath = '/client/connecting';
  static const String clientConnectingName = 'clientConnecting';

  /// Client 手動輸入 Proxy 頁（桌面端備援、QR 損毀時的退路）。
  static const String clientManualPath = '/client/manual';
  static const String clientManualName = 'clientManual';
}