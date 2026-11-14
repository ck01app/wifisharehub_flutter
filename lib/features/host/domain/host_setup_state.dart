// lib/features/host/domain/host_setup_state.dart
//
// Host Setup 頁面的不可變狀態。
//
// 驗證規則：
//   - loading 期間一律視為 invalid（避免 UI 誤判可提交）
//   - SSID 不可為空（由 HostIdentityRepository 保證非空，UI 不允許修改）
//   - 密碼不可為空，且長度 >= 8（WPA2 實務下限）
//   - Proxy Port 必須為 1–65535 的整數

import 'package:wifisharehub/core/constants/proxy_constants.dart';
import 'package:wifisharehub/features/shared/domain/wifi_share_payload.dart';

class HostSetupState {
  const HostSetupState({
    this.ssid = '',
    this.password = '',
    this.proxyPortInput = '$kDefaultProxyPort',
    this.isLoading = true,
  });

  final String ssid;
  final String password;
  final String proxyPortInput;
  final bool isLoading;

  int? get proxyPort => int.tryParse(proxyPortInput);

  String? get ssidError {
    if (isLoading) return null;
    return ssid.isEmpty ? 'SSID is not ready' : null;
  }

  String? get passwordError {
    if (isLoading) return null;
    if (password.isEmpty) return 'Password is required';
    if (password.length < 8) return 'Password must be at least 8 characters';
    return null;
  }

  String? get proxyPortError {
    if (isLoading) return null;
    if (proxyPortInput.isEmpty) return 'Port is required';
    final port = proxyPort;
    if (port == null) return 'Port must be a number';
    if (port < 1 || port > 65535) return 'Port must be between 1 and 65535';
    return null;
  }

  /// loading 期間一律 invalid，即使所有 error getter 都回傳 null。
  bool get isValid =>
      !isLoading &&
          ssidError == null &&
          passwordError == null &&
          proxyPortError == null;

  WifiSharePayload? buildPayload() {
    if (!isValid) return null;
    return WifiSharePayload(
      ssid: ssid,
      password: password,
      proxyIp: kDefaultProxyIp,
      proxyPort: proxyPort!,
    );
  }

  HostSetupState copyWith({
    String? ssid,
    String? password,
    String? proxyPortInput,
    bool? isLoading,
  }) {
    return HostSetupState(
      ssid: ssid ?? this.ssid,
      password: password ?? this.password,
      proxyPortInput: proxyPortInput ?? this.proxyPortInput,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}