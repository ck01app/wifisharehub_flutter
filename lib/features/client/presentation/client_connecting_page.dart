// lib/features/client/presentation/client_connecting_page.dart
//
// Client Connecting / Connected 頁（步驟十狀態機 + 步驟十一 Sub-step 7 VPN）。
//
// 狀態機（由 wifiJoinControllerProvider 驅動）：
//   idle → 顯示 spinner（post-frame 會自動 join）
//   joining → 顯示 spinner，返回鍵暫時封鎖
//   connected → Connected HH:MM:SS + 雙維度狀態列 + SSID/Proxy 資訊框 + Disconnect
//   failed → 錯誤訊息 + Retry（主要）+ Back（次要）
//
// VPN 子狀態（步驟十一 Sub-step 7）：
//   connected 後自動啟動本地 VPN；狀態由 VpnTunnelEvent 驅動，
//   以「via host VPN / via host network」×「all apps / some apps only」呈現。
//
// 系統返回鍵（PopScope）：
//   failed → 正常 pop 回掃描頁（掃描頁會自動 rescan）
//   connected → 等同 Disconnect：停 VPN → forget → clear → go(home)
//   joining → 封鎖（避免半完成狀態）
//
// 級聯清理順序（設計約束 #27/#29）：
//   取消 VPN/Wi-Fi 事件訂閱 → stop VPN → forget Wi-Fi → clear(payload) → 導航。
//   任一步失敗不阻塞後續。

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:wifisharehub/core/constants/proxy_constants.dart';
import 'package:wifisharehub/core/wifi/wifi_event_monitor.dart';
import 'package:wifisharehub/core/wifi/wifi_join_service.dart';
import 'package:wifisharehub/features/client/application/client_payload_controller.dart';
import 'package:wifisharehub/features/client/application/vpn_tunnel_service.dart';
import 'package:wifisharehub/features/client/application/wifi_join_controller.dart';
import 'package:wifisharehub/features/shared/domain/wifi_share_payload.dart';
import 'package:wifisharehub/router/routes.dart';

class ClientConnectingPage extends ConsumerStatefulWidget {
  const ClientConnectingPage({super.key});

  @override
  ConsumerState<ClientConnectingPage> createState() =>
      _ClientConnectingPageState();
}

class _ClientConnectingPageState extends ConsumerState<ClientConnectingPage> {
  ProviderSubscription<WifiJoinState>? _joinSub;
  StreamSubscription<VpnTunnelEvent>? _vpnSub;
  StreamSubscription<void>? _wifiLostSub;
  Timer? _ticker;
  Duration _elapsed = Duration.zero;
  bool _busy = false;

  /// 是否已送出 VPN 啟動請求（避免重複啟動）。
  bool _vpnStartIssued = false;
  VpnTunnelState _vpnState = VpnTunnelState.idle;
  String? _vpnDetail;

  @override
  void initState() {
    super.initState();
    _joinSub = ref.listenManual(
      wifiJoinControllerProvider,
      _onJoinStateChanged,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _startJoinIfNeeded();
    });
  }

  @override
  void dispose() {
    _joinSub?.close();
    _vpnSub?.cancel();
    _wifiLostSub?.cancel();
    _ticker?.cancel();
    super.dispose();
  }

  // ── 狀態機 ──────────────────────────────────────────────
  void _onJoinStateChanged(WifiJoinState? prev, WifiJoinState next) {
    final wasConnected = prev?.phase == WifiJoinPhase.connected;
    final isConnected = next.phase == WifiJoinPhase.connected;
    if (!wasConnected && isConnected && next.connectedAt != null) {
      _startTicker(next.connectedAt!);
      unawaited(_onConnected());
    } else if (wasConnected && !isConnected) {
      _stopTicker();
      _stopMonitoring();
    }
  }

  Future<void> _onConnected() async {
    _subscribeWifiLost();
    await _startVpnIfNeeded();
  }

  void _startJoinIfNeeded() {
    if (!mounted) return;
    final payload = ref.read(clientPayloadProvider);
    if (payload == null) return;
    final phase = ref.read(wifiJoinControllerProvider).phase;
    if (phase == WifiJoinPhase.idle || phase == WifiJoinPhase.failed) {
      unawaited(ref.read(wifiJoinControllerProvider.notifier).join(payload));
    }
  }

  void _startTicker(DateTime connectedAt) {
    _ticker?.cancel();
    _elapsed = DateTime.now().difference(connectedAt);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _elapsed = DateTime.now().difference(connectedAt);
      });
    });
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
    _elapsed = Duration.zero;
  }

  // ── VPN 啟動與監控 ───────────────────────────────────────
  Future<void> _startVpnIfNeeded() async {
    if (_vpnStartIssued) return;
    final payload = ref.read(clientPayloadProvider);
    if (payload == null) return;
    _vpnStartIssued = true;

    if (mounted) {
      setState(() {
        _vpnState = VpnTunnelState.connecting;
        _vpnDetail = null;
      });
    }

    final service = ref.read(vpnTunnelServiceProvider);
    _vpnSub?.cancel();
    _vpnSub = service.events.listen(_onVpnEvent, onError: (_) {});

    try {
      await service.start(
        hostIp: payload.proxyIp,
        socks5Port: kDefaultSocks5Port,
      );
    } on VpnTunnelException catch (e) {
      if (!mounted) return;
      setState(() {
        _vpnState = VpnTunnelState.failed;
        _vpnDetail = e.code;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _vpnState = VpnTunnelState.failed;
        _vpnDetail = 'tunnelFailed';
      });
    }
  }

  void _onVpnEvent(VpnTunnelEvent event) {
    if (!mounted) return;
    switch (event.state) {
      case VpnTunnelState.active:
        setState(() {
          _vpnState = VpnTunnelState.active;
          _vpnDetail = null;
        });
      case VpnTunnelState.failed:
        setState(() {
          _vpnState = VpnTunnelState.failed;
          _vpnDetail = event.detail ?? 'tunnelFailed';
        });
      case VpnTunnelState.revoked:
        unawaited(
          _cascadeCleanup(
            snackbarMessage: 'Connection lost. Returning to home…',
          ),
        );
      case VpnTunnelState.connecting:
        setState(() => _vpnState = VpnTunnelState.connecting);
      case VpnTunnelState.idle:
      case VpnTunnelState.stopped:
        break;
    }
  }

  void _subscribeWifiLost() {
    if (!Platform.isAndroid) return;
    _wifiLostSub?.cancel();
    _wifiLostSub = const WifiEventMonitor().lost.listen(
          (_) {
        unawaited(
          _cascadeCleanup(
            snackbarMessage: 'Connection lost. Returning to home…',
          ),
        );
      },
      onError: (_) {},
    );
  }

  void _stopMonitoring() {
    _vpnSub?.cancel();
    _vpnSub = null;
    _wifiLostSub?.cancel();
    _wifiLostSub = null;
  }

  // ── 級聯清理 ────────────────────────────────────────────
  Future<void> _disconnectAndGoHome() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      _stopMonitoring();
      try {
        await ref.read(vpnTunnelServiceProvider).stop();
      } catch (_) {
        // 任一步失敗不阻塞後續
      }
      final payload = ref.read(clientPayloadProvider);
      if (payload != null) {
        try {
          await ref
              .read(wifiJoinControllerProvider.notifier)
              .forget(payload.ssid);
        } catch (_) {
          // HyperOS 可能失敗；忽略
        }
      }
      ref.read(clientPayloadProvider.notifier).clear();
    } finally {
      _stopTicker();
    }
    if (!mounted) return;
    context.go(AppRoutes.homePath);
  }

  Future<void> _cascadeCleanup({required String snackbarMessage}) async {
    if (_busy) return;
    _busy = true;
    try {
      _stopMonitoring();
      try {
        await ref.read(vpnTunnelServiceProvider).stop();
      } catch (_) {}
      final payload = ref.read(clientPayloadProvider);
      if (payload != null) {
        try {
          await ref
              .read(wifiJoinControllerProvider.notifier)
              .forget(payload.ssid);
        } catch (_) {}
      }
      ref.read(clientPayloadProvider.notifier).clear();
    } finally {
      _stopTicker();
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(snackbarMessage)),
    );
    context.go(AppRoutes.homePath);
  }

  Future<void> _retry() async {
    final payload = ref.read(clientPayloadProvider);
    if (payload == null) return;
    _vpnStartIssued = false;
    _vpnState = VpnTunnelState.idle;
    _vpnDetail = null;
    await ref.read(wifiJoinControllerProvider.notifier).join(payload);
  }

  // ── 格式化與訊息 ────────────────────────────────────────
  String _formatDuration(Duration d) {
    final h = d.inHours.toString().padLeft(2, '0');
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  String _failureMessage(WifiJoinResult r) {
    switch (r) {
      case WifiJoinResult.userDenied:
        return 'Wi-Fi access was denied, or the network could not be joined.';
      case WifiJoinResult.invalidCredentials:
        return 'Invalid Wi-Fi password. Please scan the QR code again.';
      case WifiJoinResult.hostNotFound:
        return 'Host network not found. Make sure the host app is running.';
      case WifiJoinResult.timeout:
        return 'Timed out while joining Wi-Fi. Please try again.';
      case WifiJoinResult.proxyUnreachable:
        return 'Wi-Fi joined, but the proxy is unreachable. '
            'Make sure the host app is still running.';
      case WifiJoinResult.forgetFailed:
        return 'Failed to remove the Wi-Fi configuration. '
            'You may need to forget it manually in Settings.';
      case WifiJoinResult.platformUnsupported:
        return 'Automatic Wi-Fi join is not supported on this platform.';
      case WifiJoinResult.unknown:
      case WifiJoinResult.success:
      case WifiJoinResult.alreadyConnected:
        return 'Something went wrong. Please try again.';
    }
  }

  // ── Build ──────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final payload = ref.watch(clientPayloadProvider);
    final joinState = ref.watch(wifiJoinControllerProvider);
    if (payload == null) {
      return _buildNoPayload();
    }
    final phase = joinState.phase;
    final canPop = phase == WifiJoinPhase.failed;
    return PopScope(
      canPop: canPop,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (phase == WifiJoinPhase.connected) {
          unawaited(_disconnectAndGoHome());
        }
        // joining / idle：封鎖返回
      },
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            child: _buildBody(payload, joinState),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(WifiSharePayload payload, WifiJoinState joinState) {
    switch (joinState.phase) {
      case WifiJoinPhase.idle:
      case WifiJoinPhase.joining:
        return _buildJoining(payload.ssid);
      case WifiJoinPhase.connected:
        return _buildConnected(payload);
      case WifiJoinPhase.failed:
        return _buildFailed(joinState.result);
    }
  }

  Widget _buildJoining(String ssid) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(
          child: SizedBox(
            width: 48,
            height: 48,
            child: CircularProgressIndicator(),
          ),
        ),
        const SizedBox(height: 24),
        const Text(
          'Joining Wi-Fi…',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Text(
          'Connecting to $ssid',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13, color: Colors.grey),
        ),
        const SizedBox(height: 4),
        const Text(
          'This can take up to 30 seconds.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: Colors.grey),
        ),
      ],
    );
  }

  Widget _buildConnected(WifiSharePayload payload) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(Icons.check_circle, color: Colors.greenAccent, size: 20),
            const SizedBox(width: 8),
            Text(
              'Connected ${_formatDuration(_elapsed)}',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Colors.greenAccent,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _buildVpnStatusBar(payload),
        const SizedBox(height: 20),
        _buildInfoBox(
          ssid: payload.ssid,
          proxy: '${payload.proxyIp}:${payload.proxyPort}',
        ),
        const Spacer(),
        SizedBox(
          height: 48,
          child: ElevatedButton.icon(
            onPressed: _busy ? null : _disconnectAndGoHome,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.link_off),
            label: const Text('Disconnect & Back to Home'),
          ),
        ),
      ],
    );
  }

  Widget _buildVpnStatusBar(WifiSharePayload payload) {
    final prefix = payload.hostVpnActive ? 'via host VPN' : 'via host network';
    final (String text, bool showInfo) = switch (_vpnState) {
      VpnTunnelState.active => ('$prefix · all apps', false),
      VpnTunnelState.failed || VpnTunnelState.revoked =>
      ('$prefix · some apps only', true),
      VpnTunnelState.connecting ||
      VpnTunnelState.idle ||
      VpnTunnelState.stopped =>
      ('$prefix · starting all-app tunnel…', false),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF1E222B),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: showInfo
              ? Colors.orangeAccent.withValues(alpha: 0.4)
              : Colors.blueAccent.withValues(alpha: 0.2),
        ),
      ),
      child: Row(
        children: [
          Icon(
            showInfo ? Icons.info_outline : Icons.swap_vert_circle_outlined,
            size: 16,
            color: showInfo ? Colors.orangeAccent : Colors.blueAccent,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
          if (showInfo)
            InkWell(
              onTap: _showVpnFallbackSheet,
              borderRadius: BorderRadius.circular(12),
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(
                  Icons.info_outline,
                  size: 18,
                  color: Colors.orangeAccent,
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _showVpnFallbackSheet() {
    final reason = switch (_vpnDetail) {
      'userDenied' =>
      'VPN permission was denied. Android will route only apps that honor '
          'system proxy settings.',
      _ => 'All-app tunnel could not start. Android will route only apps that '
          'honor system proxy settings.',
    };
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1E222B),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Some apps only',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
                Text(
                  reason,
                  style: const TextStyle(fontSize: 13, color: Colors.grey),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  height: 44,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      unawaited(
                        ref.read(vpnTunnelServiceProvider).openVpnSettings(),
                      );
                    },
                    child: const Text('Open Settings'),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 44,
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    child: const Text('Close'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildFailed(WifiJoinResult? result) {
    final message = result == null ? 'Unknown error.' : _failureMessage(result);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(Icons.error_outline, size: 64, color: Colors.redAccent),
        const SizedBox(height: 16),
        const Text(
          'Connection failed',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13, color: Colors.grey),
        ),
        const SizedBox(height: 32),
        SizedBox(
          height: 48,
          child: ElevatedButton.icon(
            onPressed: () => unawaited(_retry()),
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 48,
          child: OutlinedButton.icon(
            onPressed: () => context.pop(),
            icon: const Icon(Icons.arrow_back),
            label: const Text('Back'),
          ),
        ),
      ],
    );
  }

  Widget _buildNoPayload() {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(
                Icons.warning_amber_outlined,
                size: 64,
                color: Colors.orangeAccent,
              ),
              const SizedBox(height: 16),
              const Text(
                'No active payload.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 8),
              const Text(
                'Please scan a QR code first.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: Colors.grey),
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: () => context.go(AppRoutes.homePath),
                child: const Text('Back to Home'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoBox({required String ssid, required String proxy}) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1E222B),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.blueAccent.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          _InfoRow(icon: Icons.wifi, label: 'SSID', value: ssid),
          Divider(
            height: 1,
            thickness: 1,
            color: Colors.white.withValues(alpha: 0.06),
          ),
          _InfoRow(icon: Icons.settings_ethernet, label: 'Proxy', value: proxy),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Icon(icon, size: 18, color: Colors.blueAccent),
          const SizedBox(width: 10),
          SizedBox(
            width: 64,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
          ),
        ],
      ),
    );
  }
}