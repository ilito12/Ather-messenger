import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Лёгкая аналитика: события копятся локально, раз в 30 сек
/// или при 20 событиях — пакетом уходят в Supabase RPC.
class AnalyticsService {
  static final _supabase = Supabase.instance.client;
  static const _prefsKey = 'analytics_queue_v1';
  static const _maxBatch = 20;
  static const _flushInterval = Duration(seconds: 30);

  static final List<Map<String, dynamic>> _queue = [];
  static Timer? _timer;
  static bool _flushing = false;

  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw);
        if (list is List) {
          for (final e in list) {
            if (e is Map) _queue.add(Map<String, dynamic>.from(e));
          }
        }
      } catch (_) {}
    }
    _timer?.cancel();
    _timer = Timer.periodic(_flushInterval, (_) => flush());
  }

  static void event(
      String name, {
        Map<String, dynamic>? props,
      }) {
    try {
      _queue.add({
        'event': name,
        'props': props ?? {},
        'platform': _platformName(),
        'app_ver': '3.0.0',
      });
      if (_queue.length >= _maxBatch) {
        unawaited(flush());
      }
    } catch (e) {
      debugPrint('SYS// AN: event error: $e');
    }
  }

  static Future<void> flush() async {
    if (_flushing || _queue.isEmpty) return;
    _flushing = true;
    try {
      final batch = List<Map<String, dynamic>>.from(_queue);
      final ok = await _sendBatch(batch);
      if (ok) {
        _queue.removeRange(0, batch.length);
        await _persist();
      }
    } catch (e) {
      debugPrint('SYS// AN: flush error: $e');
    } finally {
      _flushing = false;
    }
  }

  static Future<bool> _sendBatch(List<Map<String, dynamic>> batch) async {
    if (_supabase.auth.currentUser == null) return false;
    try {
      await _supabase.rpc('log_analytics_batch', params: {
        'p_events': batch,
      }).timeout(const Duration(seconds: 8));
      return true;
    } catch (e) {
      debugPrint('SYS// AN: send error: $e');
      return false;
    }
  }

  static Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(_queue));
    } catch (_) {}
  }

  static String _platformName() {
    if (kIsWeb) return 'web';
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    if (Platform.isWindows) return 'windows';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isLinux) return 'linux';
    return 'unknown';
  }
}