// lib/features/shared/domain/wifi_share_payload.dart
//
// Host 與 Client 之間 QR Code 的共同資料契約。
//
// JSON 欄位刻意使用短縮寫，降低 QR Code 資料密度：
// sP   -> SSID
// pW   -> Password
// ip   -> Proxy IP
// port -> Proxy Port
// hV   -> Host VPN active
//
// 本模型只負責序列化 / 反序列化與基本驗證，
// 不涉及 QR 生成、相機掃描或任何平台通道。

import 'dart:convert';

class WifiSharePayload {
  WifiSharePayload({
    required this.ssid,
    required this.password,
    required this.proxyIp,
    required this.proxyPort,
    this.hostVpnActive = false,
  }) {
    if (ssid.isEmpty) {
      throw const FormatException('SSID must not be empty');
    }
    if (password.isEmpty) {
      throw const FormatException('Password must not be empty');
    }
    if (proxyIp.isEmpty) {
      throw const FormatException('Proxy IP must not be empty');
    }
    if (proxyPort < 1 || proxyPort > 65535) {
      throw const FormatException('Proxy port must be between 1 and 65535');
    }
  }

  final String ssid;
  final String password;
  final String proxyIp;
  final int proxyPort;

  /// Host 產生 QR Code 時，Host 本身是否正在使用 VPN 作為出口。
  /// JSON 缺少 `hV` 時視為 false（向後相容）。
  final bool hostVpnActive;

  /// 產生給 QR Code 使用的精簡 JSON 字串。
  String toJsonString() {
    return jsonEncode({
      'sP': ssid,
      'pW': password,
      'ip': proxyIp,
      'port': proxyPort,
      'hV': hostVpnActive,
    });
  }

  /// 從 QR Code 掃到的字串還原成 [WifiSharePayload]。
  factory WifiSharePayload.fromJsonString(String source) {
    dynamic decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      throw const FormatException('QR payload is not valid JSON');
    }
    if (decoded is! Map) {
      throw const FormatException('QR payload root must be a JSON object');
    }

    final ssid = decoded['sP'];
    final password = decoded['pW'];
    final proxyIp = decoded['ip'];
    final proxyPort = decoded['port'];
    final hV = decoded['hV'];

    if (ssid is! String) {
      throw const FormatException('Field "sP" must be a string');
    }
    if (password is! String) {
      throw const FormatException('Field "pW" must be a string');
    }
    if (proxyIp is! String) {
      throw const FormatException('Field "ip" must be a string');
    }
    if (proxyPort is! int) {
      throw const FormatException('Field "port" must be an integer');
    }
    if (hV != null && hV is! bool) {
      throw const FormatException('Field "hV" must be a boolean');
    }

    return WifiSharePayload(
      ssid: ssid,
      password: password,
      proxyIp: proxyIp,
      proxyPort: proxyPort,
      hostVpnActive: hV ?? false,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is WifiSharePayload &&
        other.ssid == ssid &&
        other.password == password &&
        other.proxyIp == proxyIp &&
        other.proxyPort == proxyPort &&
        other.hostVpnActive == hostVpnActive;
  }

  @override
  int get hashCode =>
      Object.hash(ssid, password, proxyIp, proxyPort, hostVpnActive);

  // 刻意不在 toString 印出 password，避免 log 洩漏。
  @override
  String toString() =>
      'WifiSharePayload(ssid: $ssid, proxyIp: $proxyIp, '
          'proxyPort: $proxyPort, hostVpnActive: $hostVpnActive)';
}