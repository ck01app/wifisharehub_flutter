// lib/core/utils/hotspot_ssid_generator.dart
//
// 產生 Host 熱點 SSID：`Wifisharehub-xxxx`
// 其中 xxxx 為 4 位小寫字母 + 數字，降低同一場所多人使用相同 SSID 的機率。
//
// 與 hotspot_password_generator 相同，提供可選的 Random 供測試注入。

import 'dart:math';

const String kSsidPrefix = 'Wifisharehub-';
const int kSsidSuffixLength = 4;
const String kSsidSuffixAlphabet = 'abcdefghijklmnopqrstuvwxyz0123456789';

/// 產生一組 `Wifisharehub-xxxx` 格式的 SSID。
///
/// [random] 僅供測試注入；預設使用 `Random()`。
String generateHotspotSsid({Random? random}) {
  final rng = random ?? Random();
  final buffer = StringBuffer(kSsidPrefix);
  for (var i = 0; i < kSsidSuffixLength; i++) {
    buffer.write(kSsidSuffixAlphabet[rng.nextInt(kSsidSuffixAlphabet.length)]);
  }
  return buffer.toString();
}