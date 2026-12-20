// lib/features/client/application/client_payload_controller.dart
//
// 保存 Client 掃描到的 payload，供 Connecting 頁（與步驟十/十一）讀取。
//
// 用 Riverpod 而非 GoRouter 的 extra，原因是：
//   - extra 在深鏈或 app 重啟時會遺失
//   - Riverpod 狀態可跨頁面、跨重建存活
//   - 與 Host 端對稱

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:wifisharehub/features/shared/domain/wifi_share_payload.dart';

final clientPayloadProvider =
NotifierProvider<ClientPayloadController, WifiSharePayload?>(
  ClientPayloadController.new,
);

class ClientPayloadController extends Notifier<WifiSharePayload?> {
  @override
  WifiSharePayload? build() => null;

  void set(WifiSharePayload payload) => state = payload;

  void clear() => state = null;
}