// test/wifi_share_payload_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:wifisharehub/features/shared/domain/wifi_share_payload.dart';

void main() {
  group('WifiSharePayload', () {
    const validSsid = 'MyHotspot';
    const validPassword = 'secret123';
    const validIp = '192.168.43.1';
    const validPort = 8080;

    WifiSharePayload validPayload() => WifiSharePayload(
      ssid: validSsid,
      password: validPassword,
      proxyIp: validIp,
      proxyPort: validPort,
    );

    test('round-trip serialization preserves all fields', () {
      final payload = validPayload();
      final decoded = WifiSharePayload.fromJsonString(payload.toJsonString());

      expect(decoded, equals(payload));
      expect(decoded.ssid, validSsid);
      expect(decoded.password, validPassword);
      expect(decoded.proxyIp, validIp);
      expect(decoded.proxyPort, validPort);
    });

    test('toJsonString uses the short keys sP / pW / ip / port', () {
      final json = validPayload().toJsonString();
      expect(json, contains('"sP"'));
      expect(json, contains('"pW"'));
      expect(json, contains('"ip"'));
      expect(json, contains('"port"'));
    });

    test('rejects empty SSID', () {
      expect(
            () => WifiSharePayload(
          ssid: '',
          password: validPassword,
          proxyIp: validIp,
          proxyPort: validPort,
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects empty password', () {
      expect(
            () => WifiSharePayload(
          ssid: validSsid,
          password: '',
          proxyIp: validIp,
          proxyPort: validPort,
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects empty proxy IP', () {
      expect(
            () => WifiSharePayload(
          ssid: validSsid,
          password: validPassword,
          proxyIp: '',
          proxyPort: validPort,
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects port below 1', () {
      expect(
            () => WifiSharePayload(
          ssid: validSsid,
          password: validPassword,
          proxyIp: validIp,
          proxyPort: 0,
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects port above 65535', () {
      expect(
            () => WifiSharePayload(
          ssid: validSsid,
          password: validPassword,
          proxyIp: validIp,
          proxyPort: 65536,
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('fromJsonString rejects invalid JSON', () {
      expect(
            () => WifiSharePayload.fromJsonString('not-json'),
        throwsA(isA<FormatException>()),
      );
    });

    test('fromJsonString rejects non-object root', () {
      expect(
            () => WifiSharePayload.fromJsonString('[]'),
        throwsA(isA<FormatException>()),
      );
    });

    test('fromJsonString rejects missing field', () {
      expect(
            () => WifiSharePayload.fromJsonString(
          '{"sP":"x","pW":"y","ip":"z"}',
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('fromJsonString rejects wrong type for port', () {
      expect(
            () => WifiSharePayload.fromJsonString(
          '{"sP":"x","pW":"y","ip":"z","port":"8080"}',
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('fromJsonString rejects empty password', () {
      expect(
            () => WifiSharePayload.fromJsonString(
          '{"sP":"x","pW":"","ip":"z","port":8080}',
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });
}