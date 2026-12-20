// lib/features/client/presentation/client_scan_page.dart
//
// Client 掃描頁（S2 沉浸式，無 AppBar）。
//
// 兩態：
//   scanning — 相機全屏 + 綠色掃描框 + 浮動返回鍵
//   error    — 解析失敗，顯示錯誤與 Rescan
//
// 掃描成功：
//   set(clientPayloadProvider) → push(connecting)
//   從 connecting 返回時自動 rescan。
//
// 版本不匹配錯誤（Unsupported QR payload version）顯示友好升級提示。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:wifisharehub/features/client/application/client_payload_controller.dart';
import 'package:wifisharehub/features/shared/domain/wifi_share_payload.dart';
import 'package:wifisharehub/router/routes.dart';

class ClientScanPage extends ConsumerStatefulWidget {
  const ClientScanPage({super.key});

  @override
  ConsumerState<ClientScanPage> createState() => _ClientScanPageState();
}

enum _ScanState { scanning, error }

class _ClientScanPageState extends ConsumerState<ClientScanPage>
    with WidgetsBindingObserver {
  final MobileScannerController _controller = MobileScannerController();

  _ScanState _state = _ScanState.scanning;
  String? _errorMessage;
  bool _navigating = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_controller.value.hasCameraPermission) return;
    switch (state) {
      case AppLifecycleState.resumed:
        if (_state == _ScanState.scanning) {
          unawaited(_safeStart());
        }
        break;
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        unawaited(_safeStop());
        break;
    }
  }

  Future<void> _safeStart() async {
    try {
      await _controller.start();
    } catch (_) {
      // 已啟動或相機暫時不可用，忽略
    }
  }

  Future<void> _safeStop() async {
    try {
      await _controller.stop();
    } catch (_) {
      // 已停止或相機未就緒，忽略
    }
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_state != _ScanState.scanning) return;
    if (_navigating) return;
    if (capture.barcodes.isEmpty) return;

    final rawValue = capture.barcodes.first.rawValue;
    if (rawValue == null || rawValue.isEmpty) return;

    _navigating = true;
    await _safeStop();
    if (!mounted) return;

    try {
      final payload = WifiSharePayload.fromJsonString(rawValue);
      if (!mounted) return;

      ref.read(clientPayloadProvider.notifier).set(payload);

      await context.push(AppRoutes.clientConnectingPath);
      if (!mounted) return;

      // 從 Connecting 返回，恢復掃描
      _navigating = false;
      _rescan();
    } on FormatException catch (e) {
      if (!mounted) return;
      _navigating = false;
      setState(() {
        _errorMessage = e.message;
        _state = _ScanState.error;
      });
    }
  }

  void _rescan() {
    setState(() {
      _state = _ScanState.scanning;
      _errorMessage = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_safeStart());
    });
  }

  void _goHome() {
    context.go(AppRoutes.homePath);
  }

  String _friendlyError(String? message) {
    if (message == null || message.isEmpty) return 'Unknown error';
    if (message.startsWith('Unsupported QR payload version')) {
      return 'Host app is newer than this client.\n'
          'Please update this app to the latest version.';
    }
    return message;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _state == _ScanState.scanning
          ? _buildScannerView()
          : _buildErrorView(),
    );
  }

  Widget _buildScannerView() {
    return Stack(
      fit: StackFit.expand,
      children: [
        MobileScanner(
          controller: _controller,
          onDetect: _onDetect,
          errorBuilder: (context, error) => _buildCameraErrorView(error),
        ),
        const IgnorePointer(child: _ScannerOverlay()),
        Positioned(
          top: 12,
          left: 12,
          child: SafeArea(
            child: Material(
              color: Colors.black54,
              shape: const CircleBorder(),
              child: IconButton(
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                tooltip: 'Back to Home',
                onPressed: _goHome,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCameraErrorView(MobileScannerException error) {
    final message = error.errorCode == MobileScannerErrorCode.permissionDenied
        ? 'Camera permission is required to scan QR codes.'
        : 'Camera error: ${error.errorCode.name}';
    return Container(
      color: Colors.black,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.no_photography_outlined,
              size: 64, color: Colors.orangeAccent),
          const SizedBox(height: 16),
          Text(message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white)),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: () => unawaited(_safeStart()),
            child: const Text('Retry'),
          ),
          TextButton(
            onPressed: _goHome,
            child: const Text('Back to Home'),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorView() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.error_outline,
                size: 64, color: Colors.redAccent),
            const SizedBox(height: 16),
            const Text(
              'Invalid QR code',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              _friendlyError(_errorMessage),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: Colors.grey),
            ),
            const SizedBox(height: 32),
            ElevatedButton(
              onPressed: _rescan,
              child: const Text('Rescan'),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: _goHome,
              child: const Text('Back to Home'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScannerOverlay extends StatelessWidget {
  const _ScannerOverlay();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const Spacer(),
        LayoutBuilder(
          builder: (context, constraints) {
            final side = constraints.maxWidth * 0.65;
            return SizedBox(
              width: side,
              height: side,
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.greenAccent, width: 3),
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            );
          },
        ),
        const Spacer(),
        const Padding(
          padding: EdgeInsets.only(bottom: 32),
          child: Text(
            'Align the QR code within the frame',
            style: TextStyle(color: Colors.white70, fontSize: 13),
          ),
        ),
      ],
    );
  }
}