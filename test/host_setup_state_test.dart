// test/host_setup_state_test.dart

import 'package:flutter_test/flutter_test.dart';

import 'package:wifisharehub/features/host/domain/host_setup_state.dart';

void main() {
  group('HostSetupState validation', () {
    test('loading state suppresses errors', () {
      const state = HostSetupState();
      expect(state.isLoading, isTrue);
      expect(state.ssidError, isNull);
      expect(state.passwordError, isNull);
      expect(state.proxyPortError, isNull);
      expect(state.isValid, isFalse);
    });

    test('valid state builds payload with default proxy ip', () {
      const state = HostSetupState(
        ssid: 'Wifisharehub-ab12',
        password: 'abcdefgh',
        proxyPortInput: '8080',
        isLoading: false,
      );

      expect(state.isValid, isTrue);
      final payload = state.buildPayload();
      expect(payload, isNotNull);
      expect(payload!.ssid, 'Wifisharehub-ab12');
      expect(payload.password, 'abcdefgh');
      expect(payload.proxyIp, '192.168.49.1');
      expect(payload.proxyPort, 8080);
    });

    test('short password is invalid', () {
      const state = HostSetupState(
        ssid: 'Wifisharehub-ab12',
        password: 'abc',
        proxyPortInput: '8080',
        isLoading: false,
      );
      expect(state.passwordError, isNotNull);
      expect(state.isValid, isFalse);
      expect(state.buildPayload(), isNull);
    });

    test('non-numeric port is invalid', () {
      const state = HostSetupState(
        ssid: 'Wifisharehub-ab12',
        password: 'abcdefgh',
        proxyPortInput: 'abc',
        isLoading: false,
      );
      expect(state.proxyPortError, isNotNull);
      expect(state.isValid, isFalse);
    });

    test('out-of-range port is invalid', () {
      const state = HostSetupState(
        ssid: 'Wifisharehub-ab12',
        password: 'abcdefgh',
        proxyPortInput: '70000',
        isLoading: false,
      );
      expect(state.proxyPortError, isNotNull);
      expect(state.isValid, isFalse);
    });
  });
}