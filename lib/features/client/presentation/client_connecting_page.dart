// lib/features/client/presentation/client_connecting_page.dart
//
// Client 連線中頁占位實作。
// 後續會顯示連 Wi-Fi 與啟動 VPN 轉發的進度。

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:wifisharehub/router/routes.dart';

class ClientConnectingPage extends StatelessWidget {
  const ClientConnectingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Client Connecting')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 24),
              const Text(
                'Client Connecting (placeholder)',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'Wi-Fi join + VPN forwarding progress will live here.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 32),
              ElevatedButton(
                onPressed: () => context.go(AppRoutes.homePath),
                child: const Text('Done → Home'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}