// lib/features/client/presentation/client_manual_page.dart
//
// Client 手動輸入頁占位實作。
// 桌面端備援、QR 損毀時的退路。

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:wifisharehub/router/routes.dart';

class ClientManualPage extends StatelessWidget {
  const ClientManualPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Client Manual')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Client Manual Input (placeholder)',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'Proxy IP / Port input form will live here.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 32),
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
}