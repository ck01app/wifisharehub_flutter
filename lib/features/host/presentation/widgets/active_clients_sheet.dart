// lib/features/host/presentation/widgets/active_clients_sheet.dart
//
// Active Client List 的 modal 內容（bottom sheet）。
//
// 策略 P1：僅在 modal 開啟時每 3 秒輪詢 getStatus()，關閉即停。
// 表格兩列：IP / Last Seen（12s / 1m / 2h）。
// 代理已停止時顯示提示與手動 Close，不自動關閉。

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:wifisharehub/features/host/application/proxy_service.dart';

class ActiveClientsSheet extends StatefulWidget {
  const ActiveClientsSheet({super.key, required this.service});

  /// 由呼叫端傳入，避免此 widget 直接依賴 Riverpod provider，
  /// 方便單元測試替換為 fake service。
  final ProxyService service;

  @override
  State<ActiveClientsSheet> createState() => _ActiveClientsSheetState();
}

class _ActiveClientsSheetState extends State<ActiveClientsSheet> {
  static const _pollInterval = Duration(seconds: 3);

  Timer? _timer;
  bool _loading = true;
  bool _hostStopped = false;
  String? _error;
  List<ProxyClient> _clients = const [];

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(_pollInterval, (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final status = await widget.service.getStatus();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = null;
        if (!status.running) {
          _hostStopped = true;
          _clients = const [];
        } else {
          _hostStopped = false;
          _clients = status.clients;
        }
      });
    } on ProxyException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message ?? e.code;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  String _formatLastSeen(int lastSeenEpochMs) {
    final diffMs =
        DateTime.now().millisecondsSinceEpoch - lastSeenEpochMs;
    if (diffMs <= 0) return '0s';
    final seconds = diffMs ~/ 1000;
    if (seconds < 60) return '${seconds}s';
    final minutes = seconds ~/ 60;
    if (minutes < 60) return '${minutes}m';
    final hours = minutes ~/ 60;
    return '${hours}h';
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Active Client List',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            _buildContent(),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_hostStopped) {
      return _buildMessage(
        icon: Icons.warning_amber_outlined,
        iconColor: Colors.orangeAccent,
        title: 'Host is not running',
        subtitle: 'It may have been stopped from the notification.',
      );
    }
    if (_error != null) {
      return _buildMessage(
        icon: Icons.error_outline,
        iconColor: Colors.redAccent,
        title: 'Failed to refresh',
        subtitle: _error!,
      );
    }
    if (_clients.isEmpty) {
      return _buildMessage(
        icon: Icons.devices_other,
        iconColor: Colors.grey,
        title: 'No active clients',
        subtitle: 'Clients using the proxy will appear here.',
      );
    }
    return _buildTable();
  }

  Widget _buildMessage({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          Icon(icon, size: 48, color: iconColor),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }

  Widget _buildTable() {
    final dividerColor = Colors.white.withValues(alpha: 0.06);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Header
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: const [
              Expanded(
                child: Text(
                  'IP',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey,
                  ),
                ),
              ),
              SizedBox(
                width: 80,
                child: Text(
                  'Last Seen',
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey,
                  ),
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, thickness: 1, color: dividerColor),
        // Rows
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 300),
          child: ListView.separated(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: _clients.length,
            separatorBuilder: (_, _) =>
                Divider(height: 1, thickness: 1, color: dividerColor),
            itemBuilder: (context, index) {
              final client = _clients[index];
              return Padding(
                padding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        client.ip,
                        style: const TextStyle(
                          fontSize: 14,
                          fontFamily: 'monospace',
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    SizedBox(
                      width: 80,
                      child: Text(
                        _formatLastSeen(client.lastSeenEpochMs),
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                          fontSize: 14,
                          fontFamily: 'monospace',
                          color: Colors.grey,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}