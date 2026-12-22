import 'dart:async';

import 'package:flutter/services.dart';

/// 原生 Wi-Fi 事件流（步驟十一 Sub-step 7）。
///
/// 目前只有一種事件：已加入的 Host 熱點在連線期間中斷（`lost`）。
/// 對應原生 `WifiJoinManager.onWifiLost` → MainActivity 的
/// `com.ck01app.wifisharehub/wifi_events` EventChannel。
class WifiEventMonitor {
  const WifiEventMonitor();

  static const EventChannel _channel =
  EventChannel('com.ck01app.wifisharehub/wifi_events');

  /// 已加入的 Wi-Fi 遺失時發出事件。
  Stream<void> get lost => _channel
      .receiveBroadcastStream()
      .where((event) => event == 'lost')
      .map<void>((_) {});
}