// lib/features/host/application/host_setup_controller.dart
//
// Host Setup 頁面的狀態控制器。
//
// 生命週期：
//   build() 觸發非同步 _initialize()，從 HostIdentityRepository 載入
//   （或首次生成）SSID 與密碼，載入完成前 isLoading == true。
//
// 使用者可修改密碼（savePassword 會寫回 repository）；
// SSID 不可修改，因此不提供 setter。

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:wifisharehub/core/utils/hotspot_password_generator.dart';
import 'package:wifisharehub/features/host/data/host_identity_repository.dart';
import 'package:wifisharehub/features/host/domain/host_setup_state.dart';

final hostIdentityRepositoryProvider = Provider<HostIdentityRepository>(
      (_) => HostIdentityRepository(),
);

final hostSetupControllerProvider =
NotifierProvider<HostSetupController, HostSetupState>(
  HostSetupController.new,
);

class HostSetupController extends Notifier<HostSetupState> {
  HostIdentityRepository get _repo => ref.read(hostIdentityRepositoryProvider);

  @override
  HostSetupState build() {
    _initialize();
    return const HostSetupState();
  }

  Future<void> _initialize() async {
    try {
      final identity = await _repo.loadOrCreate();
      state = state.copyWith(
        ssid: identity.ssid,
        password: identity.password,
        isLoading: false,
      );
    } catch (_) {
      // 若讀取失敗，至少脫離 loading 狀態，UI 會因 ssidError 顯示提示。
      state = state.copyWith(isLoading: false);
    }
  }

  void setPassword(String password) {
    state = state.copyWith(password: password);
    _repo.savePassword(password);
  }

  Future<void> regeneratePassword() async {
    final pwd = generateHotspotPassword();
    state = state.copyWith(password: pwd);
    await _repo.savePassword(pwd);
  }

  void setProxyPortInput(String input) {
    state = state.copyWith(proxyPortInput: input);
  }
}