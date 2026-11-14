// lib/features/host/presentation/host_active_page.dart

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:wifisharehub/features/host/application/host_active_controller.dart';
import 'package:wifisharehub/features/host/application/proxy_service.dart';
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
  bool _busy = false;
  bool _running = false;
  int? _activePort;
  String? _error;

  // 熱點真實資訊
  String? _hotspotSsid;
  String? _hotspotPassword;
  String? _hotspotIp;

  @override
  void initState() {
    super.initState();
    _refreshStatus();
  }

  Future<void> _refreshStatus() async {
    try {
      final status = await ref.read(proxyServiceProvider).getStatus();
      if (!mounted) return;
      setState(() {
        _running = status.running;
        _activePort = status.port;
        _hotspotSsid = status.ssid;
        _hotspotPassword = status.password;
        _hotspotIp = status.ip;
      });
    } catch (_) {
      // 狀態查詢失敗不阻塞 UI
    }
  }

  Future<void> _startProxy(int port) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final actualPort = await ref.read(proxyServiceProvider).startProxy(port: port);

      // 轮询等待原生层完成热点启动与 IP 获取（最多等 10 秒）
      ProxyStatus? status;
      for (int i = 0; i < 20; i++) {
        await Future.delayed(const Duration(milliseconds: 500));
        status = await ref.read(proxyServiceProvider).getStatus();
        if (status.running && status.ip != null && status.ip!.isNotEmpty) {
          break;
        }
      }

      if (!mounted) return;
      setState(() {
        _running = status?.running ?? true;
        _activePort = status?.port ?? actualPort;
        _hotspotSsid = status?.ssid;
        _hotspotPassword = status?.password;
        _hotspotIp = status?.ip;
      });
    } on ProxyException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.code == 'PROXY_ALREADY_RUNNING'
          ? 'Proxy is already running.'
          : 'Failed to start proxy: ${e.message ?? e.code}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stopProxy() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(proxyServiceProvider).stopProxy();
      if (!mounted) return;
      setState(() {
        _running = false;
        _activePort = null;
        _hotspotSsid = null;
        _hotspotPassword = null;
        _hotspotIp = null;
      });
    } on ProxyException catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Failed to stop proxy: ${e.message ?? e.code}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // 僅在 running 且真實 SSID / 密碼 / IP / Port 皆就緒時回傳 JSON 字串，
  // 否則回傳 null。嚴禁 fallback 到 Flutter 端 payload，避免 QR 編碼假資料。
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

  Widget _buildQrSection() {
    final qrData = _buildQrPayload();

    return Container(
      constraints: const BoxConstraints(minHeight: 200),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1E222B),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: Colors.blueAccent.withValues(alpha: 0.3)),
      ),
      child: _buildQrContent(qrData),
    );
  }

  Widget _buildQrContent(String? qrData) {
    if (!_running) {
      return const Text(
        'Start proxy to generate QR code',
        style: TextStyle(color: Colors.grey),
      );
    }

    if (qrData == null) {
      return const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(height: 12),
          Text(
            'Waiting for hotspot info...',
            style: TextStyle(color: Colors.grey, fontSize: 13),
          ),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
          ),
          child: QrImageView(
            data: qrData,
            version: QrVersions.auto,
            size: 200,
            backgroundColor: Colors.white,
            errorCorrectionLevel: QrErrorCorrectLevel.M,
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Scan to join',
          style: TextStyle(color: Colors.grey, fontSize: 12),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final payload = ref.watch(activePayloadProvider);

    if (payload == null) {
      return Scaffold(
        appBar: AppBar(centerTitle: false, title: const Text('Host Active')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.warning_amber_outlined,
                    size: 48, color: Colors.orangeAccent),
                const SizedBox(height: 16),
                const Text('No active payload.',
                    style: TextStyle(fontSize: 16)),
                const SizedBox(height: 8),
                const Text('Start a host setup first.',
                    style: TextStyle(fontSize: 13, color: Colors.grey)),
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

    return Scaffold(
      appBar: AppBar(centerTitle: false, title: const Text('Host Active')),
      body: SafeArea(
        top: false,
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _InfoCard(
                label: 'SSID',
                value: _running && _hotspotSsid != null
                    ? _hotspotSsid!
                    : payload.ssid,
                icon: Icons.wifi,
              ),
              const SizedBox(height: 12),
              _InfoCard(
                label: 'Password',
                value: _running && _hotspotPassword != null
                    ? _hotspotPassword!
                    : payload.password,
                icon: Icons.lock_outline,
              ),
              const SizedBox(height: 12),
              _InfoCard(
                label: 'Proxy',
                value: _running
                    ? '${_hotspotIp ?? payload.proxyIp}:${_activePort ?? payload.proxyPort}'
                    : '${payload.proxyIp}:${payload.proxyPort} (not started)',
                icon: Icons.settings_ethernet,
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!,
                    style: const TextStyle(
                        color: Colors.redAccent, fontSize: 13)),
              ],
              const SizedBox(height: 24),
              SizedBox(
                height: 50,
                child: _busy
                    ? const Center(child: CircularProgressIndicator())
                    : ElevatedButton.icon(
                  onPressed: _running
                      ? _stopProxy
                      : () => _startProxy(payload.proxyPort),
                  icon: Icon(_running
                      ? Icons.stop_circle_outlined
                      : Icons.play_circle_outline),
                  label: Text(_running ? 'Stop Proxy' : 'Start Proxy'),
                ),
              ),
              const SizedBox(height: 16),
              _buildQrSection(),
              const SizedBox(height: 24),
              SizedBox(
                height: 50,
                child: OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () async {
                    if (_running) await _stopProxy();
                    ref.read(activePayloadProvider.notifier).clear();
                    if (mounted) context.go(AppRoutes.homePath);
                  },
                  child: const Text('Stop & Back to Home'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1E222B),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Colors.blueAccent.withValues(alpha: 0.3),
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Icon(icon, size: 20, color: Colors.blueAccent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 15,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}