import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/screens/auth_screen.dart';
import 'package:ather_messenger/screens/dialogs_screen.dart';

class TermsShieldScreen extends StatefulWidget {
  const TermsShieldScreen({super.key});

  @override
  State<TermsShieldScreen> createState() => _TermsShieldScreenState();
}

class _TermsShieldScreenState extends State<TermsShieldScreen>
    with TickerProviderStateMixin {
  static const String _termsVersion = '2026.10.18';

  // ИСПРАВЛЕННЫЕ ССЫЛКИ
  static const String _githubUrl = 'https://github.com/ilito12/Ather-messenger';
  static const String _tgDevUrl = 'https://t.me/personalllaccount';
  static const String _tgProjectUrl = 'https://t.me/Project12root';

  final ScrollController _scrollController = ScrollController();

  late final AnimationController _shieldCtrl;
  late final AnimationController _fadeCtrl;
  late final AnimationController _cursorCtrl;
  late final AnimationController _scanCtrl;
  late final AnimationController _pulseCtrl; // Для мигания рамок

  bool _scrolledToBottom = false;
  bool _isChecked = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _shieldCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat(reverse: true);

    _fadeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    )..forward();

    _cursorCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    )..repeat(reverse: true);

    _scanCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat();

    // Контроллер для пульсации рамок
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);

    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _shieldCtrl.dispose();
    _fadeCtrl.dispose();
    _cursorCtrl.dispose();
    _scanCtrl.dispose();
    _pulseCtrl.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrolledToBottom &&
        _scrollController.hasClients &&
        _scrollController.position.pixels >=
            _scrollController.position.maxScrollExtent - 40) {
      setState(() => _scrolledToBottom = true);
    }
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _acceptTerms() async {
    if (!_isChecked) return;
    HapticFeedback.mediumImpact(); // Тактильный отклик
    setState(() => _isSaving = true);

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('accepted_terms', true);
      await prefs.setString('accepted_terms_version', _termsVersion);
      await prefs.setString(
          'accepted_terms_at', DateTime.now().toUtc().toIso8601String());

      if (!mounted) return;

      final session = Supabase.instance.client.auth.currentSession;
      if (session != null) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(
            builder: (_) =>
                DialogsScreen(isRussian: true, onLanguageToggle: () {}),
          ),
              (route) => false,
        );
      } else {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const AuthScreen()),
              (route) => false,
        );
      }
    } catch (e) {
      debugPrint('SYS// TERMS: accept error: $e');
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;
    final bg = theme.backgroundColor;

    return Scaffold(
      backgroundColor: bg,
      body: Stack(
        children: [
          // 1. Анимированный фон (Сетка + Сканирующая линия)
          Positioned.fill(
            child: IgnorePointer(
              child: Stack(
                children: [
                  CustomPaint(
                    painter: _GridPainter(color: primary.withValues(alpha: 0.03)),
                    size: Size.infinite,
                  ),
                  AnimatedBuilder(
                    animation: _scanCtrl,
                    builder: (_, __) {
                      final screenHeight = MediaQuery.of(context).size.height;
                      final y = screenHeight * _scanCtrl.value;
                      return Positioned(
                        top: y,
                        left: 0,
                        right: 0,
                        child: Container(
                          height: 40,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                primary.withValues(alpha: 0),
                                primary.withValues(alpha: 0.05),
                                primary.withValues(alpha: 0),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),

          // 2. Основной контент
          SafeArea(
            child: FadeTransition(
              opacity: CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOut),
              child: Column(
                children: [
                  _buildHeader(primary, surface),
                  Expanded(
                    child: Scrollbar(
                      controller: _scrollController,
                      thumbVisibility: true,
                      child: SingleChildScrollView(
                        controller: _scrollController,
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _shieldHero(primary, surface),
                            const SizedBox(height: 22),

                            _section(
                              number: '01',
                              title: 'О ПРОЕКТЕ',
                              primary: primary,
                              surface: surface,
                              children: [
                                _para(
                                  'Ather Messenger — свободное программное обеспечение '
                                      'с открытым исходным кодом (Open Source), распространяемое '
                                      'на условиях лицензии MIT. Полный исходный код доступен по адресу:',
                                ),
                                const SizedBox(height: 6),
                                _linkTile(
                                  primary: primary,
                                  icon: Icons.code,
                                  label: _githubUrl,
                                  onTap: () => _openUrl(_githubUrl),
                                ),
                                const SizedBox(height: 8),
                                _para(
                                  'Приложение предоставляется по принципу «AS IS» '
                                      '(«как есть»). Разработчик не является оператором связи, '
                                      'не оказывает телекоммуникационных услуг и не выступает '
                                      'хостинг-провайдером пользовательского контента.',
                                ),
                              ],
                            ),

                            _section(
                              number: '02',
                              title: 'ПРАВОВАЯ ОСНОВА',
                              primary: primary,
                              surface: surface,
                              children: [
                                _para(
                                  'Использование Приложения регулируется '
                                      'законодательством Российской Федерации, в том числе:',
                                ),
                                const SizedBox(height: 6),
                                _bullet(primary, 'Федеральный закон № 149-ФЗ «Об информации, информационных технологиях и о защите информации»'),
                                _bullet(primary, 'Федеральный закон № 152-ФЗ «О персональных данных»'),
                                _bullet(primary, 'Гражданский кодекс РФ, часть IV (интеллектуальная собственность)'),
                                _bullet(primary, 'Уголовный кодекс РФ (ст. 272, 273, 274, 274.1, 274.2)'),
                                const SizedBox(height: 8),
                                _para('Используя Приложение, Пользователь подтверждает, что ознакомлен с указанными нормативными актами и обязуется их соблюдать.'),
                              ],
                            ),

                            _section(
                              number: '03',
                              title: 'ПЕРСОНАЛЬНЫЕ ДАННЫЕ',
                              primary: primary,
                              surface: surface,
                              children: [
                                _para('Обработка персональных данных осуществляется в соответствии с ФЗ-152. Разработчик обрабатывает следующие категории данных:'),
                                const SizedBox(height: 6),
                                _bullet(primary, 'Адрес электронной почты — для аутентификации'),
                                _bullet(primary, 'Имя пользователя (username) — по желанию Пользователя'),
                                _bullet(primary, 'Технические данные устройства и IP-адрес — для защиты аккаунта'),
                                _bullet(primary, 'Идентификатор push-уведомлений (FCM token) — для доставки уведомлений'),
                                const SizedBox(height: 8),
                                _para('Содержимое сообщений хранится в зашифрованном виде (AES-256) и недоступно Разработчику в открытом виде. Ключи шифрования формируются на устройстве Пользователя и не передаются на серверы Разработчика.'),
                                const SizedBox(height: 8),
                                _para('Пользователь вправе в любой момент отозвать согласие на обработку персональных данных путём удаления аккаунта.'),
                              ],
                            ),

                            _section(
                              number: '04',
                              title: 'ЗАПРЕЩЁННОЕ ИСПОЛЬЗОВАНИЕ',
                              primary: primary,
                              surface: surface,
                              children: [
                                _para('Приложение НЕ предназначено и НЕ может использоваться для следующих целей:'),
                                const SizedBox(height: 6),
                                _bullet(primary, 'несанкционированный доступ к чужой информации (ст. 272 УК РФ)'),
                                _bullet(primary, 'создание, распространение и использование вредоносного ПО (ст. 273 УК РФ)'),
                                _bullet(primary, 'нарушение правил эксплуатации средств хранения и передачи информации (ст. 274 УК РФ)'),
                                _bullet(primary, 'распространение материалов, содержащих детскую порнографию (ст. 242.1 УК РФ)'),
                                _bullet(primary, 'пропаганда терроризма и экстремизма (ст. 205.2, 280 УК РФ)'),
                                _bullet(primary, 'распространение наркотических средств и их пропаганда (ст. 228, 230 УК РФ)'),
                                _bullet(primary, 'мошенничество и иные корыстные преступления (ст. 159 УК РФ)'),
                                _bullet(primary, 'нарушение авторских и смежных прав (ст. 146 УК РФ)'),
                                _bullet(primary, 'травля, угрозы, клевета, разжигание ненависти (ст. 128.1, 282 УК РФ)'),
                                const SizedBox(height: 8),
                                _para('Запрещено передавать через Приложение любые материалы, распространение которых ограничено или запрещено законодательством РФ. Ответственность за содержание передаваемых сообщений несёт исключительно Пользователь, их отправивший.'),
                              ],
                            ),

                            _section(
                              number: '05',
                              title: 'КОНФИДЕНЦИАЛЬНОСТЬ И ШИФРОВАНИЕ',
                              primary: primary,
                              surface: surface,
                              children: [
                                _para('Все сообщения шифруются на устройстве Пользователя алгоритмом AES-256 (симметричное шифрование) перед отправкой. Ключ шифрования генерируется на основе идентификатора чата и не покидает устройство в открытом виде.'),
                                const SizedBox(height: 8),
                                _para('Разработчик не имеет технической возможности прочитать содержимое переписки. При этом Пользователь должен осознавать, что скриншоты, копирование текста и действия собеседника на его собственном устройстве находятся вне зоны контроля Приложения.'),
                              ],
                            ),

                            _section(
                              number: '06',
                              title: 'МОДЕРАЦИЯ И ЖАЛОБЫ',
                              primary: primary,
                              surface: surface,
                              children: [
                                _para('Пользователь вправе подать жалобу на любой контент или аккаунт через интерфейс Приложения. Разработчик рассматривает жалобы в разумные сроки и вправе ограничить доступ к аккаунту при выявлении нарушений настоящих Условий или законодательства РФ.'),
                                const SizedBox(height: 8),
                                _para('Разработчик также вправе передавать информацию уполномоченным государственным органам по их законным запросам в порядке, установленном законодательством РФ.'),
                              ],
                            ),

                            _section(
                              number: '07',
                              title: 'ИНТЕЛЛЕКТУАЛЬНАЯ СОБСТВЕННОСТЬ',
                              primary: primary,
                              surface: surface,
                              children: [
                                _para('Исходный код Ather Messenger распространяется на условиях лицензии MIT: любой может свободно использовать, копировать, изменять и распространять код при условии сохранения оригинального уведомления об авторских правах.'),
                                const SizedBox(height: 8),
                                _para('Ответственность за любые производные работы, созданные третьими лицами на основе открытого кода, лежит на авторах этих производных работ. Разработчик оригинального проекта не несёт ответственности за использование кода третьими лицами.'),
                              ],
                            ),

                            _section(
                              number: '08',
                              title: 'ОГРАНИЧЕНИЕ ОТВЕТСТВЕННОСТИ',
                              primary: primary,
                              surface: surface,
                              children: [
                                _para('Приложение предоставляется «AS IS» без каких-либо гарантий, явных или подразумеваемых, включая гарантии товарной пригодности или пригодности для конкретной цели.'),
                                const SizedBox(height: 8),
                                _para('В максимально допустимой законом степени Разработчик не несёт ответственности за:'),
                                const SizedBox(height: 6),
                                _bullet(primary, 'любые действия Пользователей, совершённые с использованием Приложения'),
                                _bullet(primary, 'упущенную выгоду, моральный вред или иные убытки, связанные с использованием Приложения'),
                                _bullet(primary, 'содержание сообщений и файлов, передаваемых Пользователями друг другу'),
                                _bullet(primary, 'перебои в работе, вызванные сторонними сервисами (Supabase, Firebase, интернет-провайдер)'),
                              ],
                            ),

                            _section(
                              number: '09',
                              title: 'ИЗМЕНЕНИЯ УСЛОВИЙ',
                              primary: primary,
                              surface: surface,
                              children: [
                                _para('Разработчик вправе изменять настоящие Условия. Актуальная редакция всегда доступна внутри Приложения и по адресу репозитория на GitHub. Продолжение использования Приложения после изменений означает принятие новой редакции.'),
                              ],
                            ),

                            _section(
                              number: '10',
                              title: 'КОНТАКТЫ И ЖАЛОБЫ',
                              primary: primary,
                              surface: surface,
                              children: [
                                _para('По любым вопросам, связанным с работой Приложения, нарушениями авторских прав или требованиями государственных органов, обращайтесь по каналам:'),
                                const SizedBox(height: 8),
                                _linkTile(
                                  primary: primary,
                                  icon: Icons.terminal,
                                  label: 'ТГК Разработчика',
                                  onTap: () => _openUrl(_tgDevUrl),
                                ),
                                const SizedBox(height: 6),
                                _linkTile(
                                  primary: primary,
                                  icon: Icons.forum,
                                  label: 'ТГК Проекта',
                                  onTap: () => _openUrl(_tgProjectUrl),
                                ),
                                const SizedBox(height: 6),
                                _linkTile(
                                  primary: primary,
                                  icon: Icons.code,
                                  label: 'GitHub — Issues',
                                  onTap: () => _openUrl('$_githubUrl/issues'),
                                ),
                              ],
                            ),
                            const SizedBox(height: 22),
                            _footer(primary),
                            const SizedBox(height: 12),
                          ],
                        ),
                      ),
                    ),
                  ),
                  _bottomBar(primary, surface),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(Color primary, Color surface) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      color: surface,
      child: Row(
        children: [
          AnimatedBuilder(
            animation: _cursorCtrl,
            builder: (_, __) => Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: primary.withValues(alpha: 0.4 + 0.5 * _cursorCtrl.value),
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            'SYS://TERMS_AND_SECURITY',
            style: TextStyle(
              color: primary,
              fontFamily: 'monospace',
              fontWeight: FontWeight.w700,
              letterSpacing: 1.4,
              fontSize: 12.5,
            ),
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(3),
              border: Border.all(color: primary.withValues(alpha: 0.4)),
            ),
            child: Text(
              'ред. $_termsVersion',
              style: TextStyle(
                color: primary,
                fontSize: 9.5,
                fontFamily: 'monospace',
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _shieldHero(Color primary, Color surface) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 18),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: primary.withValues(alpha: 0.18)),
        boxShadow: [
          BoxShadow(
            color: primary.withValues(alpha: 0.05),
            blurRadius: 24,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Column(
        children: [
          AnimatedBuilder(
            animation: _shieldCtrl,
            builder: (_, __) {
              final t = _shieldCtrl.value;
              return Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: primary.withValues(alpha: 0.4 + 0.4 * t),
                    width: 2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: primary.withValues(alpha: 0.15 + 0.20 * t),
                      blurRadius: 30 * (0.6 + 0.4 * t),
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: Icon(Icons.verified_user, color: primary, size: 44),
              );
            },
          ),
          const SizedBox(height: 16),
          Text(
            'УСЛОВИЯ И БЕЗОПАСНОСТЬ',
            style: TextStyle(
              color: primary,
              fontSize: 17,
              fontWeight: FontWeight.w900,
              letterSpacing: 3,
              fontFamily: 'monospace',
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Редакция от 18 октября 2026 года',
            style: TextStyle(
              color: primary.withValues(alpha: 0.65),
              fontSize: 11,
              fontFamily: 'monospace',
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Пожалуйста, ознакомьтесь с условиями перед началом использования.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.55),
              fontSize: 11.5,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  // ИСПРАВЛЕНО: Добавлена пульсация рамки для блоков
  Widget _section({
    required String number,
    required String title,
    required Color primary,
    required Color surface,
    required List<Widget> children,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: AnimatedBuilder(
        animation: _pulseCtrl,
        builder: (context, child) {
          // Мигание рамки: от 0.14 (тусклая) до 0.45 (яркая)
          final borderAlpha = 0.14 + (0.31 * _pulseCtrl.value);

          return Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: surface.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: primary.withValues(alpha: borderAlpha)),
              boxShadow: [
                BoxShadow(
                  color: primary.withValues(alpha: 0.02 * _pulseCtrl.value),
                  blurRadius: 10,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: primary.withValues(alpha: 0.4)),
                      ),
                      child: Text(
                        number,
                        style: TextStyle(
                          color: primary,
                          fontSize: 10,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        title,
                        style: TextStyle(
                          color: primary,
                          fontSize: 12,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ...children,
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _para(String text) {
    return Text(
      text,
      style: const TextStyle(
        color: Colors.white70,
        fontSize: 12.5,
        height: 1.55,
      ),
    );
  }

  Widget _bullet(Color primary, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4, left: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(
                color: primary.withValues(alpha: 0.75),
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 12,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _linkTile({
    required Color primary,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: primary.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: primary.withValues(alpha: 0.28)),
        ),
        child: Row(
          children: [
            Icon(icon, color: primary, size: 16),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: primary.withValues(alpha: 0.9),
                  fontSize: 11.5,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Icon(Icons.open_in_new, color: primary.withValues(alpha: 0.6), size: 14),
          ],
        ),
      ),
    );
  }

  Widget _footer(Color primary) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: primary.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: primary.withValues(alpha: 0.16)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '// ДИСКЛЕЙМЕР',
            style: TextStyle(
              color: primary.withValues(alpha: 0.8),
              fontSize: 10.5,
              fontFamily: 'monospace',
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Ather Messenger не создан и не предназначен для несанкционированного '
                'доступа к информации, распространения вредоносного ПО, материалов, '
                'запрещённых законодательством РФ, а также для любых иных противоправных '
                'действий. Использование Приложения в указанных целях прямо запрещено.',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.65),
              fontSize: 11,
              height: 1.55,
              fontStyle: FontStyle.italic,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '© 2026 Ather Project · MIT License · Open Source',
            style: TextStyle(
              color: primary.withValues(alpha: 0.5),
              fontSize: 10,
              fontFamily: 'monospace',
              letterSpacing: 0.8,
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomBar(Color primary, Color surface) {
    final canAccept = _isChecked && _scrolledToBottom;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      decoration: BoxDecoration(
        color: surface,
        border: Border(
          top: BorderSide(color: primary.withValues(alpha: 0.14), width: 1),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: () {
              HapticFeedback.lightImpact();
              setState(() => _isChecked = !_isChecked);
            },
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: _isChecked ? primary : Colors.transparent,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: _isChecked ? primary : primary.withValues(alpha: 0.5),
                        width: 1.5,
                      ),
                    ),
                    child: _isChecked
                        ? Icon(Icons.check, color: surface, size: 14)
                        : null,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Я ознакомлен(а) с условиями, политикой конфиденциальности '
                          'и правилами безопасности, принимаю их в полном объёме',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 11.5,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!_scrolledToBottom)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Icon(Icons.arrow_downward, color: primary.withValues(alpha: 0.5), size: 12),
                  const SizedBox(width: 6),
                  Text(
                    'Прокрутите до конца, чтобы продолжить',
                    style: TextStyle(
                      color: primary.withValues(alpha: 0.55),
                      fontSize: 10.5,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                boxShadow: canAccept
                    ? [
                  BoxShadow(
                    color: primary.withValues(alpha: 0.4),
                    blurRadius: 15,
                    spreadRadius: 2,
                  ),
                ]
                    : [],
              ),
              child: ElevatedButton(
                onPressed: canAccept && !_isSaving ? _acceptTerms : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: surface,
                  disabledBackgroundColor: primary.withValues(alpha: 0.22),
                  disabledForegroundColor: Colors.white24,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  elevation: 0,
                ),
                child: _isSaving
                    ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                )
                    : const Text(
                  '> ПРИНЯТЬ И ПРОДОЛЖИТЬ',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.3,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// КЛАСС ДЛЯ ОТРИСОВКИ СЕТКИ НА ФОНЕ
class _GridPainter extends CustomPainter {
  final Color color;
  _GridPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;

    const step = 40.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}