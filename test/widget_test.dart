// test/widget_test.dart
//
// 首頁 smoke test。
// 驗證 App 能在 go_router 骨架下啟動，並顯示雙卡片（Host / Client）。
// Host 按鈕文字依 PlatformCapabilities.canBeHost 切換，測試同步判斷。

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:wifisharehub/app.dart';
import 'package:wifisharehub/core/platform/platform_capabilities.dart';

void main() {
  testWidgets('Home page shows Host and Client cards', (
      WidgetTester tester,
      ) async {
    await tester.pumpWidget(
      const ProviderScope(child: WifiShareHubApp()),
    );

    // 等 GoRouter 完成 initial redirect 與首頁建構。
    await tester.pumpAndSettle();

    // AppBar 標題。
    expect(find.text('Wi-Fi Share Hub'), findsOneWidget);

    // 兩張卡片標題。
    expect(find.text('Host'), findsOneWidget);
    expect(find.text('Client'), findsOneWidget);

    // Client 按鈕永遠啟用。
    expect(find.text('Scan QR Code'), findsOneWidget);

    // Host 按鈕依平台能力顯示不同文字。
    if (PlatformCapabilities.canBeHost) {
      expect(find.text('Start Hosting'), findsOneWidget);
    } else {
      expect(find.text('Not supported on this platform'), findsOneWidget);
      expect(
        find.text('Hosting is only available on Android.'),
        findsOneWidget,
      );
    }
  });
}