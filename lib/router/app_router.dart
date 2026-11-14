// lib/router/app_router.dart
//
// GoRouter 實例工廠。
//
// 使用 createAppRouter() 而非全域 final，方便未來在 Riverpod
// 的 Provider 中建立與釋放（測試時可建立獨立實例）。

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:wifisharehub/core/platform/platform_capabilities.dart';
import 'package:wifisharehub/features/client/presentation/client_connecting_page.dart';
import 'package:wifisharehub/features/client/presentation/client_manual_page.dart';
import 'package:wifisharehub/features/client/presentation/client_scan_page.dart';
import 'package:wifisharehub/features/home/presentation/home_page.dart';
import 'package:wifisharehub/features/host/presentation/host_active_page.dart';
import 'package:wifisharehub/features/host/presentation/host_setup_page.dart';
import 'package:wifisharehub/router/routes.dart';

/// 建立應用程式的 GoRouter 實例。
///
/// 呼叫端應只建立一次（例如在 app.dart 中），
/// 重複建立會遺失導航棧。
GoRouter createAppRouter() {
  return GoRouter(
    initialLocation: AppRoutes.homePath,
    // 開發期打開，可在 console 看到每次導航與 redirect 的決策過程。
    // 上線前可改為 false。
    debugLogDiagnostics: true,
    redirect: _globalRedirect,
    errorBuilder: _errorBuilder,
    routes: [
      GoRoute(
        path: AppRoutes.homePath,
        pageBuilder: (context, state) => MaterialPage(
          key: state.pageKey,
          child: const HomePage(),
        ),
      ),
      GoRoute(
        path: AppRoutes.hostSetupPath,
        pageBuilder: (context, state) => MaterialPage(
          key: state.pageKey,
          child: const HostSetupPage(),
        ),
      ),
      GoRoute(
        path: AppRoutes.hostActivePath,
        pageBuilder: (context, state) => MaterialPage(
          key: state.pageKey,
          child: const HostActivePage(),
        ),
      ),
      GoRoute(
        path: AppRoutes.clientScanPath,
        pageBuilder: (context, state) => MaterialPage(
          key: state.pageKey,
          child: const ClientScanPage(),
        ),
      ),
      GoRoute(
        path: AppRoutes.clientConnectingPath,
        pageBuilder: (context, state) => MaterialPage(
          key: state.pageKey,
          child: const ClientConnectingPage(),
        ),
      ),
      GoRoute(
        path: AppRoutes.clientManualPath,
        pageBuilder: (context, state) => MaterialPage(
          key: state.pageKey,
          child: const ClientManualPage(),
        ),
      ),
    ],
  );
}

/// 全域路由守衛。
///
/// 目前僅一條規則：當前平台不能作為 Host 時，
/// 任何 /host/* 的導航一律改寫回首頁。
///
/// 未來要加的守衛（例如「Client 已連線時禁止再進掃描頁」）
/// 都應該擴充在這個函式內，保持守衛邏輯的單一入口。
String? _globalRedirect(BuildContext context, GoRouterState state) {
  final path = state.uri.path;
  final isHostPath = path.startsWith('/host');
  if (isHostPath && !PlatformCapabilities.canBeHost) {
    return AppRoutes.homePath;
  }
  return null;
}

/// 未知路徑的錯誤頁。
Widget _errorBuilder(BuildContext context, GoRouterState state) {
  return Scaffold(
    appBar: AppBar(title: const Text('Page Not Found')),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.error_outline,
              size: 64,
              color: Colors.orangeAccent,
            ),
            const SizedBox(height: 16),
            Text(
              'No route defined for: ${state.uri.path}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14),
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () => context.go(AppRoutes.homePath),
              child: const Text('Go Home'),
            ),
          ],
        ),
      ),
    ),
  );
}