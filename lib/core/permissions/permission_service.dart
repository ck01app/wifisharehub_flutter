// lib/core/permissions/permission_service.dart
//
// 封裝 Host 端所需的三項 Android 權限：通知、附近 Wi-Fi 設備、位置。
//
// 適配 permission_handler 13.0.2：
//   - Android 上 Permission.status 不再返回 permanentlyDenied
//   - 永久拒絕必須從 request() 的返回值判斷
//   - openAppSettings() 引導用戶到系統設置

import 'package:permission_handler/permission_handler.dart';

class PermissionService {
  /// 需要動態請求的權限列表。
  /// nearbyWifiDevices 僅 Android 13+ 有效，低版本會直接返回 granted。
  static const _hostPermissions = [
    Permission.notification,
    Permission.nearbyWifiDevices,
    Permission.location,
  ];

  /// 靜默請求通知權限（用於 Home 頁 initState，應對 HyperOS 窗口期）。
  /// 不顯示任何 UI，僅觸發系統對話框（若尚未請求過）。
  static Future<void> requestNotificationSilently() async {
    final status = await Permission.notification.status;
    if (status.isDenied) {
      await Permission.notification.request();
    }
  }

  /// 確保 Host 所需權限全部授予。
  /// 返回 null 表示全部授予；返回字符串表示需要引導用戶的描述。
  static Future<String?> ensureHostPermissions() async {
    // 1. 先檢查是否已授予（避免不必要的系統彈窗）
    final statuses = await Future.wait(
      _hostPermissions.map((p) => p.status),
    );
    if (statuses.every((s) => s.isGranted)) return null;

    // 2. 批量請求（Android 會合併同組權限的彈窗）
    final results = await _hostPermissions.request();

    // 3. 檢查結果
    for (final entry in results.entries) {
      if (!entry.value.isGranted) {
        // 永久拒絕：status 無法判斷，request() 返回 denied 即視為需要引導
        return 'Hosting requires notification, nearby devices, and location '
            'permissions. Please allow them in system settings.';
      }
    }
    return null;
  }

  /// 打開系統設置頁，讓用戶手動授予被永久拒絕的權限。
  static Future<void> openSettings() async {
    await openAppSettings();
  }
}