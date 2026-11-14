// lib/app.dart
//
// 應用程式根 Widget。
//
// 本檔案只負責：
//   1. 建立（且僅建立一次）GoRouter 實例
//   2. 提供 MaterialApp.router 的組態（theme / title / routerConfig）
//
// 所有業務邏輯、頁面、狀態都應該在 features/ 中，
// 本檔案不應該再增加任何業務程式碼。

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:wifisharehub/router/app_router.dart';

class WifiShareHubApp extends StatefulWidget {
  const WifiShareHubApp({super.key});

  @override
  State<WifiShareHubApp> createState() => _WifiShareHubAppState();
}

class _WifiShareHubAppState extends State<WifiShareHubApp> {
  // 整個 App 生命週期只建立一次 router。
  // 若寫在 build() 中，每次 rebuild 都會重建 router 並遺失導航棧。
  // 未來引入 Riverpod 後，改為 ref.watch(appRouterProvider) 即可。
  late final GoRouter _router = createAppRouter();

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Wi-Fi Share Hub',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF12141C),
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.blueAccent,
          brightness: Brightness.dark,
        ),
      ),
      routerConfig: _router,
    );
  }
}