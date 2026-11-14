// test/host_identity_repository_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:wifisharehub/features/host/data/host_identity_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('HostIdentityRepository', () {
    test('creates and persists identity on first call', () async {
      SharedPreferences.setMockInitialValues({});
      final repo = HostIdentityRepository();

      final first = await repo.loadOrCreate();
      expect(first.ssid, startsWith('Wifisharehub-'));
      expect(first.password.length, 8);

      final second = await repo.loadOrCreate();
      expect(second, equals(first));
    });

    test('savePassword updates stored password only', () async {
      SharedPreferences.setMockInitialValues({});
      final repo = HostIdentityRepository();

      final initial = await repo.loadOrCreate();
      await repo.savePassword('newpassword');

      final reloaded = await repo.loadOrCreate();
      expect(reloaded.ssid, initial.ssid);
      expect(reloaded.password, 'newpassword');
    });

    test('reset clears both ssid and password', () async {
      SharedPreferences.setMockInitialValues({});
      final repo = HostIdentityRepository();

      final first = await repo.loadOrCreate();
      await repo.reset();
      final second = await repo.loadOrCreate();

      // 重新生成後應為不同值（極小機率相同，但 26^4 * 26^8 空間足夠大）。
      expect(
        second.ssid != first.ssid || second.password != first.password,
        isTrue,
      );
    });
  });
}