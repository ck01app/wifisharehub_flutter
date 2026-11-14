// lib/features/host/application/host_active_controller.dart
//
// 保存「當前要分享的 payload」，供 Host Active 頁面讀取。
//
// 用 Riverpod 而非 GoRouter 的 extra 傳遞，原因是：
//   - extra 在直接深鏈到 /host/active 時會遺失
//   - Riverpod 狀態可跨頁面、跨重建穩定存活
//   - 未來接原生服務後，這裡也會成為服務狀態的單一入口

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:wifisharehub/features/shared/domain/wifi_share_payload.dart';

final activePayloadProvider =
NotifierProvider<ActivePayloadController, WifiSharePayload?>(
  ActivePayloadController.new,
);

class ActivePayloadController extends Notifier<WifiSharePayload?> {
  @override
  WifiSharePayload? build() => null;

  void set(WifiSharePayload payload) => state = payload;

  void clear() => state = null;
}