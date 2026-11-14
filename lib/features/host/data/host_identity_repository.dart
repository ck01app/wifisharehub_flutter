// lib/features/host/data/host_identity_repository.dart
//
// 封裝 Host 身分（SSID / 密碼）的持久化。
//
// 首次使用時若不存在，自動生成並保存；之後每次載入都回傳相同值，
// 確保同一裝置的 SSID 穩定，Client 不需每次重新配對。

import 'package:shared_preferences/shared_preferences.dart';

import 'package:wifisharehub/core/utils/hotspot_password_generator.dart';
import 'package:wifisharehub/core/utils/hotspot_ssid_generator.dart';

class HostIdentity {
  const HostIdentity({required this.ssid, required this.password});

  final String ssid;
  final String password;

  @override
  bool operator ==(Object other) =>
      other is HostIdentity && other.ssid == ssid && other.password == password;

  @override
  int get hashCode => Object.hash(ssid, password);

  @override
  String toString() => 'HostIdentity(ssid: $ssid)';
}

class HostIdentityRepository {
  static const _ssidKey = 'host_identity_ssid';
  static const _passwordKey = 'host_identity_password';

  /// 讀取已保存的 Host 身分；若不存在則生成、保存並回傳。
  Future<HostIdentity> loadOrCreate() async {
    final prefs = await SharedPreferences.getInstance();

    var ssid = prefs.getString(_ssidKey);
    if (ssid == null || ssid.isEmpty) {
      ssid = generateHotspotSsid();
      await prefs.setString(_ssidKey, ssid);
    }

    var password = prefs.getString(_passwordKey);
    if (password == null || password.isEmpty) {
      password = generateHotspotPassword();
      await prefs.setString(_passwordKey, password);
    }

    return HostIdentity(ssid: ssid, password: password);
  }

  /// 更新並保存密碼。SSID 不可修改，故不提供 setter。
  Future<void> savePassword(String password) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_passwordKey, password);
  }

  /// 清除 Host 身分（未來「重置 Host」功能會用到）。
  Future<void> reset() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_ssidKey);
    await prefs.remove(_passwordKey);
  }
}