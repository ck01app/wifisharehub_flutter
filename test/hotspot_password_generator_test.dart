// test/hotspot_password_generator_test.dart

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:wifisharehub/core/utils/hotspot_password_generator.dart';

void main() {
  group('generateHotspotPassword', () {
    test('defaults to length 8', () {
      final password = generateHotspotPassword();
      expect(password.length, 8);
    });

    test('only contains lowercase a-z characters', () {
      final password = generateHotspotPassword(length: 64);
      expect(RegExp(r'^[a-z]+$').hasMatch(password), isTrue);
    });

    test('respects custom length', () {
      expect(generateHotspotPassword(length: 12).length, 12);
      expect(generateHotspotPassword(length: 1).length, 1);
    });

    test('throws ArgumentError when length < 1', () {
      expect(
            () => generateHotspotPassword(length: 0),
        throwsA(isA<ArgumentError>()),
      );
      expect(
            () => generateHotspotPassword(length: -3),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('is deterministic when a seeded Random is injected', () {
      final a = generateHotspotPassword(random: Random(42));
      final b = generateHotspotPassword(random: Random(42));
      expect(a, b);
    });

    test('produces different results across calls with default Random', () {
      // 8 位小寫字母空間為 26^8 ≈ 2e11，兩次相同機率可忽略。
      final results = <String>{
        for (var i = 0; i < 5; i++) generateHotspotPassword(),
      };
      expect(results.length, greaterThan(1));
    });
  });
}