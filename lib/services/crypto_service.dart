// lib/services/crypto_service.dart
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as encrypt;

/// Сервис сквозного шифрования (E2EE) и хэширования данных
class CryptoService {
  static final CryptoService _instance = CryptoService._internal();
  factory CryptoService() => _instance;
  CryptoService._internal();

  /// Генерация случайного AES-ключа (256 бит / 32 байта)
  String generateRandomKey() {
    final random = Random.secure();
    final values = List<int>.generate(32, (i) => random.nextInt(256));
    return base64Url.encode(values);
  }

  /// Шифрование текста сообщения по алгоритму AES-256-CBC
  String encryptText(String plainText, String base64Key) {
    if (plainText.isEmpty) return plainText;
    try {
      final keyBytes = base64Url.decode(base64Key);
      final key = encrypt.Key(Uint8List.fromList(keyBytes));
      final iv = encrypt.IV.fromSecureRandom(16);

      final encrypter = encrypt.Encrypter(encrypt.AES(key, mode: encrypt.AESMode.cbc));
      final encrypted = encrypter.encrypt(plainText, iv: iv);

      // Объединяем IV и зашифрованный контент в единую Base64 строку
      final combined = iv.bytes + encrypted.bytes;
      return base64.encode(combined);
    } catch (e) {
      return plainText;
    }
  }

  /// Расшифровка текста сообщения по алгоритму AES-256-CBC
  String decryptText(String encryptedText, String base64Key) {
    if (encryptedText.isEmpty) return encryptedText;
    try {
      final combined = base64.decode(encryptedText);
      if (combined.length <= 16) return encryptedText;

      final ivBytes = combined.sublist(0, 16);
      final cipherBytes = combined.sublist(16);

      final keyBytes = base64Url.decode(base64Key);
      final key = encrypt.Key(Uint8List.fromList(keyBytes));
      final iv = encrypt.IV(Uint8List.fromList(ivBytes));

      final encrypter = encrypt.Encrypter(encrypt.AES(key, mode: encrypt.AESMode.cbc));
      return encrypter.decrypt(encrypt.Encrypted(Uint8List.fromList(cipherBytes)), iv: iv);
    } catch (e) {
      return encryptedText;
    }
  }

  /// Получение SHA-256 хэша строки
  String hashSHA256(String input) {
    final bytes = utf8.encode(input);
    final digest = sha256.convert(bytes);
    return digest.toString();
  }
}