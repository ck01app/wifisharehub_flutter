// lib/features/client/presentation/client_scan_page.dart
//
// Client 掃描頁占位實作。
// 後續會接入 mobile_scanner 進行 QR Code 掃描。

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:wifisharehub/router/routes.dart';

class ClientScanPage extends StatelessWidget {
  const ClientScanPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Client Scan')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(
                Icons.qr_code_scanner,
                size: 96,
                color: Colors.greenAccent,
              ),
              const SizedBox(height: 16),
              const Text(
                'Client Scan (placeholder)',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'Camera scanner will live here.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 32),
              ElevatedButton(
                onPressed: () => context.push(AppRoutes.clientConnectingPath),
                child: const Text('Simulate Scan Success → Connecting'),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => context.push(AppRoutes.clientManualPath),
                child: const Text('Manual Input'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}