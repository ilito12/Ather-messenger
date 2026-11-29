import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Состояние основного бэкенда.
enum BackendMode {
  /// Основной Supabase отвечает.
  primary,

  /// 3 проверки подряд не прошли — работаем из локальной очереди.
  degraded,
}

/// Монитор доступности основного Supabase.
///
/// ВАЖНО: он НЕ подменяет `baseUrl` у Supabase — это технически невозможно
/// после `Supabase.initialize` (синглтон) и сломало бы авторизацию, потому что
/// у домашнего сервера другой JWT-секрет и другая таблица `auth.users`.
///
/// Монитор переводит приложение в режим «очередь» и обратно, а также даёт
/// сигнал на синхронизацию Outbox, когда облако ожило.
class BackendHealth {
  BackendHealth._();

  static final BackendHealth instance = BackendHealth._();

  static const Duration defaultInterval = Duration(seconds: 5);
  static const Duration defaultTimeout = Duration(seconds: 4);
  static const int failuresBeforeDegraded = 3;

  final ValueNotifier<BackendMode> mode =
      ValueNotifier<BackendMode>(BackendMode.primary);

  final StreamController<BackendMode> _changes =
      StreamController<BackendMode>.broadcast();

  http.Client? _client;
  Timer? _timer;
  String _healthUrl = '';
  String _apiKey = '';
  Duration _timeout = defaultTimeout;
  int _failures = 0;
  bool _inFlight = false;

  /// Вызывается один раз при переходе degraded -> primary.
  VoidCallback? onRecovered;

  Stream<BackendMode> get changes => _changes.stream;

  bool get isPrimaryAvailable => mode.value == BackendMode.primary;

  /// [supabaseUrl] — например `https://xxx.supabase.co`.
  /// [apiKey] — publishable/anon key (без него /auth/v1/health отдаёт 401).
  void start({
    required String supabaseUrl,
    required String apiKey,
    Duration interval = defaultInterval,
    Duration timeout = defaultTimeout,
    VoidCallback? onRecovered,
  }) {
    if (supabaseUrl.isEmpty || apiKey.isEmpty) {
      debugPrint('SYS// HEALTH: не задан URL или ключ — монитор не запущен');
      return;
    }

    stop();

    final base = supabaseUrl.replaceFirst(RegExp(r'/+$'), '');
    _healthUrl = '$base/auth/v1/health';
    _apiKey = apiKey;
    _timeout = timeout;
    this.onRecovered = onRecovered;
    _failures = 0;

    _client = http.Client();
    _timer = Timer.periodic(interval, (_) => _check());
    _check();

    debugPrint('SYS// HEALTH: монитор запущен ($_healthUrl, ${interval.inSeconds}s)');
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _client?.close();
    _client = null;
    _inFlight = false;
  }

  Future<void> _check() async {
    if (_inFlight) return;
    _inFlight = true;

    try {
      final res = await _client!
          .get(
            Uri.parse(_healthUrl),
            headers: {'apikey': _apiKey},
          )
          .timeout(_timeout);

      if (res.statusCode == 200) {
        _markHealthy();
      } else {
        _markFailed('HTTP ${res.statusCode}');
      }
    } catch (e) {
      _markFailed('$e');
    } finally {
      _inFlight = false;
    }
  }

  void _markHealthy() {
    _failures = 0;
    if (mode.value == BackendMode.primary) return;

    mode.value = BackendMode.primary;
    _changes.add(BackendMode.primary);
    debugPrint('SYS// HEALTH: облако снова доступно → primary');

    final cb = onRecovered;
    if (cb != null) {
      try {
        cb();
      } catch (e) {
        debugPrint('SYS// HEALTH: onRecovered error: $e');
      }
    }
  }

  void _markFailed(String reason) {
    _failures++;
    debugPrint('SYS// HEALTH: fail $_failures/$failuresBeforeDegraded ($reason)');

    if (_failures >= failuresBeforeDegraded &&
        mode.value != BackendMode.degraded) {
      mode.value = BackendMode.degraded;
      _changes.add(BackendMode.degraded);
      debugPrint('SYS// HEALTH: облако недоступно → degraded (outbox)');
    }
  }
}
