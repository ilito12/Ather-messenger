import 'package:ather_messenger/services/premium_service.dart';
import 'package:ather_messenger/services/profile_service.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Final Premium screen: four plans, promo validation and DonateX checkout.
class PremiumScreen extends StatefulWidget {
  const PremiumScreen({super.key});

  @override
  State<PremiumScreen> createState() => _PremiumScreenState();
}

class _PremiumScreenState extends State<PremiumScreen>
    with WidgetsBindingObserver {
  final _service = PremiumService();
  final _supabase = Supabase.instance.client;
  final _promoController = TextEditingController();
  final _promoFocus = FocusNode();

  bool _loading = true;
  bool _paymentsDisabled = false;
  String? _loadError;

  List<Map<String, dynamic>> _plans = const [];
  Map<String, dynamic>? _status;
  Map<String, dynamic> _limits = const {};

  String? _selectedPlanId;
  Map<String, dynamic>? _appliedPromo;
  String? _promoError;
  bool _checkingPromo = false;
  bool _processingPayment = false;
  bool _awaitingExternalPayment = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadAll();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _promoController.dispose();
    _promoFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _awaitingExternalPayment) {
      _awaitingExternalPayment = false;
      _loadAll(silent: true);
    }
  }

  bool get _isPremium => _status?['is_premium'] == true;

  Map<String, dynamic>? get _selectedPlan {
    for (final plan in _plans) {
      if (plan['id']?.toString() == _selectedPlanId) return plan;
    }
    return null;
  }

  Future<bool> _loadBetaFlag() async {
    try {
      final flag = await _supabase
          .from('feature_flags')
          .select('enabled')
          .eq('key', 'beta_payments_disabled')
          .maybeSingle();
      return flag?['enabled'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _loadAll({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }

    try {
      // One round-trip: all requests are started together and every error is
      // surfaced through Future.wait instead of becoming an unhandled future.
      final results = await Future.wait<Object?>([
        _service.loadPlans(),
        _service.loadMyStatus(),
        _service.getUserLimits(),
        _loadBetaFlag(),
      ]);

      final plans = results[0] as List<Map<String, dynamic>>;
      final status = results[1] as Map<String, dynamic>?;
      final limits = results[2] as Map<String, dynamic>;
      final beta = results[3] as bool;

      if (!mounted) return;

      setState(() {
        _plans = plans;
        _status = status;
        _limits = limits;
        _paymentsDisabled = beta;
        _loading = false;

        final ids = plans.map((plan) => plan['id']?.toString()).toSet();
        if (_selectedPlanId == null || !ids.contains(_selectedPlanId)) {
          _selectedPlanId =
              plans.isEmpty ? null : plans.first['id']?.toString();
        }
      });
    } catch (e) {
      if (!mounted) return;

      if (silent) {
        _showSnack('Не удалось обновить статус Premium', Colors.orangeAccent);
        return;
      }

      setState(() {
        _loading = false;
        _loadError = 'Не удалось загрузить тарифы.\n${_cleanError(e)}';
      });
    }
  }

  Future<void> _applyPromo() async {
    final plan = _selectedPlan;
    if (plan == null || _checkingPromo) return;

    final code = _promoController.text.trim();
    if (code.isEmpty) {
      setState(() => _promoError = 'Введите промокод');
      return;
    }

    _promoFocus.unfocus();
    setState(() {
      _checkingPromo = true;
      _promoError = null;
      _appliedPromo = null;
    });

    try {
      final result = await _service.validatePromo(code, plan['id'].toString());
      if (!mounted) return;

      setState(() {
        _checkingPromo = false;
        if (result['valid'] == true) {
          _appliedPromo = result;
          _promoError = null;
        } else {
          _promoError = result['error']?.toString() ?? 'Промокод не подходит';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _checkingPromo = false;
        _promoError = 'Ошибка проверки: ${_cleanError(e)}';
      });
    }
  }

  void _clearPromo() {
    setState(() {
      _appliedPromo = null;
      _promoError = null;
      _promoController.clear();
    });
  }

  void _selectPlan(Map<String, dynamic> plan) {
    if (_processingPayment) return;
    final id = plan['id']?.toString();
    if (id == _selectedPlanId) return;

    setState(() {
      _selectedPlanId = id;
      _appliedPromo = null;
      _promoError = null;
      _promoController.clear();
    });
  }

  /// Compact plan switcher: fits four plans on a phone without horizontal
  /// scrolling, and keeps the selected plan in one tap.
  /// SYS//: hero-заголовок Premium — градиент «золото → неон» и корона.
  Widget _heroHeader(Color primary, Color surface) {
    final active = _isPremium;

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: active
              ? [
                  const Color(0xFF3A2E00).withValues(alpha: 0.9),
                  const Color(0xFF122016),
                ]
              : [
                  const Color(0xFF122016),
                  const Color(0xFF0A0F0C),
                ],
        ),
        border: Border.all(
          color: active
              ? const Color(0xFFFFC94D).withValues(alpha: 0.55)
              : primary.withValues(alpha: 0.25),
        ),
        boxShadow: active
            ? [
                BoxShadow(
                  color: const Color(0xFFFFC94D).withValues(alpha: 0.18),
                  blurRadius: 26,
                  spreadRadius: 1,
                ),
              ]
            : null,
      ),
      child: Row(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFFE082), Color(0xFFFFC94D)],
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFFFC94D).withValues(alpha: 0.35),
                  blurRadius: 18,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: const Icon(Icons.workspace_premium,
                color: Color(0xFF241B00), size: 34),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  active ? 'ATHER PREMIUM АКТИВЕН' : 'ATHER PREMIUM',
                  style: TextStyle(
                    color: active ? const Color(0xFFFFC94D) : primary,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w900,
                    fontSize: 14,
                    letterSpacing: 1.4,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  active
                      ? 'Безлимит файлов, эксклюзивные кружки и бейдж профиля.'
                      : 'Снимите лимиты и получите эксклюзивный стиль.',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11.5,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// SYS//: карточки тарифов (Школа / Месяц / Год / Семья) вместо сегментов.
  Widget _planCards(Color primary, Color surface) {
    if (_plans.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final two = constraints.maxWidth > 340;
        final width = two
            ? (constraints.maxWidth - 10) / 2
            : constraints.maxWidth;

        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final plan in _plans)
              SizedBox(
                width: width,
                child: _PlanTile(
                  plan: plan,
                  selected: plan['id']?.toString() == _selectedPlanId,
                  title: _planShortName(plan),
                  price: _finalPrice(plan),
                  originalPrice: _originalPrice(plan),
                  durationDays: _durationDays(plan),
                  primary: primary,
                  surface: surface,
                  onTap: _processingPayment ? null : () => _selectPlan(plan),
                ),
              ),
          ],
        );
      },
    );
  }

  static String _planShortName(Map<String, dynamic> plan) {
    switch (plan['id']?.toString()) {
      case 'school':
        return 'Школа';
      case 'monthly':
        return 'Месяц';
      case 'yearly':
        return 'Год';
      case 'family':
        return 'Семья';
    }

    final name = plan['name']?.toString().trim() ?? '';
    if (name.isEmpty) return 'Тариф';
    final first = name.split(RegExp(r'\s+')).first;
    return first.length > 8 ? '${first.substring(0, 8)}…' : first;
  }

  int _originalPrice(Map<String, dynamic> plan) {
    return (plan['price_rub'] as num?)?.round() ?? 0;
  }

  int _finalPrice(Map<String, dynamic> plan) {
    final promo = _appliedPromo;
    if (promo != null &&
        promo['valid'] == true &&
        promo['plan_id']?.toString() == plan['id']?.toString()) {
      return (promo['final_price'] as num?)?.round() ?? _originalPrice(plan);
    }
    return _originalPrice(plan);
  }

  int _durationDays(Map<String, dynamic> plan) {
    return (plan['duration_days'] as num?)?.round() ?? 30;
  }

  String? _promoLabel() {
    final promo = _appliedPromo;
    if (promo == null) return null;

    final kind = promo['kind']?.toString();
    final discount = (promo['discount_percent'] as num?)?.round() ?? 0;
    final bonus = (promo['bonus_days'] as num?)?.round() ?? 0;

    if (kind == 'free_days') {
      return bonus > 0 ? 'Бесплатно · +$bonus дн.' : 'Бесплатно';
    }
    if (discount >= 100) return 'Бесплатно · 100%';
    if (discount > 0) return 'Скидка $discount%';
    if (bonus > 0) return 'Бонус +$bonus дн.';
    return promo['code']?.toString() ?? 'Применён';
  }

  Future<void> _refreshProfileCache() async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return;
    try {
      await ProfileService().getProfileFull(uid);
    } catch (e) {
      debugPrint('SYS// PREMIUM: profile refresh error: $e');
    }
  }

  Future<void> _processPayment() async {
    final plan = _selectedPlan;
    if (plan == null || _processingPayment) return;

    final price = _finalPrice(plan);

    if (price > 0 && _paymentsDisabled) {
      _showSnack('Оплата временно отключена в бета-тесте', Colors.orangeAccent);
      return;
    }

    final approved = await _confirmPurchase(plan, price);
    if (approved != true || !mounted) return;

    setState(() => _processingPayment = true);

    try {
      if (price == 0) {
        final promoCode = _promoController.text.trim();
        final result = await _service.redeemFreePromo(
          promoCode,
          plan['id'].toString(),
        );

        if (result['ok'] == false) {
          throw Exception(
              result['error'] ?? 'Не удалось активировать промокод');
        }

        if (!mounted) return;
        _showSnack('Premium активирован', const Color(0xFF3EE68A));
        _clearPromo();
        await _refreshProfileCache();
        await _loadAll(silent: true);
        return;
      }

      final result = await _service.createPayment(
        plan['id'].toString(),
        _appliedPromo == null ? null : _promoController.text.trim(),
      );

      if (result['error'] != null) {
        // HTTP 400 means the server rejected the request (usually a promo
        // that no longer fits the plan). Never show a raw server payload.
        final status = (result['status'] as num?)?.toInt();

        if (result['promo_invalid'] == true) {
          _clearPromo();
          _showSnack(result['error'].toString(), Colors.orangeAccent);
        } else if (status == 400) {
          _showSnack(
            'Сервер отклонил оплату (400). ${result['error']}',
            Colors.orangeAccent,
          );
        } else {
          throw Exception(result['error']);
        }
        return;
      }

      if (result['require_free_redeem'] == true) {
        final freeResult = await _service.redeemFreePromo(
          _promoController.text.trim(),
          plan['id'].toString(),
        );
        if (freeResult['ok'] == false) {
          throw Exception(freeResult['error'] ?? 'Промокод не активирован');
        }
        if (!mounted) return;
        _showSnack('Premium активирован', const Color(0xFF3EE68A));
        _clearPromo();
        await _refreshProfileCache();
        await _loadAll(silent: true);
        return;
      }

      final url = result['url']?.toString();
      if (url == null || url.isEmpty) {
        throw Exception('Сервер не вернул ссылку на оплату');
      }

      _awaitingExternalPayment = true;
      await _service.launchDonateX(url);

      if (!mounted) return;
      _showSnack(
        'После оплаты вернитесь в приложение — статус обновится автоматически',
        const Color(0xFF3EE68A),
      );
    } catch (e) {
      _awaitingExternalPayment = false;
      if (!mounted) return;
      _showSnack('Ошибка: ${_cleanError(e)}', Colors.redAccent);
    } finally {
      if (mounted) setState(() => _processingPayment = false);
    }
  }

  Future<bool?> _confirmPurchase(Map<String, dynamic> plan, int price) {
    final primary = context.read<ThemeProvider>().primaryColor;
    final surface = context.read<ThemeProvider>().surfaceColor;

    return showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final free = price == 0;
        return AlertDialog(
          backgroundColor: surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: primary.withValues(alpha: 0.4)),
          ),
          title: Text(
            free ? 'Активировать Premium?' : 'Перейти к оплате?',
            style: TextStyle(
              color: primary,
              fontFamily: 'monospace',
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                plan['name']?.toString().toUpperCase() ?? 'PREMIUM',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                free
                    ? 'Промокод активирует подписку без оплаты.'
                    : 'Откроется защищённая страница DonateX. '
                        'Premium включится автоматически после подтверждения платежа.',
                style: const TextStyle(color: Colors.grey, fontSize: 12),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Text(
                    'К оплате:',
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                  const Spacer(),
                  Text(
                    free ? '0 ₽' : '${_formatRub(price)} ₽',
                    style: TextStyle(
                      color: primary,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('ОТМЕНА', style: TextStyle(color: Colors.grey)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.black,
              ),
              child: Text(
                free ? 'АКТИВИРОВАТЬ' : 'ОПЛАТИТЬ',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        );
      },
    );
  }

  void _showSnack(String message, Color color) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), backgroundColor: color),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;
    final bg = theme.backgroundColor;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: surface,
        iconTheme: IconThemeData(color: primary),
        title: Text(
          '// ATHER PREMIUM',
          style: TextStyle(
            color: primary,
            fontFamily: 'monospace',
            fontWeight: FontWeight.bold,
            fontSize: 14,
            letterSpacing: 1.2,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Обновить',
            onPressed: _loading ? null : () => _loadAll(silent: true),
            icon: Icon(Icons.refresh, color: primary),
          ),
        ],
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: primary))
          : _loadError != null
              ? _ErrorState(
                  message: _loadError!,
                  primary: primary,
                  onRetry: _loadAll,
                )
              : RefreshIndicator(
                  color: primary,
                  backgroundColor: surface,
                  onRefresh: () => _loadAll(silent: true),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
                    children: [
                      _heroHeader(primary, surface),
                      const SizedBox(height: 14),
                      _StatusBanner(
                        isPremium: _isPremium,
                        status: _status,
                        primary: primary,
                      ),
                      const SizedBox(height: 20),
                      _sectionTitle('// ВЫБЕРИТЕ ТАРИФ', primary),
                      const SizedBox(height: 10),
                      if (_plans.isEmpty)
                        _emptyPlans(primary, surface)
                      else ...[
                        _planCards(primary, surface),
                        const SizedBox(height: 12),
                        if (_selectedPlan != null)
                          _PlanCard(
                            plan: _selectedPlan!,
                            selected: true,
                            price: _finalPrice(_selectedPlan!),
                            originalPrice: _originalPrice(_selectedPlan!),
                            durationDays: _durationDays(_selectedPlan!),
                            monthlyBase: _monthlyBasePrice(),
                            primary: primary,
                            surface: surface,
                            onTap: () {},
                          ),
                      ],
                      const SizedBox(height: 24),
                      _sectionTitle('// ПРОМОКОД', primary),
                      const SizedBox(height: 8),
                      _promoCard(primary, surface),
                      const SizedBox(height: 24),
                      _sectionTitle('// ЧТО ВХОДИТ', primary),
                      const SizedBox(height: 10),
                      _featuresCard(primary, surface),
                      if (_paymentsDisabled) ...[
                        const SizedBox(height: 14),
                        _betaNotice(primary, surface),
                      ],
                    ],
                  ),
                ),
      bottomNavigationBar: (_loading || _loadError != null)
          ? null
          : _checkoutBar(primary, surface),
    );
  }

  Widget _sectionTitle(String text, Color primary) {
    return Text(
      text,
      style: TextStyle(
        color: primary.withValues(alpha: 0.75),
        fontSize: 11,
        fontFamily: 'monospace',
        letterSpacing: 1.1,
        fontWeight: FontWeight.bold,
      ),
    );
  }

  Widget _emptyPlans(Color primary, Color surface) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: primary.withValues(alpha: 0.25)),
      ),
      child: const Text(
        'Тарифы пока не настроены. Попробуйте позже.',
        style: TextStyle(color: Colors.grey, fontSize: 13),
      ),
    );
  }

  Widget _promoCard(Color primary, Color surface) {
    final applied = _appliedPromo != null;
    final label = _promoLabel();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: applied
              ? primary.withValues(alpha: 0.7)
              : primary.withValues(alpha: 0.2),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _promoController,
                  focusNode: _promoFocus,
                  enabled: !applied && !_checkingPromo,
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _applyPromo(),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      RegExp(r'[a-zA-Z0-9_-]'),
                    ),
                    LengthLimitingTextInputFormatter(64),
                  ],
                  style: TextStyle(
                    color: applied ? primary : Colors.white,
                    fontFamily: 'monospace',
                    letterSpacing: 1.0,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'ATHER2026',
                    hintStyle: const TextStyle(color: Colors.grey),
                    errorText: _promoError,
                    filled: true,
                    fillColor: Colors.black.withValues(alpha: 0.18),
                    prefixIcon: Icon(
                      applied ? Icons.check_circle : Icons.confirmation_num,
                      color: applied ? primary : Colors.grey,
                      size: 18,
                    ),
                    suffixIcon: applied || _promoController.text.isNotEmpty
                        ? IconButton(
                            tooltip: 'Очистить',
                            onPressed: _checkingPromo ? null : _clearPromo,
                            icon: const Icon(
                              Icons.close,
                              color: Colors.grey,
                              size: 18,
                            ),
                          )
                        : null,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (!applied)
                ElevatedButton(
                  onPressed: _checkingPromo ? null : _applyPromo,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: Colors.black,
                    minimumSize: const Size(92, 46),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: _checkingPromo
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.black,
                          ),
                        )
                      : const Text(
                          'ПРИМЕНИТЬ',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 10,
                            fontFamily: 'monospace',
                          ),
                        ),
                ),
            ],
          ),
          if (applied && label != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.local_offer, color: primary, size: 14),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '$label · ${_promoController.text.trim().toUpperCase()}',
                    style: TextStyle(
                      color: primary,
                      fontFamily: 'monospace',
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _featuresCard(Color primary, Color surface) {
    final plan = _selectedPlan;
    final features = plan?['features'];

    int premiumInt(String key, int fallback) {
      if (features is Map && features[key] is num) {
        return (features[key] as num).round();
      }
      return fallback;
    }

    bool premiumBool(String key, bool fallback) {
      if (features is Map && features[key] is bool) {
        return features[key] as bool;
      }
      return fallback;
    }

    final current = _limits;
    final freeFileMb = (current['max_file_mb'] as num?)?.round() ?? 20;
    final freeFolders = (current['max_folders'] as num?)?.round() ?? 3;
    final freePins = (current['max_pins'] as num?)?.round() ?? 3;
    final freeStickers = (current['can_import_stickers'] as num?)?.round() ?? 0;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: primary.withValues(alpha: 0.2)),
      ),
      child: Column(
        children: [
          _featureHeader(primary),
          _featureRow(
            'Файлы',
            _formatSize(freeFileMb),
            _formatSize(premiumInt('max_file_mb', 2048)),
            primary,
          ),
          _featureRow(
            'Папки',
            _formatCount(freeFolders),
            _formatCount(premiumInt('max_folders', 999)),
            primary,
          ),
          _featureRow(
            'Закрепы',
            _formatCount(freePins),
            _formatCount(premiumInt('max_pins', 20)),
            primary,
          ),
          _featureRow(
            'Стикер-паки',
            _formatCount(freeStickers),
            _formatCount(premiumInt('can_import_stickers', 999)),
            primary,
          ),
          _featureRow(
            'Переводчик',
            _mark(current['can_translate'] == true),
            _mark(premiumBool('can_translate', true)),
            primary,
          ),
          _featureRow(
            'Голосовой ввод',
            _mark(current['can_voice_input'] == true),
            _mark(premiumBool('can_voice_input', true)),
            primary,
          ),
          _featureRow(
            'Кастомные шрифты',
            _mark(current['can_custom_fonts'] == true),
            _mark(premiumBool('can_custom_fonts', true)),
            primary,
          ),
          _featureRow(
            'Фон профиля видео',
            _mark(current['can_video_bg'] == true),
            _mark(premiumBool('can_video_bg', true)),
            primary,
          ),
        ],
      ),
    );
  }

  Widget _featureHeader(Color primary) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'ФУНКЦИЯ',
              style: TextStyle(
                color: Colors.grey,
                fontSize: 9,
                fontFamily: 'monospace',
              ),
            ),
          ),
          const SizedBox(
            width: 62,
            child: Center(
              child: Text(
                'СЕЙЧАС',
                style: TextStyle(
                  color: Colors.grey,
                  fontSize: 9,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ),
          SizedBox(
            width: 62,
            child: Center(
              child: Text(
                'PREMIUM',
                style: TextStyle(
                  color: primary,
                  fontSize: 9,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _featureRow(
    String label,
    String current,
    String premium,
    Color primary,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ),
          SizedBox(
            width: 62,
            child: Center(
              child: Text(
                current,
                style: const TextStyle(color: Colors.grey, fontSize: 11),
              ),
            ),
          ),
          SizedBox(
            width: 62,
            child: Center(
              child: Text(
                premium,
                style: TextStyle(
                  color: primary,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _betaNotice(Color primary, Color surface) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.orangeAccent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.5)),
      ),
      child: const Row(
        children: [
          Icon(Icons.construction, color: Colors.orangeAccent, size: 18),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Оплата временно отключена (бета-тест). Бесплатные промокоды работают.',
              style: TextStyle(color: Colors.orangeAccent, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  Widget _checkoutBar(Color primary, Color surface) {
    final plan = _selectedPlan;
    final price = plan == null ? 0 : _finalPrice(plan);
    final original = plan == null ? 0 : _originalPrice(plan);
    final blocked = _paymentsDisabled && price > 0;

    final buttonText = plan == null
        ? 'ВЫБЕРИТЕ ТАРИФ'
        : blocked
            ? 'ОПЛАТА В БЕТА-ТЕСТЕ'
            : price == 0
                ? 'АКТИВИРОВАТЬ БЕСПЛАТНО'
                : 'ОПЛАТИТЬ ${_formatRub(price)} ₽';

    return Container(
      decoration: BoxDecoration(
        color: surface,
        border: Border(
          top: BorderSide(color: primary.withValues(alpha: 0.16)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      plan == null
                          ? '—'
                          : plan['name']?.toString().toUpperCase() ?? 'PREMIUM',
                      style: TextStyle(
                        color: primary,
                        fontFamily: 'monospace',
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      price == 0
                          ? 'Бесплатно по промокоду'
                          : '${_formatRub(price)} ₽ · DonateX',
                      style: const TextStyle(color: Colors.grey, fontSize: 10),
                    ),
                    if (_appliedPromo != null && original > price)
                      Text(
                        '${_formatRub(original)} ₽',
                        style: const TextStyle(
                          color: Colors.grey,
                          fontSize: 10,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                flex: 2,
                child: SizedBox(
                  height: 48,
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: (plan == null || blocked || _processingPayment)
                        ? null
                        : _processPayment,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primary,
                      foregroundColor: Colors.black,
                      disabledBackgroundColor: primary.withValues(alpha: 0.2),
                      disabledForegroundColor: Colors.grey,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _processingPayment
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.black,
                            ),
                          )
                        : Text(
                            buttonText,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'monospace',
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  int _monthlyBasePrice() {
    for (final plan in _plans) {
      if (plan['kind']?.toString() == 'month' ||
          plan['id']?.toString() == 'monthly') {
        return _originalPrice(plan);
      }
    }
    return 149;
  }

  static String _mark(bool value) => value ? '✓' : '—';

  static String _formatCount(int value) {
    if (value >= 999) return '∞';
    if (value <= 0) return '—';
    return '$value';
  }

  static String _formatSize(int megabytes) {
    if (megabytes >= 1024) {
      final gb = megabytes / 1024;
      return gb == gb.roundToDouble()
          ? '${gb.round()} ГБ'
          : '${gb.toStringAsFixed(1)} ГБ';
    }
    return '$megabytes МБ';
  }

  static String _formatRub(int value) {
    final raw = value.abs().toString();
    final buffer = StringBuffer();

    for (var i = 0; i < raw.length; i++) {
      if (i > 0 && (raw.length - i) % 3 == 0) buffer.write(' ');
      buffer.write(raw[i]);
    }

    return value < 0 ? '-${buffer.toString()}' : buffer.toString();
  }

  static String _cleanError(Object error) {
    return error.toString().replaceFirst('Exception: ', '');
  }
}

// ═══════════════════════════════════════════════════════════════════════════
//  Widgets
// ═══════════════════════════════════════════════════════════════════════════

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.selected,
    required this.price,
    required this.originalPrice,
    required this.durationDays,
    required this.monthlyBase,
    required this.primary,
    required this.surface,
    required this.onTap,
  });

  final Map<String, dynamic> plan;
  final bool selected;
  final int price;
  final int originalPrice;
  final int durationDays;
  final int monthlyBase;
  final Color primary;
  final Color surface;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name = plan['name']?.toString().toUpperCase() ?? 'PREMIUM';
    final badge = plan['badge']?.toString();
    final months = durationDays / 30;
    final perMonth = months > 1.1 ? (price / months).round() : null;
    final savings = _savingsPercent(months);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? primary.withValues(alpha: 0.10) : surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? primary : primary.withValues(alpha: 0.18),
            width: selected ? 2 : 1,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: primary.withValues(alpha: 0.16),
                    blurRadius: 16,
                    spreadRadius: 1,
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: selected ? primary : Colors.grey,
                  size: 16,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected ? primary : Colors.white,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            if (badge != null && badge.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    color: primary,
                    fontSize: 8,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  _PremiumScreenState._formatRub(price),
                  style: TextStyle(
                    color: selected ? primary : Colors.white,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.bold,
                    fontSize: 24,
                    height: 1,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 3, left: 3),
                  child: Text(
                    '₽',
                    style: TextStyle(
                      color: selected ? primary : Colors.grey,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              durationDays >= 365 ? 'на год' : 'на $durationDays дней',
              style: const TextStyle(color: Colors.grey, fontSize: 10),
            ),
            if (perMonth != null) ...[
              const SizedBox(height: 4),
              Text(
                '≈ ${_PremiumScreenState._formatRub(perMonth)} ₽/мес',
                style: TextStyle(
                  color: primary.withValues(alpha: 0.8),
                  fontSize: 9,
                ),
              ),
            ],
            if (savings > 0) ...[
              const SizedBox(height: 6),
              Text(
                '−$savings% к месячному',
                style: const TextStyle(
                  color: Colors.orangeAccent,
                  fontSize: 9,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  int _savingsPercent(double months) {
    if (months < 2 || monthlyBase <= 0 || price <= 0) return 0;
    final full = monthlyBase * months;
    if (full <= 0) return 0;
    final percent = ((1 - price / full) * 100).round();
    return percent.clamp(0, 99).toInt();
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.isPremium,
    required this.status,
    required this.primary,
  });

  final bool isPremium;
  final Map<String, dynamic>? status;
  final Color primary;

  @override
  Widget build(BuildContext context) {
    final until = status?['premium_until']?.toString();
    final untilDate = until == null ? null : DateTime.tryParse(until);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isPremium
              ? [
                  primary.withValues(alpha: 0.20),
                  primary.withValues(alpha: 0.04),
                ]
              : [
                  Colors.white.withValues(alpha: 0.06),
                  Colors.white.withValues(alpha: 0.01),
                ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isPremium
              ? primary.withValues(alpha: 0.7)
              : primary.withValues(alpha: 0.15),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: isPremium
                  ? primary.withValues(alpha: 0.18)
                  : Colors.white.withValues(alpha: 0.05),
              shape: BoxShape.circle,
            ),
            child: Icon(
              isPremium ? Icons.workspace_premium : Icons.lock_outline,
              color: isPremium ? primary : Colors.grey,
              size: 24,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isPremium ? 'PREMIUM АКТИВЕН' : 'СВОБОДНЫЙ ПЛАН',
                  style: TextStyle(
                    color: isPremium ? primary : Colors.white70,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isPremium
                      ? 'Действует до ${_formatDate(untilDate)}'
                      : 'Выберите тариф, чтобы открыть все функции.',
                  style: const TextStyle(color: Colors.grey, fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _formatDate(DateTime? value) {
    if (value == null) return 'бессрочно';
    final local = value.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    return '$day.$month.${local.year}';
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({
    required this.message,
    required this.primary,
    required this.onRetry,
  });

  final String message;
  final Color primary;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off, color: primary, size: 42),
            const SizedBox(height: 14),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.grey, fontSize: 12),
            ),
            const SizedBox(height: 18),
            ElevatedButton(
              onPressed: () => onRetry(),
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.black,
              ),
              child: const Text('ПОВТОРИТЬ'),
            ),
          ],
        ),
      ),
    );
  }
}

/// SYS//: карточка тарифа в сетке — с ценой, сроком и выделением при выборе.
class _PlanTile extends StatelessWidget {
  final Map<String, dynamic> plan;
  final bool selected;
  final String title;
  final int price;
  final int originalPrice;
  final int durationDays;
  final Color primary;
  final Color surface;
  final VoidCallback? onTap;

  const _PlanTile({
    required this.plan,
    required this.selected,
    required this.title,
    required this.price,
    required this.originalPrice,
    required this.durationDays,
    required this.primary,
    required this.surface,
    required this.onTap,
  });

  bool get _bestValue {
    final id = plan['id']?.toString();
    return id == 'yearly' || id == 'family';
  }

  @override
  Widget build(BuildContext context) {
    final discounted = price < originalPrice;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: selected ? primary.withValues(alpha: 0.10) : surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? primary : primary.withValues(alpha: 0.18),
            width: selected ? 1.8 : 1,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: primary.withValues(alpha: 0.18),
                    blurRadius: 16,
                    spreadRadius: 1,
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected ? primary : Colors.white70,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w700,
                      fontSize: 10.5,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
                if (selected)
                  Icon(Icons.check_circle, color: primary, size: 15)
                else if (_bestValue)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(5),
                      color: const Color(0xFFFFC94D).withValues(alpha: 0.15),
                      border: Border.all(
                        color: const Color(0xFFFFC94D).withValues(alpha: 0.4),
                      ),
                    ),
                    child: const Text(
                      'ВЫГОДНО',
                      style: TextStyle(
                        color: Color(0xFFFFC94D),
                        fontSize: 7.5,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '$price',
                  style: TextStyle(
                    color: selected ? primary : Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    height: 1,
                  ),
                ),
                const SizedBox(width: 3),
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    '₽',
                    style: TextStyle(
                      color: selected
                          ? primary.withValues(alpha: 0.8)
                          : Colors.white54,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const Spacer(),
                if (discounted)
                  Text(
                    '$originalPrice',
                    style: const TextStyle(
                      color: Colors.white30,
                      fontSize: 10,
                      decoration: TextDecoration.lineThrough,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              durationDays >= 365
                  ? 'на год'
                  : durationDays >= 180
                      ? 'на ${(durationDays / 30).round()} мес.'
                      : 'на $durationDays дн.',
              style: TextStyle(
                color:
                    selected ? primary.withValues(alpha: 0.65) : Colors.white38,
                fontSize: 9.5,
                fontFamily: 'monospace',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
