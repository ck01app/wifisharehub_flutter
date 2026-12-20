// lib/features/client/application/wifi_join_controller.dart
//
// Client Wi-Fi 加入狀態控制器。
//
// 狀態機：
//   idle ──join()──> joining ──成功──> connected(connectedAt)
//                            └──失敗──> failed(result)
//   connected ──forget()──> idle
//   failed    ──join()──> joining（重試）
//
// 加入成功後，必須再通過 Proxy 可達性檢查（3 秒 Socket.connect），
// 才會進入 connected；否則回報 failed(proxyUnreachable)。

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:wifisharehub/core/wifi/wifi_join_android.dart';
import 'package:wifisharehub/core/wifi/wifi_join_ios.dart';
import 'package:wifisharehub/core/wifi/wifi_join_service.dart';
import 'package:wifisharehub/core/wifi/wifi_join_unsupported.dart';
import 'package:wifisharehub/features/shared/domain/wifi_share_payload.dart';

enum WifiJoinPhase { idle, joining, connected, failed }

class WifiJoinState {
  final WifiJoinPhase phase;
  final WifiJoinResult? result; // failed 時填充
  final DateTime? connectedAt; // connected 時填充

  const WifiJoinState._({
    required this.phase,
    this.result,
    this.connectedAt,
  });

  const WifiJoinState.idle()
      : this._(phase: WifiJoinPhase.idle);
  const WifiJoinState.joining()
      : this._(phase: WifiJoinPhase.joining);
  WifiJoinState.connected(DateTime at)
      : this._(phase: WifiJoinPhase.connected, connectedAt: at);
  WifiJoinState.failed(WifiJoinResult r)
      : this._(phase: WifiJoinPhase.failed, result: r);
}

/// 平台選擇：Android → WifiJoinAndroid；iOS → WifiJoinIos；
/// 其他 → WifiJoinUnsupported（手動 Proxy 流程）。
final wifiJoinServiceProvider = Provider<WifiJoinService>((ref) {
  if (Platform.isAndroid) return const WifiJoinAndroid();
  if (Platform.isIOS) return const WifiJoinIos();
  return const WifiJoinUnsupported();
});

final wifiJoinControllerProvider =
NotifierProvider<WifiJoinController, WifiJoinState>(
  WifiJoinController.new,
);

class WifiJoinController extends Notifier<WifiJoinState> {
  @override
  WifiJoinState build() => const WifiJoinState.idle();

  Future<void> join(WifiSharePayload payload) async {
    // 重入保護：正在 joining 時忽略
    if (state.phase == WifiJoinPhase.joining) return;

    state = const WifiJoinState.joining();
    final service = ref.read(wifiJoinServiceProvider);
    final result = await service.join(
      ssid: payload.ssid,
      password: payload.password,
    );

    // 平台不支援自動加入（Windows / 未實作）：交由 UI 顯示手動引導
    if (result == WifiJoinResult.platformUnsupported) {
      state = WifiJoinState.failed(result);
      return;
    }

    // Wi-Fi 加入失敗
    if (result != WifiJoinResult.success &&
        result != WifiJoinResult.alreadyConnected) {
      state = WifiJoinState.failed(result);
      return;
    }

    // Wi-Fi 已加入，檢查 Host proxy 是否真的可達
    final reachable = await _checkProxyReachable(
      payload.proxyIp,
      payload.proxyPort,
    );
    if (!reachable) {
      state = WifiJoinState.failed(WifiJoinResult.proxyUnreachable);
      return;
    }

    state = WifiJoinState.connected(DateTime.now());
  }

  Future<void> forget(String ssid) async {
    final service = ref.read(wifiJoinServiceProvider);
    await service.forget(ssid: ssid);
    state = const WifiJoinState.idle();
  }

  Future<bool> _checkProxyReachable(
      String host,
      int port, {
        Duration timeout = const Duration(seconds: 3),
      }) async {
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
      return true;
    } catch (_) {
      return false;
    } finally {
      socket?.destroy();
    }
  }
}