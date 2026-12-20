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
      expect(decoded.hostVpnActive, isFalse);
    });

    test('toJsonString uses the short keys sP / pW / ip / port / hV', () {
      final json = validPayload().toJsonString();
      expect(json, contains('"sP"'));
      expect(json, contains('"pW"'));
      expect(json, contains('"ip"'));
      expect(json, contains('"port"'));
      expect(json, contains('"hV"'));
    });

    test('rejects empty SSID', () {
      expect(
            () => WifiSharePayload(
          ssid: '',
          password: validPassword,
          proxyIp: validIp,
          proxyPort: validPort,
        ),
        throwsA(isA()),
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
        throwsA(isA()),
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
        throwsA(isA()),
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
        throwsA(isA()),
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
        throwsA(isA()),
      );
    });

    test('fromJsonString rejects invalid JSON', () {
      expect(
            () => WifiSharePayload.fromJsonString('not-json'),
        throwsA(isA()),
      );
    });

    test('fromJsonString rejects non-object root', () {
      expect(
            () => WifiSharePayload.fromJsonString('[]'),
        throwsA(isA()),
      );
    });

    test('fromJsonString rejects missing field', () {
      expect(
            () => WifiSharePayload.fromJsonString(
          '{"sP":"x","pW":"y","ip":"z"}',
        ),
        throwsA(isA()),
      );
    });

    test('fromJsonString rejects wrong type for port', () {
      expect(
            () => WifiSharePayload.fromJsonString(
          '{"sP":"x","pW":"y","ip":"z","port":"8080"}',
        ),
        throwsA(isA()),
      );
    });

    test('fromJsonString rejects empty password', () {
      expect(
            () => WifiSharePayload.fromJsonString(
          '{"sP":"x","pW":"","ip":"z","port":8080}',
        ),
        throwsA(isA()),
      );
    });

    // ---- New tests for hV (Sub-step 3) ----

    test('hostVpnActive defaults to false when hV is missing', () {
      final decoded = WifiSharePayload.fromJsonString(
        '{"sP":"x","pW":"y","ip":"z","port":8080}',
      );
      expect(decoded.hostVpnActive, isFalse);
    });

    test('hV: true parses to hostVpnActive == true', () {
      final decoded = WifiSharePayload.fromJsonString(
        '{"sP":"x","pW":"y","ip":"z","port":8080,"hV":true}',
      );
      expect(decoded.hostVpnActive, isTrue);
    });

    test('hV: false parses to hostVpnActive == false', () {
      final decoded = WifiSharePayload.fromJsonString(
        '{"sP":"x","pW":"y","ip":"z","port":8080,"hV":false}',
      );
      expect(decoded.hostVpnActive, isFalse);
    });

    test('hV: "true" (string) is rejected', () {
      expect(
            () => WifiSharePayload.fromJsonString(
          '{"sP":"x","pW":"y","ip":"z","port":8080,"hV":"true"}',
        ),
        throwsA(isA()),
      );
    });

    test('hV: 1 (number) is rejected', () {
      expect(
            () => WifiSharePayload.fromJsonString(
          '{"sP":"x","pW":"y","ip":"z","port":8080,"hV":1}',
        ),
        throwsA(isA()),
      );
    });

    test('toJsonString emits hV true when hostVpnActive is true', () {
      final payload = WifiSharePayload(
        ssid: validSsid,
        password: validPassword,
        proxyIp: validIp,
        proxyPort: validPort,
        hostVpnActive: true,
      );
      final json = payload.toJsonString();
      expect(json, contains('"hV":true'));
    });

    test('round-trip preserves hostVpnActive true', () {
      final payload = WifiSharePayload(
        ssid: validSsid,
        password: validPassword,
        proxyIp: validIp,
        proxyPort: validPort,
        hostVpnActive: true,
      );
      final decoded = WifiSharePayload.fromJsonString(payload.toJsonString());
      expect(decoded.hostVpnActive, isTrue);
      expect(decoded, equals(payload));
    });
  });
}