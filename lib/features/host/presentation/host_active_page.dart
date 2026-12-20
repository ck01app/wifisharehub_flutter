// lib/features/host/presentation/host_active_page.dart
//
// Host Active 頁：一頁化 + 緊湊版型（無 AppBar）。
//
// 進入即自動啟動代理 + 熱點（Port 固定 kDefaultProxyPort）。
// 佈局順序（為底部廣告預留空間）：
//   1. 合併資訊框：SSID / Password / Proxy 各佔一行
//   2. Active Client List 按鈕 → 打開 bottom sheet（階段 D）
//   3. QR Code（180px，白底）
//   4. Stop & Back to Home
// 無 AppBar；Android 系統返回鍵由 PopScope 攔截，行為同 Stop & Back。

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:wifisharehub/core/constants/proxy_constants.dart';
import 'package:wifisharehub/features/host/application/proxy_service.dart';
import 'package:wifisharehub/features/host/presentation/widgets/active_clients_sheet.dart';
import 'package:wifisharehub/router/routes.dart';

final proxyServiceProvider = Provider<ProxyService>((ref) {
  return MethodChannelProxyService();
});

class HostActivePage extends ConsumerStatefulWidget {
  const HostActivePage({super.key});

  @override
  ConsumerState<HostActivePage> createState() => _HostActivePageState();
}

class _HostActivePageState extends ConsumerState<HostActivePage> {
  bool _busy = true;
  bool _running = false;
  int? _activePort;
  String? _error;

  String? _hotspotSsid;
  String? _hotspotPassword;
  String? _hotspotIp;

  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    _startProxy();
  }

  Future<void> _startProxy() async {
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final service = ref.read(proxyServiceProvider);

      var status = await service.getStatus();

      if (!status.running) {
        try {
          await service.startProxy(port: kDefaultProxyPort);
        } on ProxyException catch (e) {
          if (e.code != 'PROXY_ALREADY_RUNNING') rethrow;
        }

        for (int i = 0; i < 20; i++) {
          await Future.delayed(const Duration(milliseconds: 500));
          status = await service.getStatus();
          if (status.running && status.ip != null && status.ip!.isNotEmpty) {
            break;
          }
        }
      }

      if (!mounted) return;
      setState(() {
        _running = status.running;
        _activePort = status.port;
        _hotspotSsid = status.ssid;
        _hotspotPassword = status.password;
        _hotspotIp = status.ip;
        _busy = false;
        if (!status.running) {
          _error = 'Failed to start. Please retry.';
        }
      });
    } on ProxyException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Failed to start: ${e.message ?? e.code}';
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Failed to start: $e';
        _busy = false;
      });
    }
  }

  Future<void> _stopAndGoHome() async {
    setState(() => _busy = true);
    try {
      await ref.read(proxyServiceProvider).stopProxy();
    } catch (_) {
      // 即使 stop 失敗仍回首頁，避免使用者卡住
    }
    if (!mounted) return;
    context.go(AppRoutes.homePath);
  }

  void _openActiveClients() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ActiveClientsSheet(
        service: ref.read(proxyServiceProvider),
      ),
    );
  }

  String? _buildQrPayload() {
    final ssid = _hotspotSsid;
    final password = _hotspotPassword;
    final ip = _hotspotIp;
    final port = _activePort;

    if (!_running ||
        ssid == null || ssid.isEmpty ||
        password == null || password.isEmpty ||
        ip == null || ip.isEmpty ||
        port == null) {
      return null;
    }

    try {
      return jsonEncode({
        'v': 1,
        'sP': ssid,
        'pW': password,
        'ip': ip,
        'port': port,
      });
    } catch (_) {
      return null;
    }
  }

  void _togglePassword() {
    setState(() => _obscurePassword = !_obscurePassword);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _stopAndGoHome();
      },
      child: Scaffold(
        body: SafeArea(child: _buildBody()),
      ),
    );
  }

  Widget _buildBody() {
    if (_busy) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Starting hotspot and proxy...',
                style: TextStyle(fontSize: 13, color: Colors.grey)),
          ],
        ),
      );
    }

    if (!_running) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.error_outline, size: 64, color: Colors.redAccent),
            const SizedBox(height: 16),
            const Text(
              'Failed to start hosting',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              _error ?? 'Unknown error',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: Colors.grey),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: _startProxy,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => context.go(AppRoutes.homePath),
              child: const Text('Back to Home'),
            ),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildCompactInfoBox(),
          const SizedBox(height: 16),
          SizedBox(
            height: 46,
            child: OutlinedButton.icon(
              onPressed: _openActiveClients,
              icon: const Icon(Icons.devices, size: 18),
              label: const Text('Active Client List'),
            ),
          ),
          const SizedBox(height: 16),
          _buildQrSection(),
          const SizedBox(height: 16),
          SizedBox(
            height: 48,
            child: ElevatedButton.icon(
              onPressed: _stopAndGoHome,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.stop_circle_outlined),
              label: const Text('Stop & Back to Home'),
            ),
          ),
        ],
      ),
    );
  }

  /// SSID / Password / Proxy 合併成一個緊湊容器，每項佔一行。
  Widget _buildCompactInfoBox() {
    final passwordValue = _hotspotPassword == null
        ? '-'
        : (_obscurePassword
        ? '•' * _hotspotPassword!.length
        : _hotspotPassword!);

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1E222B),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Colors.blueAccent.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        children: [
          _CompactInfoRow(
            icon: Icons.wifi,
            label: 'SSID',
            value: _hotspotSsid ?? '-',
          ),
          _rowDivider(),
          _CompactInfoRow(
            icon: Icons.lock_outline,
            label: 'Password',
            value: passwordValue,
            trailing: IconButton(
              visualDensity: VisualDensity.compact,
              icon: Icon(
                _obscurePassword ? Icons.visibility : Icons.visibility_off,
                size: 18,
              ),
              tooltip: _obscurePassword ? 'Show password' : 'Hide password',
              onPressed: _togglePassword,
            ),
          ),
          _rowDivider(),
          _CompactInfoRow(
            icon: Icons.settings_ethernet,
            label: 'Proxy',
            value: '${_hotspotIp ?? '-'}:${_activePort ?? kDefaultProxyPort}',
          ),
        ],
      ),
    );
  }

  Widget _rowDivider() => Divider(
    height: 1,
    thickness: 1,
    color: Colors.white.withValues(alpha: 0.06),
  );

  Widget _buildQrSection() {
    final qrData = _buildQrPayload();
    if (qrData == null) {
      return Container(
        constraints: const BoxConstraints(minHeight: 180),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFF1E222B),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: Colors.blueAccent.withValues(alpha: 0.3)),
        ),
        child: const Text('Waiting for hotspot info...',
            style: TextStyle(color: Colors.grey)),
      );
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1E222B),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: Colors.blueAccent.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(6),
            ),
            child: QrImageView(
              data: qrData,
              version: QrVersions.auto,
              size: 180,
              backgroundColor: Colors.white,
              errorCorrectionLevel: QrErrorCorrectLevel.M,
            ),
          ),
          const SizedBox(height: 8),
          const Text('Scan to join',
              style: TextStyle(color: Colors.grey, fontSize: 12)),
        ],
      ),
    );
  }
}

/// 合併資訊框內的單行：icon + 固定寬度 label + 可省略的 value + 可選 trailing。
class _CompactInfoRow extends StatelessWidget {
  const _CompactInfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final String value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 8, trailing == null ? 12 : 4, 8),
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
              style: const TextStyle(
                fontSize: 14,
                fontFamily: 'monospace',
              ),
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
          ),
          ? trailing,
        ],
      ),
    );
  }
}