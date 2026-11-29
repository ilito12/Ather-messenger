import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Скачивание файлов из чата внутрь приложения.
///
/// Файлы лежат в приватной папке документов приложения:
///   <ApplicationDocuments>/Ather/Downloads/<имя>
/// Это не требует разрешений хранилища на Android 10+ и переживает
/// перезапуск приложения. Открытие — через системный обработчик
/// (`open_filex`), поэтому APK предлагает установку, PDF — просмотрщик и т.д.
class FileDownloadService {
  FileDownloadService._();

  static final FileDownloadService instance = FileDownloadService._();

  static const String folderLabel = 'Ather/Downloads';

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(minutes: 5),
      sendTimeout: const Duration(seconds: 20),
      followRedirects: true,
      maxRedirects: 5,
    ),
  );

  final Map<String, Future<File?>> _inFlight = {};

  Future<Directory> _downloadsDirectory() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'Ather', 'Downloads'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Оставляем только безопасные символы, чтобы имя не вышло за пределы
  /// папки и не сломало файловую систему Windows/Android.
  String sanitizeFileName(String raw) {
    var name = raw.split('?').first.split('#').first;
    try {
      name = Uri.decodeComponent(name);
    } catch (_) {
      // Битая percent-кодировка — оставляем как есть.
    }
    name = p.basename(name).replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_');
    name = name.trim();
    if (name.isEmpty || name == '.' || name == '..') {
      name = 'ather_file_${DateTime.now().millisecondsSinceEpoch}';
    }
    if (name.length > 120) {
      final ext = p.extension(name);
      final base = p.basenameWithoutExtension(name);
      name = '${base.substring(0, 120 - ext.length)}$ext';
    }
    return name;
  }

  /// Уже скачанный файл (или null). Проверяем и размер, чтобы не открыть
  /// недокачанный огрызок после падения приложения.
  Future<File?> findDownloaded(String fileName) async {
    final dir = await _downloadsDirectory();
    final file = File(p.join(dir.path, sanitizeFileName(fileName)));
    if (await file.exists() && await file.length() > 0) return file;
    return null;
  }

  /// Скачивает файл. Если такой уже есть — сразу возвращает его.
  /// [onProgress] получает 0.0…1.0 (при неизвестном размере — 0.0).
  Future<File?> downloadFile(
    String url,
    String fileName, {
    void Function(double progress)? onProgress,
  }) async {
    final safeName = sanitizeFileName(fileName);
    final existing = await findDownloaded(safeName);
    if (existing != null) {
      onProgress?.call(1);
      return existing;
    }

    // Один и тот же файл не качаем дважды при быстрых тапах.
    final key = '$url|$safeName';
    final pending = _inFlight[key];
    if (pending != null) return pending;

    final future = _download(url, safeName, onProgress);
    _inFlight[key] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(key);
    }
  }

  Future<File?> _download(
    String url,
    String safeName,
    void Function(double progress)? onProgress,
  ) async {
    final dir = await _downloadsDirectory();
    final target = File(p.join(dir.path, safeName));
    final part = File('${target.path}.part');

    try {
      if (await part.exists()) {
        await part.delete();
      }

      await _dio.download(
        url,
        part.path,
        deleteOnError: true,
        onReceiveProgress: (received, total) {
          if (total > 0) {
            final value = (received / total).clamp(0.0, 1.0);
            onProgress?.call(value);
          } else {
            onProgress?.call(0);
          }
        },
      );

      if (await target.exists()) {
        await target.delete();
      }
      await part.rename(target.path);

      final size = await target.length();
      if (size == 0) {
        await target.delete();
        return null;
      }

      onProgress?.call(1);
      return target;
    } on DioException catch (e) {
      debugPrint('SYS// FILE: download error ${e.type}: ${e.message}');
      if (await part.exists()) {
        try {
          await part.delete();
        } catch (_) {}
      }
      return null;
    } catch (e) {
      debugPrint('SYS// FILE: download error: $e');
      if (await part.exists()) {
        try {
          await part.delete();
        } catch (_) {}
      }
      return null;
    }
  }

  /// Открывает файл системным приложением.
  Future<OpenResult> open(File file) => OpenFilex.open(file.path);

  /// Удаление скачанного файла (например, из «Хранилище»).
  Future<void> delete(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (e) {
      debugPrint('SYS// FILE: delete error: $e');
    }
  }
}
