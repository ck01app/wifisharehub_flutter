// lib/features/home/presentation/home_page.dart
//
// 首頁：Host / Client 雙大卡片。
//
// 本步驟只做 UI 與導航，不接 QR / 相機 / MethodChannel / l10n。
// 底部保留 AdMob banner 佔位空間，未來接 SDK 時替換 _AdBannerPlaceholder 即可。

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:wifisharehub/core/platform/platform_capabilities.dart';
import 'package:wifisharehub/router/routes.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final canHost = PlatformCapabilities.canBeHost;

    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: const Text('Wi-Fi Share Hub'),
        actions: [
          IconButton(
            icon: const Icon(Icons.language),
            tooltip: 'Language',
            onPressed: () {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Language switch coming soon')),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        // 頂部由 AppBar 處理；底部由 bottomNavigationBar 的 SafeArea 處理。
        top: false,
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Host 卡片
              _ActionCard(
                icon: Icons.wifi_tethering,
                accent: Colors.blueAccent,
                title: 'Host',
                subtitle: 'Share your VPN via Wi-Fi hotspot',
                buttonLabel: canHost
                    ? 'Start Hosting'
                    : 'Not supported on this platform',
                onPressed: canHost
                    ? () => context.go(AppRoutes.hostSetupPath)
                    : null,
                footerNote: canHost
                    ? null
                    : 'Hosting is only available on Android.',
              ),
              const SizedBox(height: 16),
              // Client 卡片
              _ActionCard(
                icon: Icons.qr_code_scanner,
                accent: Colors.greenAccent,
                title: 'Client',
                subtitle: 'Scan a QR code to join a shared VPN',
                buttonLabel: 'Scan QR Code',
                onPressed: () => context.go(AppRoutes.clientScanPath),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: const SafeArea(
        top: false,
        child: _AdBannerPlaceholder(),
      ),
    );
  }
}

/// 首頁的可點擊大卡片。
///
/// `onPressed == null` 時視為停用：圖示、標題、邊框、按鈕全部灰化。
class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.buttonLabel,
    required this.onPressed,
    this.footerNote,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final String buttonLabel;
  final VoidCallback? onPressed;
  final String? footerNote;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final effectiveAccent = enabled ? accent : Colors.grey;
    final titleColor = enabled ? Colors.white : Colors.grey;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1E222B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: effectiveAccent.withValues(alpha: 0.4),
          width: 1,
        ),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 40, color: effectiveAccent),
          const SizedBox(height: 12),
          Text(
            title,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: titleColor,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 13, color: Colors.grey),
          ),
          if (footerNote != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(Icons.info_outline, size: 14, color: Colors.grey),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    footerNote!,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: onPressed,
              style: ElevatedButton.styleFrom(
                backgroundColor: effectiveAccent,
                foregroundColor: enabled ? Colors.black : Colors.grey,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(buttonLabel),
            ),
          ),
        ],
      ),
    );
  }
}

/// AdMob banner 佔位。
///
/// 本階段不接 Google Mobile Ads SDK，只用固定高度保留版面，
/// 避免未來接入時首頁內容跳動。未來直接替換此 widget 內容即可。
class _AdBannerPlaceholder extends StatelessWidget {
  const _AdBannerPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 50,
      color: const Color(0xFF1E222B),
      alignment: Alignment.center,
      child: const Text(
        'Ad Banner (placeholder)',
        style: TextStyle(fontSize: 11, color: Colors.grey),
      ),
    );
  }
}