// test/wifi_join_controller_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:wifisharehub/core/wifi/wifi_join_service.dart';

void main() {
  group('wifiJoinResultFromCode', () {
    test('maps known codes', () {
      expect(wifiJoinResultFromCode('success'), WifiJoinResult.success);
      expect(wifiJoinResultFromCode('alreadyConnected'),
          WifiJoinResult.alreadyConnected);
      expect(wifiJoinResultFromCode('userDenied'), WifiJoinResult.userDenied);
      expect(wifiJoinResultFromCode('invalidCredentials'),
          WifiJoinResult.invalidCredentials);
      expect(wifiJoinResultFromCode('hostNotFound'),
          WifiJoinResult.hostNotFound);
      expect(wifiJoinResultFromCode('timeout'), WifiJoinResult.timeout);
      expect(wifiJoinResultFromCode('forgetFailed'),
          WifiJoinResult.forgetFailed);
    });

    test('unknown code falls back to unknown', () {
      expect(wifiJoinResultFromCode('nope'), WifiJoinResult.unknown);
      expect(wifiJoinResultFromCode(null), WifiJoinResult.unknown);
    });
  });
}