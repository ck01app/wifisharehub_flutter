import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 客戶端本地 VPN 狀態（步驟十一 Sub-step 6）。
enum VpnTunnelState { idle, connecting, active, failed, revoked, stopped }

class VpnTunnelEvent {
  const VpnTunnelEvent(this.state, {this.detail});

  final VpnTunnelState state;

  /// 失敗原因或補充資訊；目前僅 `failed` 會帶 `tunnelFailed` / `badArgs`。
  final String? detail;

  @override
  String toString() => 'VpnTunnelEvent($state, detail: $detail)';
}

/// 啟動失敗。`code` 與原生層一致：
/// - `userDenied`：使用者在系統 VPN 授權彈窗取消
/// - `tunnelFailed`：TUN 建立失敗或 native 啟動失敗
/// - `IN_PROGRESS`：已有一次啟動請求在進行中
class VpnTunnelException implements Exception {
  const VpnTunnelException(this.code, this.message);

  final String code;
  final String? message;

  @override
  String toString() => 'VpnTunnelException($code): $message';
}

abstract class VpnTunnelService {
  /// 要求系統授權並啟動本地 VPN。
  /// 成功返回只代表「已送出啟動請求」，真正 active 由 [events] 推送。
  Future<void> start({required String hostIp, int socks5Port = 1080});

  Future<void> stop();

  /// 開啟系統 VPN 設定頁（Sub-step 7 fallback bottom sheet 使用）。
  Future<void> openVpnSettings();

  Stream<VpnTunnelEvent> get events;
}

/// 全域唯一的 VPN 服務實例（MethodChannel 封裝）。
final vpnTunnelServiceProvider = Provider<VpnTunnelService>((ref) {
  return MethodChannelVpnTunnelService();
});

class MethodChannelVpnTunnelService implements VpnTunnelService {
  MethodChannelVpnTunnelService({
    MethodChannel? channel,
    EventChannel? eventChannel,
  })  : _channel = channel ?? const MethodChannel('com.ck01app.wifisharehub/vpn'),
        _eventChannel = eventChannel ??
            const EventChannel('com.ck01app.wifisharehub/vpn_status');

  final MethodChannel _channel;
  final EventChannel _eventChannel;

  Stream<VpnTunnelEvent>? _events;

  @override
  Stream<VpnTunnelEvent> get events {
    return _events ??= _eventChannel.receiveBroadcastStream().map((raw) {
      final map = (raw as Map?)?.cast<String, dynamic>();
      return VpnTunnelEvent(
        _stateFromWire(map?['state'] as String?),
        detail: map?['detail'] as String?,
      );
    });
  }

  @override
  Future<void> start({required String hostIp, int socks5Port = 1080}) async {
    try {
      await _channel.invokeMethod<void>('startVpn', {
        'hostIp': hostIp,
        'socks5Port': socks5Port,
      });
    } on PlatformException catch (e) {
      throw VpnTunnelException(e.code, e.message);
    } on MissingPluginException catch (e) {
      throw VpnTunnelException('MISSING_PLUGIN', e.message);
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stopVpn');
    } on PlatformException catch (e) {
      throw VpnTunnelException(e.code, e.message);
    } on MissingPluginException catch (e) {
      throw VpnTunnelException('MISSING_PLUGIN', e.message);
    }
  }

  @override
  Future<void> openVpnSettings() async {
    try {
      await _channel.invokeMethod<void>('openVpnSettings');
    } catch (_) {
      // 設定頁打不開不影響連線；忽略。
    }
  }

  static VpnTunnelState _stateFromWire(String? raw) {
    switch (raw) {
      case 'connecting':
        return VpnTunnelState.connecting;
      case 'active':
        return VpnTunnelState.active;
      case 'failed':
        return VpnTunnelState.failed;
      case 'revoked':
        return VpnTunnelState.revoked;
      case 'stopped':
        return VpnTunnelState.stopped;
      default:
        return VpnTunnelState.idle;
    }
  }
}