// lib/features/host/presentation/host_setup_page.dart
//
// Host Setup 頁面。
//
// SSID：唯讀，由 HostIdentityRepository 生成並持久化。
// 密碼：可編輯；提供「重新生成」與「複製」。
// Proxy Port：可編輯，預設 8080。
// Proxy IP：唯讀常數（kDefaultProxyIp）。
//
// 點擊 Start Hosting 時：
//   1. 從 state.buildPayload() 取得 WifiSharePayload
//   2. 寫入 activePayloadProvider
//   3. context.go(AppRoutes.hostActivePath)
//
// 本步驟不啟動原生服務，Host Active 只顯示 payload 文字預覽。

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:wifisharehub/core/constants/proxy_constants.dart';
import 'package:wifisharehub/features/host/application/host_active_controller.dart';
import 'package:wifisharehub/features/host/application/host_setup_controller.dart';
import 'package:wifisharehub/router/routes.dart';

class HostSetupPage extends ConsumerStatefulWidget {
  const HostSetupPage({super.key});

  @override
  ConsumerState<HostSetupPage> createState() => _HostSetupPageState();
}

class _HostSetupPageState extends ConsumerState<HostSetupPage> {
  late final TextEditingController _passwordController;
  late final TextEditingController _portController;

  @override
  void initState() {
    super.initState();
    final initial = ref.read(hostSetupControllerProvider);
    _passwordController = TextEditingController(text: initial.password);
    _portController = TextEditingController(text: initial.proxyPortInput);
  }

  @override
  void dispose() {
    _passwordController.dispose();
    _portController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(hostSetupControllerProvider, (previous, next) {
      if (previous == null) return;
      if (next.password != previous.password &&
          _passwordController.text != next.password) {
        _passwordController.text = next.password;
      }
      if (next.proxyPortInput != previous.proxyPortInput &&
          _portController.text != next.proxyPortInput) {
        _portController.text = next.proxyPortInput;
      }
    });

    final state = ref.watch(hostSetupControllerProvider);
    final controller = ref.read(hostSetupControllerProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: const Text('Host Setup'),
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
        top: false,
        bottom: false,
        child: state.isLoading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SectionCard(
                title: 'Hotspot SSID',
                child: Text(
                  state.ssid,
                  style: const TextStyle(
                    fontSize: 16,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _SectionCard(
                title: 'Password',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _passwordController,
                      decoration: InputDecoration(
                        hintText: 'Enter or regenerate password',
                        errorText: state.passwordError,
                      ),
                      onChanged: controller.setPassword,
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        TextButton.icon(
                          icon: const Icon(Icons.refresh, size: 18),
                          label: const Text('Regenerate'),
                          onPressed: controller.regeneratePassword,
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.copy, size: 18),
                          label: const Text('Copy'),
                          onPressed: state.password.isEmpty
                              ? null
                              : () async {
                            await Clipboard.setData(
                              ClipboardData(text: state.password),
                            );
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context)
                                .showSnackBar(
                              const SnackBar(
                                content: Text('Password copied'),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _SectionCard(
                title: 'Proxy Port',
                child: TextField(
                  controller: _portController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                  ],
                  decoration: InputDecoration(
                    hintText: '$kDefaultProxyPort',
                    errorText: state.proxyPortError,
                  ),
                  onChanged: controller.setProxyPortInput,
                ),
              ),
              const SizedBox(height: 16),
              _SectionCard(
                title: 'Proxy IP',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      kDefaultProxyIp,
                      style: const TextStyle(
                        fontSize: 16,
                        fontFamily: 'monospace',
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Detected automatically on Android in a later step.',
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.grey,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                height: 50,
                child: ElevatedButton(
                  onPressed: state.isValid ? _onStartHosting : null,
                  child: const Text('Start Hosting'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _onStartHosting() {
    final state = ref.read(hostSetupControllerProvider);
    final payload = state.buildPayload();
    if (payload == null) return;

    ref.read(activePayloadProvider.notifier).set(payload);
    context.go(AppRoutes.hostActivePath);
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1E222B),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Colors.blueAccent.withValues(alpha: 0.3),
          width: 1,
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 13,
              color: Colors.grey,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}