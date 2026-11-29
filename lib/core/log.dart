import 'package:flutter/foundation.dart';

class Log {
  static void d(String tag, String message) {
    if (kDebugMode) debugPrint('SYS// $tag: $message');
  }
  static void e(String tag, String message, [Object? error]) {
    if (kDebugMode) debugPrint('SYS// $tag ERROR: $message ${error ?? ''}');
  }
}