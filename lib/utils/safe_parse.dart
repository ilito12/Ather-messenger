/// Defensive parsing helpers.
///
/// Supabase RPCs and Edge Functions return `dynamic`, and a caught exception
/// can end up in that slot (e.g. `details` of a `FunctionException` is a
/// `String`, `Uint8List` or a `StateError`). Writing `value['error']` on such a
/// value crashes with:
///
///   NoSuchMethodError: Class 'StateError' has no instance method '[]'
///
/// Always go through [asMap] / [errorOf] instead of indexing a raw `dynamic`.
library;

/// Returns a `Map<String, dynamic>` view of [value] or `null`.
///
/// Accepts `Map`, JSON strings and lists that contain a single map.
Map<String, dynamic>? asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return null;
}

/// First element of [value] as a map (RPCs that return `setof jsonb`).
Map<String, dynamic>? firstMap(dynamic value) {
  if (value is List && value.isNotEmpty) return asMap(value.first);
  return asMap(value);
}

/// Human-readable error text from any server payload or exception.
///
/// Never throws: unknown shapes fall back to [fallback] or `value.toString()`.
String errorOf(dynamic value, {String fallback = 'Неизвестная ошибка'}) {
  final map = asMap(value);
  if (map != null) {
    for (final key in const ['error', 'message', 'detail', 'hint']) {
      final raw = map[key];
      if (raw is String && raw.trim().isNotEmpty) return raw.trim();
      if (raw != null && raw is! Map && raw is! List) {
        final text = raw.toString().trim();
        if (text.isNotEmpty) return text;
      }
    }
    return fallback;
  }

  if (value == null) return fallback;

  if (value is String) {
    final text = value.trim();
    if (text.isEmpty) return fallback;
    // Supabase returns `StateError: Bad state: ...` for internal failures.
    return text.replaceFirst(RegExp(r'^StateError:\s*'), '');
  }

  if (value is Error || value is Exception) {
    final text = value.toString().trim();
    if (text.isEmpty) return fallback;
    return text.replaceFirst(RegExp(r'^(StateError|Exception|Bad state):\s*'), '');
  }

  final text = value.toString().trim();
  return text.isEmpty ? fallback : text;
}
