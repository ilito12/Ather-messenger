import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Отправка жалоб на сообщения через RPC `submit_report`.
class ReportService {
  static final SupabaseClient _supabase = Supabase.instance.client;

  static const List<String> reasons = [
    'Спам',
    'Оскорбление',
    'Мошенничество',
    '18+',
    'Другое',
  ];

  /// Возвращает `null` при успехе или текст ошибки для показа пользователю.
  static Future<String?> submitMessageReport({
    required String messageId,
    required String reason,
    String? comment,
  }) async {
    try {
      // Просроченный JWT — самая частая причина 401 на первом запросе.
      final session = _supabase.auth.currentSession;
      if (session != null && session.isExpired) {
        try {
          await _supabase.auth.refreshSession();
        } catch (e) {
          debugPrint('SYS// REPORT: refresh failed: $e');
        }
      }

      final res = await _supabase.rpc(
        'submit_report',
        params: {
          'p_message_id': messageId,
          'p_reason': reason,
          'p_comment': comment?.trim().isEmpty == true ? null : comment?.trim(),
        },
      ).timeout(const Duration(seconds: 12));

      if (res is Map && res['ok'] == false) {
        return _message(res['error']?.toString());
      }
      return null;
    } on PostgrestException catch (e) {
      debugPrint('SYS// REPORT: ${e.code} ${e.message}');
      return _message(e.message);
    } catch (e) {
      debugPrint('SYS// REPORT: error: $e');
      return 'Не удалось отправить жалобу. Проверьте соединение.';
    }
  }

  static String _message(String? code) {
    switch (code) {
      case 'already_reported':
        return 'Вы уже жаловались на это сообщение.';
      case 'message_not_found':
        return 'Сообщение не найдено — возможно, оно удалено.';
      case 'cannot_report_self':
        return 'Нельзя жаловаться на своё сообщение.';
      case 'reason_too_short':
        return 'Опишите причину подробнее.';
      case 'forbidden':
        return 'Нет доступа к этому чату.';
      case 'not_authenticated':
        return 'Сессия истекла. Войдите заново.';
      default:
        return code == null || code.isEmpty ? 'Не удалось отправить жалобу.' : code;
    }
  }
}
