// lib/features/host/application/proxy_service.dart

import 'package:flutter/services.dart';

abstract class ProxyService {
  Future<int> startProxy({int port = 8080});
  Future<void> stopProxy();
  Future<ProxyStatus> getStatus();
}

/// 代理層偵測到的活躍 Client（僅 IPv4）。
class ProxyClient {
  const ProxyClient({
    required this.ip,
    required this.lastSeenEpochMs,
  });

  final String ip;
  final int lastSeenEpochMs;

  @override
  bool operator ==(Object other) =>
      other is ProxyClient &&
          other.ip == ip &&
          other.lastSeenEpochMs == lastSeenEpochMs;

  @override
  int get hashCode => Object.hash(ip, lastSeenEpochMs);

  @override
  String toString() => 'ProxyClient(ip: $ip, lastSeenEpochMs: $lastSeenEpochMs)';
}

class ProxyStatus {
  const ProxyStatus({
    required this.running,
    this.port,
    this.ssid,
    this.password,
    this.ip,
    this.hostVpnActive = false,
    this.clients = const [],
  });

  final bool running;
  final int? port;
  final String? ssid;
  final String? password;
  final String? ip;

  /// 步驟十一：Host 裝置目前是否以 VPN 作為網際網路出口。
  /// 由原生層 HostNetworkMonitor 偵測後經 getStatus 回傳。
  final bool hostVpnActive;

  final List<ProxyClient> clients;
}

class ProxyException implements Exception {
  const ProxyException(this.code, this.message);
  final String code;
  final String? message;

  @override
  String toString() => 'ProxyException($code): $message';
}

class MethodChannelProxyService implements ProxyService {
  MethodChannelProxyService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.ck01app.wifisharehub/proxy');

  final MethodChannel _channel;

  @override
  Future<int> startProxy({int port = 8080}) async {
    try {
      final result = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'startProxy',
        {'port': port},
      );
      return (result?['port'] as int?) ?? port;
    } on PlatformException catch (e) {
      throw ProxyException(e.code, e.message);
    } on MissingPluginException catch (e) {
      throw ProxyException('MISSING_PLUGIN', e.message);
    }
  }

  @override
  Future<void> stopProxy() async {
    try {
      await _channel.invokeMethod<bool>('stopProxy');
    } on PlatformException catch (e) {
      throw ProxyException(e.code, e.message);
    }
  }

  @override
  Future<ProxyStatus> getStatus() async {
    try {
      final result = await _channel.invokeMethod<Map<dynamic, dynamic>>('getStatus');
      return ProxyStatus(
        running: (result?['running'] as bool?) ?? false,
        port: result?['port'] as int?,
        ssid: result?['ssid'] as String?,
        password: result?['password'] as String?,
        ip: result?['ip'] as String?,
        hostVpnActive: (result?['vpnActive'] as bool?) ?? false,
        clients: _parseClients(result?['clients']),
      );
    } on PlatformException catch (e) {
      throw ProxyException(e.code, e.message);
    }
  }

  /// 防禦性解析：舊版原生層可能沒有 clients 欄位或型別不符。
  static List<ProxyClient> _parseClients(dynamic raw) {
    if (raw is! List) return const [];
    final out = <ProxyClient>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final ip = item['ip'];
      final lastSeen = item['lastSeenEpochMs'];
      if (ip is! String || ip.isEmpty) continue;
      if (lastSeen is! num) continue;
      out.add(ProxyClient(
        ip: ip,
        lastSeenEpochMs: lastSeen.toInt(),
      ));
    }
    return out;
  }
}