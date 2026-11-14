// lib/core/utils/hotspot_password_generator.dart
//
// 產生 Host 熱點密碼。
//
// 設計取捨：
//   - 使用非安全 Random：熱點生命週期短，且密碼只保護臨時區域網路，
//     不需密碼學等級的亂數。
//   - 只使用小寫字母 a-z：方便在手機上手動輸入（Windows 客戶端可能需要）。
//   - 預設長度 8：符合 WPA2 最短密碼長度。
//
// 函式提供可選的 [random] 參數，僅供測試注入固定 seed 以驗證可重現性；
// 正式呼叫端不需要傳入。

import 'dart:math';

const String _lowercaseAlphabet = 'abcdefghijklmnopqrstuvwxyz';

/// 產生一組長度為 [length] 的小寫字母密碼。
///
/// - [length] 必須 >= 1，否則丟出 [ArgumentError]。
/// - 回傳字串的每個字元都落在 `a-z` 範圍內。
/// - [random] 僅供測試注入；預設使用 `Random()`。
String generateHotspotPassword({int length = 8, Random? random}) {
  if (length < 1) {
    throw ArgumentError.value(length, 'length', 'Must be at least 1');
  }

  final rng = random ?? Random();
  final buffer = StringBuffer();

  for (var i = 0; i < length; i++) {
    final index = rng.nextInt(_lowercaseAlphabet.length);
    buffer.write(_lowercaseAlphabet[index]);
  }

  return buffer.toString();
}