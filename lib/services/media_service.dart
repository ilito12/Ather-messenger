import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ather_messenger/constants/env.dart';
import 'package:ather_messenger/services/premium_service.dart'; // ✅ Импорт

typedef UploadProgress = void Function(int percent);

class MediaUploadResult {
  final String? publicUrl;
  final String? thumbnailUrl;
  final String? storagePath;
  final int? sizeBytes;
  final int? width;
  final int? height;
  final int? durationMs;
  final List<double>? waveform;
  final String? error;

  const MediaUploadResult({
    this.publicUrl,
    this.thumbnailUrl,
    this.storagePath,
    this.sizeBytes,
    this.width,
    this.height,
    this.durationMs,
    this.waveform,
    this.error,
  });

  bool get ok => error == null && publicUrl != null && publicUrl!.isNotEmpty;
}

class MediaService {
  static final _supabase = Supabase.instance.client;
  static const String _bucket = 'chat_media';

  Future<MediaUploadResult> uploadMedia({
    required File file,
    required String chatId,
    required String kind,
    UploadProgress? onProgress,
  }) async {
    onProgress?.call(0);

    // ✅ ПРОВЕРКА ЛИМИТОВ PREMIUM
    try {
      final fileSize = await file.length();
      final fileSizeMb = (fileSize / (1024 * 1024)).ceil();
      final limits = await PremiumService().getUserLimits();
      final maxMb = limits['max_file_mb'] ?? 20;

      if (fileSizeMb > maxMb) {
        return MediaUploadResult(
          error: 'Файл слишком большой ($fileSizeMb МБ). Ваш лимит: $maxMb МБ. Купите Premium для увеличения.',
        );
      }
    } catch (e) {
      debugPrint('SYS// MEDIA: limit check failed: $e');
    }

    try {
      switch (kind) {
        case 'image':
        case 'album_item':
          return await _uploadImage(file, chatId, onProgress);
        case 'voice':
          return await _uploadVoice(file, chatId, onProgress);
        case 'video_note':
          return await _uploadVideoNote(file, chatId, onProgress);
        case 'file':
        default:
          return await _uploadFile(file, chatId, onProgress);
      }
    } catch (e) {
      debugPrint('SYS// MEDIA: uploadMedia error: $e');
      return MediaUploadResult(error: e.toString());
    }
  }

  Future<MediaUploadResult> uploadImage({
    required File file,
    required String chatId,
    UploadProgress? onProgress,
  }) => _uploadImage(file, chatId, onProgress);

  Future<MediaUploadResult> uploadFile({
    required File file,
    required String chatId,
    String? originalName,
    UploadProgress? onProgress,
  }) => _uploadFile(file, chatId, onProgress, originalName: originalName);

  Future<MediaUploadResult> uploadVoice({
    required File file,
    required String chatId,
    required int durationMs,
    List<double>? waveform,
    UploadProgress? onProgress,
  }) => _uploadVoice(file, chatId, onProgress, durationMs: durationMs, waveform: waveform);

  Future<MediaUploadResult> _uploadImage(
      File file,
      String chatId,
      UploadProgress? onProgress,
      ) async {
    File upload = file;
    int? width;
    int? height;

    try {
      final compressed = await FlutterImageCompress.compressWithFile(
        file.absolute.path,
        minWidth: 1600,
        minHeight: 1600,
        quality: 82,
        format: CompressFormat.jpeg,
      );
      if (compressed != null && compressed.isNotEmpty) {
        final dir = await getTemporaryDirectory();
        final outPath = '${dir.path}/m_${DateTime.now().microsecondsSinceEpoch}.jpg';
        final out = File(outPath);
        await out.writeAsBytes(compressed, flush: true);
        upload = out;
      }
    } catch (e) {
      debugPrint('SYS// MEDIA: compress failed, uploading original: $e');
    }

    onProgress?.call(30);

    final name = '${DateTime.now().millisecondsSinceEpoch}_${_rand(6)}.jpg';
    final path = '$chatId/images/$name';
    final size = await upload.length();

    await _putFile(
      local: upload,
      storagePath: path,
      contentType: 'image/jpeg',
      onProgress: (p) => onProgress?.call(30 + (p * 0.7).round()),
    );

    return MediaUploadResult(
      publicUrl: _publicUrl(path),
      storagePath: path,
      sizeBytes: size,
      width: width,
      height: height,
    );
  }

  Future<MediaUploadResult> _uploadVoice(
      File file,
      String chatId,
      UploadProgress? onProgress, {
        int durationMs = 0,
        List<double>? waveform,
      }) async {
    final name = '${DateTime.now().millisecondsSinceEpoch}_${_rand(4)}.m4a';
    final path = '$chatId/voice/$name';
    final size = await file.length();

    await _putFile(
      local: file,
      storagePath: path,
      contentType: 'audio/mp4',
      onProgress: onProgress,
    );

    return MediaUploadResult(
      publicUrl: _publicUrl(path),
      storagePath: path,
      sizeBytes: size,
      durationMs: durationMs,
      waveform: waveform,
    );
  }

  Future<MediaUploadResult> uploadVideoNote({
    required File file,
    required String chatId,
    UploadProgress? onProgress,
  }) => _uploadVideoNote(file, chatId, onProgress);

  Future<MediaUploadResult> _uploadVideoNote(
    File file,
    String chatId,
    UploadProgress? onProgress,
  ) async {
    // SYS//: кружки лежат отдельно от обычных файлов.
    final name = '${DateTime.now().millisecondsSinceEpoch}_${_rand(4)}.mp4';
    final path = '$chatId/video_notes/$name';
    final size = await file.length();

    await _putFile(
      local: file,
      storagePath: path,
      contentType: 'video/mp4',
      onProgress: onProgress,
    );

    return MediaUploadResult(
      publicUrl: _publicUrl(path),
      storagePath: path,
      sizeBytes: size,
    );
  }

  Future<MediaUploadResult> _uploadFile(
      File file,
      String chatId,
      UploadProgress? onProgress, {
        String? originalName,
      }) async {
    final rawName = originalName ?? file.path.split(RegExp(r'[/\\]')).last;
    final safe = rawName.replaceAll(RegExp(r'[^\w\.\-]'), '_');
    final name = '${DateTime.now().millisecondsSinceEpoch}_${_rand(4)}_$safe';
    final path = '$chatId/files/$name';
    final size = await file.length();

    await _putFile(
      local: file,
      storagePath: path,
      contentType: _contentTypeFor(safe),
      onProgress: onProgress,
    );

    return MediaUploadResult(
      publicUrl: _publicUrl(path),
      storagePath: path,
      sizeBytes: size,
    );
  }

  Future<void> _putFile({
    required File local,
    required String storagePath,
    required String contentType,
    UploadProgress? onProgress,
  }) async {
    final session = _supabase.auth.currentSession;
    final token = session?.accessToken;
    if (token == null) throw StateError('Нет активной сессии — требуется вход');

    final base = Env.supabaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/storage/v1/object/$_bucket/$storagePath');

    final total = await local.length();
    if (total <= 0) throw StateError('Пустой файл');

    final request = http.StreamedRequest('POST', uri);
    request.headers.addAll({
      'Authorization': 'Bearer $token',
      'Content-Type': contentType,
      'Cache-Control': 'max-age=31536000',
      'x-upsert': 'true',
    });

    int uploaded = 0;
    final done = Completer<void>();

    local.openRead().listen(
          (chunk) {
        uploaded += chunk.length;
        if (onProgress != null) {
          final p = ((uploaded / total) * 100).clamp(0, 100).round();
          onProgress(p);
        }
        request.sink.add(chunk);
      },
      onDone: () async {
        await request.sink.close();
        if (!done.isCompleted) done.complete();
      },
      onError: (e) {
        if (!done.isCompleted) done.completeError(e);
      },
      cancelOnError: true,
    );

    final streamed = await request.send();
    final resp = await http.Response.fromStream(streamed);

    if (!done.isCompleted) done.complete();

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Storage upload failed [${resp.statusCode}]: ${resp.body}');
    }

    onProgress?.call(100);
  }

  static String _publicUrl(String storagePath) {
    final base = Env.supabaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    return '$base/storage/v1/object/public/$_bucket/$storagePath';
  }

  static String _contentTypeFor(String filename) {
    final ext = filename.split('.').last.toLowerCase();
    switch (ext) {
      case 'jpg': case 'jpeg': return 'image/jpeg';
      case 'png': return 'image/png';
      case 'gif': return 'image/gif';
      case 'webp': return 'image/webp';
      case 'pdf': return 'application/pdf';
      case 'mp4': return 'video/mp4';
      case 'mov': return 'video/quicktime';
      case 'm4a': return 'audio/mp4';
      case 'mp3': return 'audio/mpeg';
      case 'wav': return 'audio/wav';
      case 'zip': return 'application/zip';
      default: return 'application/octet-stream';
    }
  }

  static String _rand(int len) {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final rnd = DateTime.now().microsecondsSinceEpoch;
    final buf = StringBuffer();
    for (int i = 0; i < len; i++) {
      buf.write(chars[(rnd >> (i * 3)) % chars.length]);
    }
    return buf.toString();
  }
}