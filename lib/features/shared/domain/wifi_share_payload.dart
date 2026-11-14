// lib/features/shared/domain/wifi_share_payload.dart
//
// Host 與 Client 之間 QR Code 的共同資料契約。
//
// JSON 欄位刻意使用短縮寫，降低 QR Code 資料密度：
//   sP   -> SSID
//   pW   -> Password
//   ip   -> Proxy IP
//   port -> Proxy Port
//
// 本模型只負責序列化 / 反序列化與基本驗證，
// 不涉及 QR 生成、相機掃描或任何平台通道。

import 'dart:convert';

/// Host 透過 QR Code 分享給 Client 的連線資訊。
///
/// 所有欄位皆為必填：
/// - [ssid] 不可為空
/// - [password] 不可為空（供 Windows 等無法自動加入 Wi-Fi 的客戶端手動輸入）
/// - [proxyIp] 不可為空
/// - [proxyPort] 必須介於 1–65535
class WifiSharePayload {
  WifiSharePayload({
    required this.ssid,
    required this.password,
    required this.proxyIp,
    required this.proxyPort,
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

  /// 產生給 QR Code 使用的精簡 JSON 字串。
  String toJsonString() {
    return jsonEncode({
      'sP': ssid,
      'pW': password,
      'ip': proxyIp,
      'port': proxyPort,
    });
  }

  /// 從 QR Code 掃到的字串還原成 [WifiSharePayload]。
  ///
  /// 任何格式錯誤（非 JSON、根不是物件、欄位缺失、型別錯誤、
  /// 空字串、port 越界）都會丟出 [FormatException]。
  factory WifiSharePayload.fromJsonString(String source) {
    dynamic decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      throw const FormatException('QR payload is not valid JSON');
    }

    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('QR payload root must be a JSON object');
    }

    final ssid = decoded['sP'];
    final password = decoded['pW'];
    final proxyIp = decoded['ip'];
    final proxyPort = decoded['port'];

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

    return WifiSharePayload(
      ssid: ssid,
      password: password,
      proxyIp: proxyIp,
      proxyPort: proxyPort,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is WifiSharePayload &&
        other.ssid == ssid &&
        other.password == password &&
        other.proxyIp == proxyIp &&
        other.proxyPort == proxyPort;
  }

  @override
  int get hashCode => Object.hash(ssid, password, proxyIp, proxyPort);

  // 刻意不在 toString 印出 password，避免 log 洩漏。
  @override
  String toString() =>
      'WifiSharePayload(ssid: $ssid, proxyIp: $proxyIp, proxyPort: $proxyPort)';
}