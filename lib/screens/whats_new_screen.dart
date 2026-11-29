// SYS//: «Что нового» — показывается один раз после обновления версии.
//
// Версия сравнивается с `last_seen_version` в SharedPreferences. Если ключа
// ещё нет — это либо чистая установка (вариант «Добро пожаловать»), либо
// апгрейд со старой сборки (тогда смотрим legacy-ключи). Контент берётся из
// `constants/changelog.dart`, чтобы не дублировать тексты.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ather_messenger/constants/changelog.dart';
import 'package:ather_messenger/constants/env.dart';
import 'package:ather_messenger/screens/customization_screen.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

class WhatsNewScreen extends StatefulWidget {
  /// Явная запись чейнджлога (иначе подбирается по `Env.appVersion`).
  final ChangelogEntry? entry;

  /// Legacy: вызывается вместо навигации (используется старыми экранами).
  final VoidCallback? onClose;

  /// Экран, который нужно открыть после закрытия (обычно DialogsScreen).
  final Widget? next;

  /// Чистая установка — другой заголовок.
  final bool welcome;

  const WhatsNewScreen({
    super.key,
    this.entry,
    this.onClose,
    this.next,
    this.welcome = false,
  });

  static const String _lastSeenKey = 'last_seen_version';
  static const String _legacyKey = 'whats_new_seen_version';

  /// SYS//: показывать ли экран для текущей версии.
  static Future<bool> shouldShowVersionChange() async {
    final prefs = await SharedPreferences.getInstance();
    final last = prefs.getString(_lastSeenKey) ??
        prefs.getString(_legacyKey) ??
        '';
    return last != Env.appVersion;
  }

  /// SYS//: первый запуск на устройстве (нет ни одного «увиденного» релиза).
  static Future<bool> isFirstInstall() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_lastSeenKey) == null &&
        prefs.getString(_legacyKey) == null &&
        prefs.getInt('last_changelog_seen') == null;
  }

  /// Legacy API (main/about): «пора показать?».
  static Future<bool> shouldShow() => shouldShowVersionChange();

  /// Отмечает текущую версию как просмотренную.
  static Future<void> markSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastSeenKey, Env.appVersion);
    await prefs.setString(_legacyKey, Env.appVersion);
    // Совместимость со старым экраном чейнджлога.
    await prefs.setInt('last_changelog_seen', 999999);
  }

  /// SYS//: выбирает запись чейнджлога под текущую версию.
  static ChangelogEntry resolveEntry() {
    return Changelog.forVersionName(Env.appVersion) ?? Changelog.latest;
  }

  /// SYS//: оборачивает экран приложения в «Что нового», если версия новая.
  static Future<Widget> gate(Widget app) async {
    try {
      if (await shouldShowVersionChange()) {
        final welcome = await isFirstInstall();
        return WhatsNewScreen(next: app, welcome: welcome);
      }
    } catch (_) {
      // SYS//: ошибка preferences не должна блокировать вход.
    }
    return app;
  }

  @override
  State<WhatsNewScreen> createState() => _WhatsNewScreenState();
}

class _WhatsNewScreenState extends State<WhatsNewScreen>
    with TickerProviderStateMixin {
  static const Color _accent = Color(0xFF3EE68A);
  static const Color _bg = Color(0xFF040705);
  static const Color _text = Color(0xFFE5F0EA);
  static const Color _dim = Color(0xFF7A9589);

  late final AnimationController _pulse;
  late final AnimationController _stagger;

  late final ChangelogEntry _entry;
  late final List<ChangelogFeature> _features;

  @override
  void initState() {
    super.initState();
    _entry = widget.entry ?? WhatsNewScreen.resolveEntry();
    _features = [..._entry.added, ..._entry.improved].take(8).toList();

    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);

    _stagger = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..forward();
  }

  @override
  void dispose() {
    _pulse.dispose();
    _stagger.dispose();
    super.dispose();
  }

  Future<void> _finish({bool configure = false}) async {
    await WhatsNewScreen.markSeen();
    if (!mounted) return;

    if (widget.onClose != null) {
      widget.onClose!();
      return;
    }

    final nav = Navigator.of(context);

    if (widget.next != null) {
      nav.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => widget.next!),
        (route) => false,
      );
    } else if (nav.canPop()) {
      nav.pop();
    }

    if (configure) {
      // SYS//: сразу в кастомизацию — Ghost Mode, звук, форма кружков.
      nav.push(
        MaterialPageRoute(builder: (_) => const CustomizationScreen()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final primary = theme.primaryColor;
    final bg = theme.backgroundColor;

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                children: [
                  _buildHeader(primary),
                  const SizedBox(height: 18),
                  for (var i = 0; i < _features.length; i++)
                    _buildAnimatedCard(i, _features[i], theme),
                  const SizedBox(height: 8),
                ],
              ),
            ),
            _buildActions(primary),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(Color primary) {
    return Column(
      children: [
        AnimatedBuilder(
          animation: _pulse,
          builder: (_, __) {
            final v = _pulse.value;
            return Container(
              width: 78 + 8 * v,
              height: 78 + 8 * v,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _accent.withValues(alpha: 0.10 + 0.07 * v),
                border: Border.all(
                  color: _accent.withValues(alpha: 0.35 + 0.35 * v),
                  width: 2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: _accent.withValues(alpha: 0.10 + 0.12 * v),
                    blurRadius: 24 + 12 * v,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: const Icon(Icons.auto_awesome, color: _accent, size: 34),
            );
          },
        ),
        const SizedBox(height: 18),
        Text(
          widget.welcome
              ? '// ДОБРО ПОЖАЛОВАТЬ'
              : 'SYS// ОБНОВЛЕНИЕ ${_entry.versionName}',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: _accent,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w900,
            fontSize: 18,
            letterSpacing: 1.4,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          widget.welcome
              ? 'Ather ${_entry.versionName} — вот что уже внутри.'
              : 'Что нового с прошлой версии',
          textAlign: TextAlign.center,
          style: const TextStyle(color: _dim, fontSize: 12.5, height: 1.4),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: _accent.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _accent.withValues(alpha: 0.40)),
          ),
          child: Text(
            'v${_entry.versionName} · ${_entry.date}',
            style: const TextStyle(
              color: _accent,
              fontFamily: 'monospace',
              fontSize: 10,
              letterSpacing: 0.6,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAnimatedCard(int index, ChangelogFeature f, ThemeProvider theme) {
    final start = (index * 0.08).clamp(0.0, 0.6);
    final end = (start + 0.4).clamp(0.0, 1.0);
    final anim = CurvedAnimation(
      parent: _stagger,
      curve: Interval(start, end, curve: Curves.easeOutCubic),
    );

    return FadeTransition(
      opacity: anim,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.12),
          end: Offset.zero,
        ).animate(anim),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _card(f, theme),
        ),
      ),
    );
  }

  Widget _card(ChangelogFeature f, ThemeProvider theme) {
    const colors = [
      Color(0xFF3EE68A),
      Color(0xFF7FD1FF),
      Color(0xFFFFC560),
      Color(0xFFFF8C66),
      Color(0xFFC792FF),
      Color(0xFF57E0D0),
    ];
    final color = colors[f.title.hashCode.abs() % colors.length];

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: theme.surfaceColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.30)),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.05),
            blurRadius: 14,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: color.withValues(alpha: 0.45)),
            ),
            child: Text(f.icon, style: const TextStyle(fontSize: 20)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  f.title,
                  style: const TextStyle(
                    color: _text,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  f.description,
                  style: const TextStyle(
                    color: _dim,
                    fontSize: 11,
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

  Widget _buildActions(Color primary) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
      decoration: BoxDecoration(
        color: _bg,
        border: Border(
          top: BorderSide(color: _accent.withValues(alpha: 0.10)),
        ),
      ),
      child: Column(
        children: [
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              key: const ValueKey('whats_new_configure'),
              onPressed: () => _finish(configure: true),
              icon: const Icon(Icons.tune, size: 18),
              label: const Text(
                'НАСТРОИТЬ СЕЙЧАС',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.1,
                  fontSize: 13,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: _accent,
                foregroundColor: Colors.black,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: TextButton(
              onPressed: () => _finish(),
              style: TextButton.styleFrom(
                foregroundColor: primary.withValues(alpha: 0.8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: primary.withValues(alpha: 0.25)),
                ),
              ),
              child: const Text(
                'ПОЗЖЕ',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
