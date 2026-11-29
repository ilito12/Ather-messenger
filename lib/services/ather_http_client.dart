import 'dart:async';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';

class AtherHttpClient extends http.BaseClient {
  final http.Client _inner = http.Client();
  static const int _maxRetries = 3;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    int attempt = 0;

    while (true) {
      try {
        // Таймаут на случай, если сеть вообще висит
        return await _inner.send(request).timeout(const Duration(seconds: 25));
      } catch (e) {
        attempt++;

        if (attempt >= _maxRetries) {
          debugPrint('SYS// HTTP: Request failed after $attempt attempts: $e');
          rethrow;
        }

        debugPrint('SYS// HTTP: Attempt $attempt failed. Retrying in ${attempt * 2}s... ($e)');
        await Future.delayed(Duration(seconds: attempt * 2));

        // Если это загрузка файла, мы не можем перечитать стрим.
        // В таком случае просто выбрасываем ошибку, чтобы OfflineQueueService обработал её.
        if (request is http.MultipartRequest || request is http.StreamedRequest) {
          debugPrint('SYS// HTTP: Multipart/Streamed request failed, cannot retry safely.');
          rethrow;
        }
      }
    }
  }

  @override
  void close() {
    _inner.close();
    super.close();
  }
}