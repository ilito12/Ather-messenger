import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

/// Billing client for Ather Premium.
///
/// The database is the source of truth:
///   * premium_plans       — prices / durations / features
///   * user_roles          — current premium_until
///   * user_subscriptions  — interval ledger
///   * payments            — DonateX invoices and statuses
///
/// This service never writes directly to billing tables. All mutations go
/// through Edge Functions or SECURITY DEFINER RPCs.
class PremiumService {
  final SupabaseClient _supabase = Supabase.instance.client;

  Future<List<Map<String, dynamic>>> loadPlans() async {
    final res = await _supabase
        .from('premium_plans')
        .select()
        .eq('is_active', true)
        .order('sort_order', ascending: true);

    return List<Map<String, dynamic>>.from(res as List);
  }

  /// Returns the effective premium state for the current user.
  ///
  /// `is_premium` is recomputed from `premium_until` so an expired row can
  /// never keep a stale Premium badge in the UI.
  Future<Map<String, dynamic>?> loadMyStatus() async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return null;

    final role = await _supabase
        .from('user_roles')
        .select('is_premium, premium_until')
        .eq('user_id', uid)
        .maybeSingle();

    final untilRaw = role?['premium_until']?.toString();
    final until =
        untilRaw == null ? null : DateTime.tryParse(untilRaw)?.toUtc();
    final now = DateTime.now().toUtc();

    final active = (until != null && until.isAfter(now)) ||
        (until == null && role?['is_premium'] == true);

    Map<String, dynamic>? subscription;
    if (active) {
      try {
        final sub = await _supabase
            .from('user_subscriptions')
            .select('plan_id, starts_at, ends_at, source')
            .eq('user_id', uid)
            .gt('ends_at', now.toIso8601String())
            .order('ends_at', ascending: false)
            .limit(1)
            .maybeSingle();
        if (sub != null) subscription = Map<String, dynamic>.from(sub);
      } catch (_) {
        // The ledger is optional for the UI. Access failure must not hide
        // an already active subscription.
      }
    }

    return <String, dynamic>{
      'is_premium': active,
      'premium_until': untilRaw,
      'plan_id': subscription?['plan_id'],
      'source': subscription?['source'],
    };
  }

  /// Effective feature limits for the JWT owner. The RPC intentionally
  /// ignores a foreign p_user_id (IDOR protection).
  Future<Map<String, dynamic>> getUserLimits() async {
    try {
      final uid = _supabase.auth.currentUser?.id;
      if (uid == null) return _freeLimits;

      final res = await _supabase.rpc(
        'get_user_limits',
        params: {'p_user_id': uid},
      );

      if (res is Map) return Map<String, dynamic>.from(res);
      return _freeLimits;
    } catch (_) {
      return _freeLimits;
    }
  }

  Future<Map<String, dynamic>> validatePromo(
    String code,
    String planId,
  ) async {
    final clean = code.trim().toUpperCase();
    if (clean.isEmpty) {
      return {'valid': false, 'error': 'Введите промокод'};
    }

    try {
      final res = await _supabase.rpc(
        'validate_promocode',
        params: {'p_code': clean, 'p_plan_id': planId},
      );

      if (res is Map) return Map<String, dynamic>.from(res);
      return {'valid': false, 'error': 'Некорректный ответ сервера'};
    } on PostgrestException catch (e) {
      return {'valid': false, 'error': e.message};
    } catch (_) {
      return {'valid': false, 'error': 'Не удалось проверить промокод'};
    }
  }

  /// Creates a pending DonateX invoice.
  ///
  /// A 0 ₽ result means the promo must be redeemed through
  /// [redeemFreePromo] instead of a payment link.
  Future<Map<String, dynamic>> createPayment(
    String planId,
    String? promoCode,
  ) async {
    try {
      // Keep the access token fresh before crossing the function boundary.
      try {
        await _supabase.auth.refreshSession();
      } catch (_) {
        // Offline / expired refresh — the function will return a clear 401.
      }

      final res = await _supabase.functions.invoke(
        'create-payment',
        body: {
          'plan_id': planId,
          if (promoCode != null && promoCode.trim().isNotEmpty)
            'promo_code': promoCode.trim().toUpperCase(),
        },
      );

      final data = _asMap(res.data);

      if (res.status >= 200 && res.status < 300) {
        if (data != null) return data;
        return {'error': 'Пустой ответ сервера оплаты'};
      }

      if (res.status == 401) {
        return {'error': 'Сессия истекла. Войдите заново.', 'status': 401};
      }

      if (res.status == 400) {
        return {
          'error': _serverError(
            data,
            fallback: 'Сервер отклонил оплату (400). Проверьте тариф и промокод.',
          ),
          'status': 400,
          'promo_invalid': data?['promo_invalid'] == true,
        };
      }

      return {
        'error': _serverError(data, fallback: 'Ошибка оплаты [${res.status}]'),
        'status': res.status,
      };
    } on FunctionException catch (e) {
      final data = _asMap(e.details);
      return {
        'error': _serverError(
          data,
          fallback: 'Ошибка сервера оплаты [${e.status}]',
        ),
        'status': e.status,
        'promo_invalid': data?['promo_invalid'] == true,
      };
    } catch (e) {
      return {'error': 'Сеть: $e'};
    }
  }

  /// Activates a 100% promo without going through DonateX.
  Future<Map<String, dynamic>> redeemFreePromo(
    String code,
    String planId,
  ) async {
    final res = await _supabase.rpc(
      'redeem_free_promo',
      params: {
        'p_code': code.trim().toUpperCase(),
        'p_plan_id': planId,
      },
    );

    if (res is Map) return Map<String, dynamic>.from(res);
    return {'ok': true};
  }

  Future<void> launchDonateX(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) {
      throw const FormatException('Некорректная ссылка на оплату');
    }

    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened) {
      throw Exception('Не удалось открыть DonateX');
    }
  }

  static const Map<String, dynamic> _freeLimits = {
    'is_premium': false,
    'max_file_mb': 20,
    'max_folders': 3,
    'max_pins': 3,
    'can_import_stickers': 0,
    'can_translate': false,
    'can_voice_input': false,
    'can_custom_fonts': false,
    'can_video_bg': false,
    'cloud_storage_mb': 100,
    'max_feed_video_sec': 0,
  };

  static Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    return null;
  }

  static String _serverError(
    Map<String, dynamic>? data, {
    required String fallback,
  }) {
    final raw = data?['error'] ?? data?['message'];
    if (raw is String && raw.trim().isNotEmpty) {
      switch (raw) {
        case 'payments_disabled_in_beta':
          return 'Оплата временно отключена в бета-тесте.';
        case 'too_many_pending_payments':
          return 'Слишком много неоплаченных счетов. Подождите 5 минут.';
        case 'plan_not_found':
          return 'Тариф больше недоступен.';
        case 'plan_id_required':
          return 'Тариф не выбран. Обновите список и попробуйте снова.';
        case 'promo_invalid':
          return 'Промокод не подходит для этого тарифа.';
        case 'promo_too_long':
          return 'Промокод слишком длинный.';
        case 'donatex_url_not_configured':
          return 'Платёжный шлюз временно недоступен.';
        case 'not_authenticated':
        case 'auth_header_missing':
          return 'Сессия истекла. Войдите заново.';
        default:
          return raw;
      }
    }
    return fallback;
  }
}
