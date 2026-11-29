import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Сервис для безопасного хранения токенов и приватных ключей шифрования
/// с использованием Android Keystore и iOS Keychain.
class SecureStorageService {
  static final SecureStorageService _instance = SecureStorageService._internal();
  factory SecureStorageService() => _instance;
  SecureStorageService._internal();

  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  static const String _keyAuthToken = 'auth_token';
  static const String _keyPrivateKey = 'private_key';
  static const String _keyPublicKey = 'public_key';

  Future<void> write(String key, String value) async {
    await _storage.write(key: key, value: value);
  }

  Future<String?> read(String key) async {
    return await _storage.read(key: key);
  }

  Future<void> delete(String key) async {
    await _storage.delete(key: key);
  }

  Future<void> clearAll() async {
    await _storage.deleteAll();
  }

  Future<void> saveAuthToken(String token) async {
    await write(_keyAuthToken, token);
  }

  Future<String?> getAuthToken() async {
    return await read(_keyAuthToken);
  }

  Future<void> saveKeyPair({required String privateKey, required String publicKey}) async {
    await write(_keyPrivateKey, privateKey);
    await write(_keyPublicKey, publicKey);
  }

  Future<Map<String, String?>> getKeyPair() async {
    final priv = await read(_keyPrivateKey);
    final pub = await read(_keyPublicKey);
    return {'privateKey': priv, 'publicKey': pub};
  }
}