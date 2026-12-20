// lib/features/client/presentation/client_connecting_page.dart
//
// Client Connecting / Connected 頁（步驟十狀態機版）。
//
// 狀態機（由 wifiJoinControllerProvider 驅動）：
//   idle      → 顯示 spinner（post-frame 會自動 join）
//   joining   → 顯示 spinner，返回鍵暫時封鎖
//   connected → Connected HH:MM:SS + SSID/Proxy 資訊框 + Disconnect
//   failed    → 錯誤訊息 + Retry（主要）+ Back（次要）
//
// 系統返回鍵（PopScope）：
//   failed    → 正常 pop 回掃描頁（掃描頁會自動 rescan）
//   connected → 等同 Disconnect：forget → clear → go(home)
//   joining   → 封鎖（避免半完成狀態）
//
// Disconnect 級聯：forget Wi-Fi → clear(payload) → go(home)。
// 步驟十一會在最前面插入「停 VPN／代理」。
//
// 計時器於進入 connected 狀態時啟動，離開時停止；
// 起點使用 controller 給的 connectedAt（proxy 可達性通過的瞬間），
// 而非頁面進入時間。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:wifisharehub/core/wifi/wifi_join_service.dart';
import 'package:wifisharehub/features/client/application/client_payload_controller.dart';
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
  Timer? _ticker;
  Duration _elapsed = Duration.zero;
  bool _busy = false;

  @override
  void initState() {
    super.initState();

    // 監聽連線狀態轉換，管理計時器
    _joinSub = ref.listenManual<WifiJoinState>(
      wifiJoinControllerProvider,
      _onJoinStateChanged,
    );

    // 第一幀後觸發 join（避免在 initState 內修改 provider）
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _startJoinIfNeeded();
    });
  }

  @override
  void dispose() {
    _joinSub?.close();
    _ticker?.cancel();
    super.dispose();
  }

  // ── 狀態機 ──────────────────────────────────────────────

  void _onJoinStateChanged(WifiJoinState? prev, WifiJoinState next) {
    final wasConnected = prev?.phase == WifiJoinPhase.connected;
    final isConnected = next.phase == WifiJoinPhase.connected;

    if (!wasConnected && isConnected && next.connectedAt != null) {
      _startTicker(next.connectedAt!);
    } else if (wasConnected && !isConnected) {
      _stopTicker();
    }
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

  Future<void> _disconnectAndGoHome() async {
    if (_busy) return;
    setState(() => _busy = true);

    // 級聯清理：forget Wi-Fi → clear(payload) → 導航
    final payload = ref.read(clientPayloadProvider);
    if (payload != null) {
      await ref.read(wifiJoinControllerProvider.notifier).forget(payload.ssid);
    }
    ref.read(clientPayloadProvider.notifier).clear();

    if (!mounted) return;
    context.go(AppRoutes.homePath);
  }

  Future<void> _retry() async {
    final payload = ref.read(clientPayloadProvider);
    if (payload == null) return;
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

  // ── Build ───────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final payload = ref.watch(clientPayloadProvider);
    final joinState = ref.watch(wifiJoinControllerProvider);

    if (payload == null) {
      return _buildNoPayload();
    }

    final phase = joinState.phase;
    final canPop = phase == WifiJoinPhase.failed;

    return PopScope<Object?>(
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
            const Icon(Icons.check_circle,
                color: Colors.greenAccent, size: 20),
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

  Widget _buildFailed(WifiJoinResult? result) {
    final message =
    result == null ? 'Unknown error.' : _failureMessage(result);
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
              const Icon(Icons.warning_amber_outlined,
                  size: 64, color: Colors.orangeAccent),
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
          _InfoRow(
              icon: Icons.settings_ethernet, label: 'Proxy', value: proxy),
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