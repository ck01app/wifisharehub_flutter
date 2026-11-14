// test/hotspot_ssid_generator_test.dart

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:wifisharehub/core/utils/hotspot_ssid_generator.dart';

void main() {
  group('generateHotspotSsid', () {
    test('matches Wifisharehub-xxxx pattern', () {
      final ssid = generateHotspotSsid();
      expect(RegExp(r'^Wifisharehub-[a-z0-9]{4}$').hasMatch(ssid), isTrue);
      expect(ssid.length, kSsidPrefix.length + kSsidSuffixLength);
    });

    test('uses only allowed suffix characters', () {
      for (var i = 0; i < 20; i++) {
        final ssid = generateHotspotSsid();
        final suffix = ssid.substring(kSsidPrefix.length);
        for (final c in suffix.split('')) {
          expect(kSsidSuffixAlphabet.contains(c), isTrue);
        }
      }
    });

    test('is deterministic with seeded Random', () {
      expect(
        generateHotspotSsid(random: Random(7)),
        generateHotspotSsid(random: Random(7)),
      );
    });

    test('produces different results across calls', () {
      final results = {
        for (var i = 0; i < 10; i++) generateHotspotSsid(),
      };
      expect(results.length, greaterThan(1));
    });
  });
}