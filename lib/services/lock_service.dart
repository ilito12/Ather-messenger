import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LockService {
  static const _storage = FlutterSecureStorage();
  static const _pinHashKey = 'lock_pin_hash';
  static const _enabledKey = 'lock_enabled';
  static const _biometricKey = 'lock_biometric';

  static Future<bool> isEnabled() async {
    final p = await SharedPreferences.getInstance();
    return p.getBool(_enabledKey) ?? false;
  }

  static Future<void> setEnabled(bool v) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_enabledKey, v);
  }

  static Future<bool> isBiometricEnabled() async {
    final p = await SharedPreferences.getInstance();
    return p.getBool(_biometricKey) ?? false;
  }

  static Future<void> setBiometricEnabled(bool v) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_biometricKey, v);
  }

  static Future<void> setPin(String pin) async {
    await _storage.write(key: _pinHashKey, value: _hash(pin));
  }

  static Future<bool> verifyPin(String pin) async {
    final s = await _storage.read(key: _pinHashKey);
    return s != null && s == _hash(pin);
  }

  static Future<bool> hasPin() async {
    final s = await _storage.read(key: _pinHashKey);
    return s != null && s.isNotEmpty;
  }

  static Future<void> clearPin() async {
    await _storage.delete(key: _pinHashKey);
  }

  static String _hash(String pin) {
    return sha256.convert(utf8.encode(pin + 'ather_lock_salt_v1')).toString();
  }
}