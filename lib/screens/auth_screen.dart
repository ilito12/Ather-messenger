import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:ather_messenger/constants/env.dart';
import 'package:ather_messenger/theme/app_theme.dart';
import 'package:ather_messenger/screens/dialogs_screen.dart';
import 'package:ather_messenger/screens/ban_screen.dart';
import 'package:ather_messenger/services/ban_service.dart';
import 'package:ather_messenger/screens/profile_setup_screen.dart';
import 'package:ather_messenger/services/notification_service.dart';
import 'package:ather_messenger/services/security_service.dart'; // ✅ Anti-bruteforce + device fingerprint
import 'package:ather_messenger/utils/safe_parse.dart';
import 'package:ather_messenger/widgets/google_signin_sheet.dart';
import 'package:ather_messenger/services/account_manager.dart';
import 'package:ather_messenger/screens/whats_new_screen.dart';

final DateTime betaCutoffDate = DateTime(2026, 9, 11, 0, 0, 0);

final List<String> allowedBetaEmails = [
  'nikitagoryushev@gmail.com',
  'test@gmail.com',
].map((e) => e.trim().toLowerCase()).toList();

// ═══════════════════════════════════════════════════════════════════════════
//  ПАЛИТРА — мягкая, без «вырви глаз»
// ═══════════════════════════════════════════════════════════════════════════
class _C {
  static const primary = Color(0xFF3EE68A);       // мягкий изумруд
  static const primaryDim = Color(0x663EE68A);    // 40% opacity
  static const primaryFaint = Color(0x1A3EE68A);  // 10% opacity
  static const surface = Color(0xFF0D1612);       // тёмная зелёно-серая
  static const deep = Color(0xFF070D0A);          // почти чёрный зелёный
  static const bg = Color(0xFF040705);            // фон
  static const text = Color(0xFFE5F0EA);          // мягкий off-white
  static const textDim = Color(0xFF7A9589);       // приглушённый текст
  static const red = Color(0xFFFF6B7A);           // мягкий красный
  static const amber = Color(0xFFFFC560);         // тёплый амбер
}

// ═══════════════════════════════════════════════════════════════════════════
//  1. BETA PLUG SCREEN
// ═══════════════════════════════════════════════════════════════════════════
class BetaPlugScreen extends StatefulWidget {
  final DateTime? targetDate;
  const BetaPlugScreen({super.key, this.targetDate});

  @override
  State<BetaPlugScreen> createState() => _BetaPlugScreenState();
}

class _BetaPlugScreenState extends State<BetaPlugScreen> {
  Timer? _timer;
  Duration _remaining = Duration.zero;
  bool _isDecrypted = false;
  bool _isGlitching = false;

  @override
  void initState() {
    super.initState();
    _updateRemaining();
    _timer = Timer.periodic(
        const Duration(milliseconds: 33), (_) => _updateRemaining());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _updateRemaining() {
    final target = widget.targetDate ?? betaCutoffDate;
    final now = DateTime.now();
    if (now.isAfter(target)) {
      _timer?.cancel();
      setState(() => _remaining = Duration.zero);
      _checkProfileAndNavigate();
    } else {
      setState(() => _remaining = target.difference(now));
    }
  }

  Future<void> _checkProfileAndNavigate() async {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) {
      if (mounted) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const AuthScreen()),
              (route) => false,
        );
      }
      return;
    }
    try {
      final profile = await Supabase.instance.client
          .from('profiles')
          .select('username, phone, phone_number')
          .eq('id', user.id)
          .maybeSingle();

      final hasUsername = profile != null &&
          profile['username'] != null &&
          profile['username'].toString().trim().isNotEmpty;
      final hasPhone = profile != null &&
          ((profile['phone'] != null &&
              profile['phone'].toString().trim().isNotEmpty) ||
              (profile['phone_number'] != null &&
                  profile['phone_number'].toString().trim().isNotEmpty));

      if (!mounted) return;
      if (hasUsername && hasPhone) {
        final next = await WhatsNewScreen.gate(const DialogsScreen());
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => next),
        );
      } else {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const ProfileSetupScreen()),
        );
      }
    } catch (_) {
      if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const ProfileSetupScreen()),
        );
      }
    }
  }

  Future<void> _logout() async {
    await Supabase.instance.client.auth.signOut();
    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const AuthScreen()),
            (route) => false,
      );
    }
  }

  Future<void> _launchUrl(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  void _triggerDecryptEffect() async {
    setState(() {
      _isGlitching = true;
      _isDecrypted = true;
    });
    for (int i = 0; i < 5; i++) {
      await Future.delayed(const Duration(milliseconds: 50));
      if (mounted) setState(() => _isGlitching = !_isGlitching);
    }
    if (mounted) setState(() => _isGlitching = false);
  }

  String _formatDuration(Duration d) {
    if (d.isNegative || d == Duration.zero) {
      return "До релиза: 0 дн. 00:00:00.000";
    }
    final days = d.inDays;
    if (!_isDecrypted) return "До релиза: $days дн.";
    final hours = (d.inHours % 24).toString().padLeft(2, '0');
    final minutes = (d.inMinutes % 60).toString().padLeft(2, '0');
    final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
    final millis = (d.inMilliseconds % 1000).toString().padLeft(3, '0');
    return "До релиза: $days дн. $hours:$minutes:$seconds.$millis";
  }

  @override
  Widget build(BuildContext context) {
    final isZero = _remaining <= Duration.zero;

    return Scaffold(
      backgroundColor: AtherColors.background,
      appBar: AppBar(
        backgroundColor: _C.surface,
        elevation: 0,
        title: const Text(
          '// РЕГИСТРАЦИЯ ЗАКРЫТА',
          style: TextStyle(
            color: _C.primary,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.2,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout, color: _C.red),
            tooltip: 'Выйти',
            onPressed: _logout,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 24.0, vertical: 12.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        height: 280,
                        constraints: const BoxConstraints(maxWidth: 380),
                        margin: const EdgeInsets.only(bottom: 10),
                        child: Image.asset(
                          'assets/icon/september_plug.png',
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const Center(
                            child: Text(
                              '// ОШИБКА ЗАГРУЗКИ\nassets/icon/september_plug.png',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: _C.red, fontSize: 12),
                            ),
                          ),
                        ),
                      ),
                      const Text(
                        '11 Сентября',
                        style: TextStyle(
                          color: _C.text,
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 2.0,
                        ),
                      ),
                      const SizedBox(height: 24),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 100),
                        constraints: const BoxConstraints(maxWidth: 380),
                        padding: const EdgeInsets.symmetric(
                            vertical: 16, horizontal: 20),
                        decoration: BoxDecoration(
                          color: _isGlitching ? Colors.white : _C.surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _isGlitching
                                ? _C.red
                                : _C.primary.withValues(alpha: 0.25),
                            width: _isGlitching ? 2 : 1,
                          ),
                          boxShadow: [
                            if (_isDecrypted && !_isGlitching)
                              BoxShadow(
                                color: _C.primary.withValues(alpha: 0.10),
                                blurRadius: 18,
                                spreadRadius: 1,
                              ),
                          ],
                        ),
                        child: Center(
                          child: Text(
                            _formatDuration(_remaining),
                            style: TextStyle(
                              color: _isGlitching ? Colors.black : _C.text,
                              fontSize: _isDecrypted ? 15 : 17,
                              fontWeight: FontWeight.w600,
                              fontFamily: 'monospace',
                              letterSpacing: 1.0,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (!isZero && !_isDecrypted)
                        SizedBox(
                          width: 380,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _C.primary,
                              foregroundColor: Colors.black,
                              padding:
                              const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                              elevation: 0,
                            ),
                            onPressed: _triggerDecryptEffect,
                            child: const Text(
                              '// РАСШИФРОВАТЬ',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                                letterSpacing: 1.1,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _C.textDim,
                        side: BorderSide(color: _C.primary.withValues(alpha: 0.25)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: () => _launchUrl(
                          'https://ilito12.github.io/ather-landing/go/tg-dev'),
                      child: const Text('ТГК Разработчика',
                          style: TextStyle(fontSize: 12)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _C.textDim,
                        side: BorderSide(color: _C.primary.withValues(alpha: 0.25)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: () => _launchUrl(
                          'https://ilito12.github.io/ather-landing/go/tg-project'),
                      child: const Text('ТГК Проекта',
                          style: TextStyle(fontSize: 12)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
//  2. TYPEWRITER TEXT
// ═══════════════════════════════════════════════════════════════════════════
class TypewriterText extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final Duration duration;

  const TypewriterText({
    super.key,
    required this.text,
    this.style,
    this.duration = const Duration(milliseconds: 35),
  });

  @override
  State<TypewriterText> createState() => _TypewriterTextState();
}

class _TypewriterTextState extends State<TypewriterText> {
  String _displayedText = '';
  int _currentIndex = 0;
  bool _isFinished = false;

  @override
  void initState() {
    super.initState();
    _startTypewriter();
  }

  void _startTypewriter() {
    Future.delayed(widget.duration, () {
      if (!mounted) return;
      if (_currentIndex < widget.text.length) {
        setState(() {
          _displayedText += widget.text[_currentIndex];
          _currentIndex++;
        });
        _startTypewriter();
      } else {
        setState(() => _isFinished = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      _displayedText + (_isFinished ? '' : '▌'),
      style: widget.style,
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
//  3. ФОН — приглушённый grid + мягкий scan-line
// ═══════════════════════════════════════════════════════════════════════════
class _CyberBackground extends StatelessWidget {
  final Animation<double> scan;
  const _CyberBackground({required this.scan});

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: RadialGradient(
                center: Alignment.center,
                radius: 1.4,
                colors: [
                  Color(0xFF071410),
                  Color(0xFF020504),
                ],
              ),
            ),
          ),
          CustomPaint(painter: _GridPainter()),
          AnimatedBuilder(
            animation: scan,
            builder: (_, __) => CustomPaint(
              painter: _ScanLinePainter(progress: scan.value),
            ),
          ),
        ],
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = _C.primary.withValues(alpha: 0.025)
      ..strokeWidth = 1;
    const step = 52.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
    final dot = Paint()..color = _C.primary.withValues(alpha: 0.08);
    for (double x = step; x < size.width; x += step * 6) {
      for (double y = step; y < size.height; y += step * 6) {
        canvas.drawCircle(Offset(x, y), 1.0, dot);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _ScanLinePainter extends CustomPainter {
  final double progress;
  _ScanLinePainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height * progress;
    final glow = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          _C.primary.withValues(alpha: 0.0),
          _C.primary.withValues(alpha: 0.045),
          _C.primary.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, y - 70, size.width, 140));
    canvas.drawRect(Rect.fromLTWH(0, y - 70, size.width, 140), glow);
    final line = Paint()
      ..color = _C.primary.withValues(alpha: 0.10)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
  }

  @override
  bool shouldRepaint(covariant _ScanLinePainter old) =>
      old.progress != progress;
}

// ═══════════════════════════════════════════════════════════════════════════
//  4. BOOT-ОВЕРЛЕЙ (первый запуск)
// ═══════════════════════════════════════════════════════════════════════════
class _BootScreen extends StatefulWidget {
  final VoidCallback onComplete;
  const _BootScreen({required this.onComplete});

  @override
  State<_BootScreen> createState() => _BootScreenState();
}

class _BootScreenState extends State<_BootScreen> {
  static const List<String> _lines = [
    '[SYS ] ATHER MESSENGER :: v3.0.0',
    '[BOOT] INITIALIZING KERNEL...',
    '[CRYPTO] AES-256/GCM :: ARMED',
    '[NET ] SUPABASE HANDSHAKE :: OK',
    '[SEC ] SESSION GUARD :: ONLINE',
    '[E2EE] KEY EXCHANGE :: VERIFIED',
    '[UI  ] LOADING AUTH MODULE...',
    '',
    '>> SYSTEM READY.',
  ];

  final List<String> _shown = [];
  int _li = 0;
  int _ci = 0;
  Timer? _t;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(milliseconds: 22), _tick);
  }

  void _tick(Timer t) {
    if (_li >= _lines.length) {
      t.cancel();
      setState(() => _done = true);
      Future.delayed(const Duration(milliseconds: 500), () {
        if (mounted) widget.onComplete();
      });
      return;
    }
    final line = _lines[_li];
    if (_ci < line.length) {
      setState(() => _ci++);
    } else {
      setState(() {
        _shown.add(line);
        _li++;
        _ci = 0;
      });
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _C.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(22.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                      color: _C.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'ATHER://BOOT',
                    style: TextStyle(
                      color: _C.primary,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 2,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final l in _shown)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Text(
                            l,
                            style: TextStyle(
                              color: _C.primary.withValues(alpha: 0.68),
                              fontFamily: 'monospace',
                              fontSize: 12.5,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      if (_li < _lines.length)
                        Text(
                          _lines[_li].substring(0, _ci) + (_done ? '' : '▌'),
                          style: TextStyle(
                            color: _C.primary.withValues(alpha: 0.68),
                            fontFamily: 'monospace',
                            fontSize: 12.5,
                            letterSpacing: 0.5,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Container(
                height: 2,
                width: double.infinity,
                color: _C.primaryFaint,
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: (_li / _lines.length).clamp(0.0, 1.0),
                  child: Container(color: _C.primary.withValues(alpha: 0.6)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
//  5. AUTH SCREEN
// ═══════════════════════════════════════════════════════════════════════════
class AuthScreen extends StatefulWidget {
  /// SYS//: email из экрана выбора аккаунта — подставляется в форму,
  /// пароль пользователь вводит сам.
  final String? initialEmail;

  const AuthScreen({super.key, this.initialEmail});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen>
    with TickerProviderStateMixin {
  bool _isRussian = true;
  bool _isLogin = true;
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _usernameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _fullNameController = TextEditingController();
  final _twoFAController = TextEditingController();
  bool _isLoading = false;

  // ✅ Anti-bruteforce state
  bool _isBlocked = false;
  String? _blockMessage;

  // ✅ 2FA state
  bool _show2FAField = false;
  String? _savedFingerprint;
  String? _savedDeviceName;
  String? _savedDeviceType;

  int _secretTapCount = 0;

  Timer? _authTimer;
  Duration _timeRemaining = Duration.zero;

  SupabaseClient get _supabase => Supabase.instance.client;

  late final AnimationController _scanCtrl;
  late final AnimationController _glowCtrl;
  late final AnimationController _cursorCtrl;

  bool _showBoot = false;

  /// SYS//: сохранённые аккаунты для быстрого входа (email / google).
  List<Map<String, dynamic>> _savedAccounts = [];

  /// URL проекта берём из Env, чтобы не плодить копии (DeepLink-фоллбэк).
  static String get _fallbackSupabaseUrl => Env.supabaseUrl;

  @override
  void initState() {
    super.initState();

    _scanCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    )..repeat();

    _glowCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat(reverse: true);

    _cursorCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    )..repeat(reverse: true);

    _checkBoot();
    _loadSavedAccounts();
    if ((widget.initialEmail ?? '').isNotEmpty) {
      _emailController.text = widget.initialEmail!;
      _isLogin = true;
    }
    _updateAuthTimer();
    _authTimer =
        Timer.periodic(const Duration(seconds: 1), (_) => _updateAuthTimer());
  }

  Future<void> _checkBoot() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final seen = prefs.getBool('auth_boot_seen_v1') ?? false;
      if (!seen && mounted) {
        setState(() => _showBoot = true);
        await prefs.setBool('auth_boot_seen_v1', true);
      }
    } catch (_) {}
  }

  Future<void> _loadSavedAccounts() async {
    try {
      final manager = AccountManager();
      await manager.init();
      if (!mounted) return;
      setState(() => _savedAccounts = List<Map<String, dynamic>>.from(manager.accounts));
    } catch (e) {
      debugPrint('SYS// AUTH: saved accounts error: $e');
    }
  }

  /// Email → только подставляем адрес (пароль обязателен).
  /// Google → сначала пробуем тихий вход по сохранённой сессии
  /// (`signInSilently`), если токен истёк — открываем OAuth-окно.
  Future<void> _pickSavedAccount(Map<String, dynamic> account) async {
    final email = account['email']?.toString() ?? '';
    final provider = account['auth_provider']?.toString() ?? 'email';
    if (provider == 'google') {
      final userId = account['id']?.toString() ?? '';
      setState(() => _isLoading = true);
      final ok = await AccountManager().signInSilently(userId);
      if (!mounted) return;
      setState(() => _isLoading = false);

      final user = _supabase.auth.currentUser;
      if (ok && user != null) {
        _showSnackBar(
          _isRussian ? 'Вход без пароля: $email' : 'Signed in silently: $email',
          _C.primary,
        );
        await _handlePostAuthRouting(user);
        return;
      }
      // Токен недействителен — штатное модальное окно Google.
      await _signInWithGoogle();
      return;
    }
    setState(() {
      _isLogin = true;
      _emailController.text = email;
      _passwordController.clear();
    });
    _showSnackBar(
      _isRussian ? 'Введите пароль для $email' : 'Enter password for $email',
      _C.primary,
    );
  }

  @override
  void dispose() {
    _scanCtrl.dispose();
    _glowCtrl.dispose();
    _cursorCtrl.dispose();
    _authTimer?.cancel();
    _emailController.dispose();
    _passwordController.dispose();
    _usernameController.dispose();
    _phoneController.dispose();
    _fullNameController.dispose();
    _twoFAController.dispose(); // ✅
    super.dispose();
  }

  void _updateAuthTimer() {
    final now = DateTime.now();
    if (now.isBefore(betaCutoffDate)) {
      if (mounted) {
        setState(() => _timeRemaining = betaCutoffDate.difference(now));
      }
    } else {
      if (_timeRemaining != Duration.zero && mounted) {
        setState(() => _timeRemaining = Duration.zero);
      }
    }
  }

  String _normalizePhone(String input) =>
      input.replaceAll(RegExp(r'\D'), '');

  bool _isValidEmail(String email) =>
      RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$').hasMatch(email);

  String _normalizeBaseUrl(String raw) {
    var base = raw.trim();
    if (base.isEmpty) {
      debugPrint('SYS// WARN: Env.supabaseUrl пуст → использую fallback');
      base = _fallbackSupabaseUrl;
    }
    if (!base.startsWith('http://') && !base.startsWith('https://')) {
      base = 'https://$base';
    }
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    return base;
  }

  Future<void> _handlePostAuthRouting(User user) async {
    // SYS//: забаненный пользователь не должен попасть в чаты даже на миг.
    final ban = await BanService.currentBan(userId: user.id);
    if (ban != null) {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => BanScreen(info: ban)),
      );
      return;
    }

    try {
      final profileCheck = await _supabase
          .from('profiles')
          .select('username, phone, phone_number')
          .eq('id', user.id)
          .maybeSingle();

      final hasUsername = profileCheck != null &&
          profileCheck['username'] != null &&
          profileCheck['username'].toString().trim().isNotEmpty;
      final hasPhone = profileCheck != null &&
          ((profileCheck['phone'] != null &&
              profileCheck['phone'].toString().trim().isNotEmpty) ||
              (profileCheck['phone_number'] != null &&
                  profileCheck['phone_number'].toString().trim().isNotEmpty));

      if (!mounted) return;
      if (hasUsername && hasPhone) {
        final next = await WhatsNewScreen.gate(const DialogsScreen());
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => next),
        );
      } else {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const ProfileSetupScreen()),
        );
      }
    } catch (e) {
      // SYS//: сеть отвалилась сразу после логина — не оставляем пустой экран.
      debugPrint('SYS// POST-AUTH: routing failed: $e');
      if (!mounted) return;
      _showSnackBar(
        _isRussian
            ? 'Профиль не загрузился, открываем чаты'
            : 'Profile failed to load, opening chats',
        _C.amber,
      );
      final next = await WhatsNewScreen.gate(const DialogsScreen());
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => next),
      );
    }
  }

  /// Отправляет событие в login-guard (успех/ошибка).
  /// Не блокирует UI, ошибки глотаем — если функция недоступна, вход продолжается.
  Future<Map<String, dynamic>> _callLoginGuard({
    required String email,
    required bool success,
  }) async {
    try {
      final res = await _supabase.functions.invoke('login-guard', body: {
        'email': email,
        'success': success,
      });
      return asMap(res.data) ?? {};
    } catch (e) {
      debugPrint('SYS// login-guard error: ${errorOf(e)}');
    }
    return {};
  }

  /// SYS//: человеческие тексты ошибок Supabase вместо английских кодов.
  String _authErrorMessage(String raw) {
    final m = raw.toLowerCase();
    String pick(String ru, String en) => _isRussian ? ru : en;

    if (m.contains('invalid login credentials') ||
        m.contains('invalid password')) {
      return pick('Неверный email или пароль', 'Invalid email or password');
    }
    if (m.contains('user already registered') ||
        m.contains('already registered')) {
      return pick('Пользователь с таким email уже существует',
          'User already registered');
    }
    if (m.contains('email not confirmed')) {
      return pick('Подтвердите email — письмо отправлено на вашу почту',
          'Confirm your email first');
    }
    if (m.contains('rate limit') ||
        m.contains('too many requests') ||
        m.contains('over_email_send_rate_limit')) {
      return pick('Слишком много попыток. Подождите минуту.',
          'Too many attempts. Wait a minute.');
    }
    if (m.contains('password should be at least')) {
      return pick('Пароль слишком короткий (минимум 6 символов)',
          'Password is too short (min 6 chars)');
    }
    if (m.contains('unable to validate email') ||
        m.contains('invalid email')) {
      return pick('Некорректный email', 'Invalid email');
    }
    if (m.contains('signup is disabled') ||
        m.contains('signups not allowed')) {
      return pick('Регистрация временно закрыта', 'Sign-ups are disabled');
    }
    if (m.contains('network') ||
        m.contains('socket') ||
        m.contains('failed host lookup') ||
        m.contains('connection')) {
      return pick('Нет соединения с сервером. Проверьте интернет/VPN.',
          'No connection to server. Check your internet/VPN.');
    }
    if (m.contains('user not found')) {
      return pick('Аккаунт не найден', 'Account not found');
    }
    return pick('Ошибка входа: $raw', 'Sign-in error: $raw');
  }

  Future<void> _authenticate() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();
    final username =
    _usernameController.text.trim().replaceAll('@', '').toLowerCase();
    final phoneRaw = _phoneController.text.trim();
    final phoneClean = _normalizePhone(phoneRaw);
    final fullName = _fullNameController.text.trim();

    // ── 0. Если уже показываем 2FA-поле — прыгаем в _verify2FACode
    if (_show2FAField) {
      return _verify2FACode();
    }

    // ── 1. Валидация
    if (email.isEmpty || password.isEmpty) {
      _showSnackBar(
        _isRussian ? 'Заполните Email и Пароль' : 'Enter Email and Password',
        _C.amber,
      );
      return;
    }
    if (!_isValidEmail(email)) {
      _showSnackBar(
        _isRussian ? 'Введите корректный Email' : 'Enter a valid Email',
        _C.amber,
      );
      return;
    }
    if (password.length < 6) {
      _showSnackBar(
        _isRussian
            ? 'Пароль должен быть от 6 символов'
            : 'Password must be at least 6 chars',
        _C.amber,
      );
      return;
    }
    if (!_isLogin) {
      if (username.isEmpty || phoneClean.isEmpty) {
        _showSnackBar(
          _isRussian
              ? 'Заполните юзернейм и телефон'
              : 'Fill in username and phone',
          _C.amber,
        );
        return;
      }
      if (username.length < 3 || username.length > 20) {
        _showSnackBar(
          _isRussian
              ? 'Юзернейм должен быть от 3 до 20 символов'
              : 'Username length must be 3-20 chars',
          _C.amber,
        );
        return;
      }
      if (!RegExp(r'^[a-zA-Z0-9_]+$').hasMatch(username)) {
        _showSnackBar(
          _isRussian
              ? 'Юзернейм: только латиница, цифры и _'
              : 'Username: only letters, numbers, _',
          _C.amber,
        );
        return;
      }
      if (!phoneClean.startsWith('7') && !phoneClean.startsWith('8')) {
        _showSnackBar(
          _isRussian
              ? 'Номер телефона должен начинаться с 7 или 8'
              : 'Phone must start with 7 or 8',
          _C.amber,
        );
        return;
      }
      if (phoneClean.length < 10 || phoneClean.length > 11) {
        _showSnackBar(
          _isRussian
              ? 'Некорректная длина номера телефона'
              : 'Invalid phone number length',
          _C.amber,
        );
        return;
      }
    }

    // SYS//: мультиаккаунт — один email/телефон = одна запись.
    if (!_isLogin) {
      await AccountManager().init();
      final duplicate = AccountManager().validateNewAccount(
        email: email,
        phone: phoneClean,
      );
      if (duplicate != null) {
        _showSnackBar(duplicate, _C.red);
        return;
      }
    }

    // ── 2. Anti-bruteforce check (только при логине)
    if (_isLogin && !_isBlocked) {
      final guard = await _callLoginGuard(email: email, success: false);
      if (guard['blocked'] == true) {
        setState(() {
          _isBlocked = true;
          _blockMessage = guard['message']?.toString() ??
              (_isRussian
                  ? 'Слишком много попыток. Подождите 30 минут.'
                  : 'Too many attempts. Wait 30 minutes.');
        });
        _showSnackBar(_blockMessage!, _C.red);
        return;
      }
    }

    if (_isBlocked) {
      _showSnackBar(
        _blockMessage ??
            (_isRussian
                ? 'Аккаунт заблокирован. Подождите 30 минут.'
                : 'Account blocked. Wait 30 minutes.'),
        _C.red,
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      User? user;

      if (_isLogin) {
        final response = await _supabase.auth
            .signInWithPassword(email: email, password: password)
            .timeout(
          const Duration(seconds: 10),
          onTimeout: () => throw TimeoutException(
            _isRussian
                ? 'Сервер Supabase не отвечает.'
                : 'Supabase server timeout.',
          ),
        );
        user = response.user;
      } else {
        final response = await _supabase.auth
            .signUp(
          email: email,
          password: password,
          data: {
            'username': username,
            'phone': phoneClean,
            'full_name': fullName,
          },
        )
            .timeout(
          const Duration(seconds: 10),
          onTimeout: () => throw TimeoutException(
            _isRussian
                ? 'Сервер Supabase не отвечает.'
                : 'Supabase server timeout.',
          ),
        );
        user = response.user;

        if (user != null && response.session == null) {
          if (mounted) {
            _showSnackBar(
              _isRussian
                  ? 'Регистрация успешна! Проверьте почту.'
                  : 'Registration successful! Check your email.',
              _C.primary,
            );
            setState(() => _isLogin = true);
          }
          return;
        }
      }

      if (user != null) {
        // ── 3. Device verify (только логин; регистрация сразу доверенная)
        if (_isLogin && !_show2FAField) {
          try {
            final fp = await SecurityService.getDeviceFingerprint();
            final name = await SecurityService.getDeviceName();
            final type = SecurityService.getDeviceType();

            final devRes = await _supabase.functions.invoke(
              'device-verify',
              body: {
                'fingerprint': fp,
                'device_name': name,
                'device_type': type,
              },
            );

            final devData = asMap(devRes.data) ?? const <String, dynamic>{};
            final status = devData['status']?.toString();
            if (status == 'verification_required') {
              setState(() {
                _show2FAField = true;
                _savedFingerprint = fp;
                _savedDeviceName = name;
                _savedDeviceType = type;
                _isLoading = false;
              });
              final debugCode = devData['debug_code'];
              _showSnackBar(
                debugCode != null
                    ? 'Новое устройство! Код (тест): $debugCode'
                    : 'Новое устройство. Введите код из письма.',
                _C.primary,
              );
              return;
            }
          } catch (e) {
            // Если device-verify упал — пропускаем (fail-open для UX).
            // В проде можно сделать fail-closed, но это ломает вход при недоступности Edge Functions.
            debugPrint('SYS// device-verify error (skipped): $e');
          }
        }

        // Регистрация: создаём профиль
        if (!_isLogin) {
          await _supabase.from('profiles').upsert({
            'id': user.id,
            'username': username,
            'phone_number': phoneClean,
            'phone': phoneClean,
            if (fullName.isNotEmpty) 'full_name': fullName,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          }).timeout(const Duration(seconds: 10));

          // Новое устройство после регистрации — доверяем сразу
          try {
            final fp = await SecurityService.getDeviceFingerprint();
            final name = await SecurityService.getDeviceName();
            final type = SecurityService.getDeviceType();
            await _supabase.from('user_devices').upsert({
              'user_id': user.id,
              'fingerprint': fp,
              'device_name': name,
              'device_type': type,
              'is_trusted': true,
              'last_seen_at': DateTime.now().toUtc().toIso8601String(),
            }, onConflict: 'user_id,fingerprint');
          } catch (e) {
            debugPrint('SYS// device trust on signup skipped: $e');
          }
        }

        // Успешный логин → сбрасываем счётчик попыток
        if (_isLogin) {
          await _callLoginGuard(email: email, success: true);
        }

        // SYS//: сохраняем аккаунт (email + провайдер) сразу, ещё до чатов.
        try {
          await AccountManager().saveCurrentSession();
        } catch (e) {
          debugPrint('SYS// AUTH: save account failed: $e');
        }

        try {
          await NotificationService.saveFCMToken()
              .timeout(const Duration(seconds: 5));
        } catch (e) {
          debugPrint('FCM Token Save Skipped/Failed: $e');
        }
        if (mounted) {
          await _handlePostAuthRouting(user);
        }
      }
    } on TimeoutException {
      if (mounted) {
        _showSnackBar(
          _isRussian
              ? 'Сервер не отвечает. Проверьте интернет/VPN и попробуйте снова.'
              : 'Server is not responding. Check your connection and try again.',
          _C.amber,
        );
      }
    } on SocketException {
      if (mounted) {
        _showSnackBar(
          _isRussian ? 'Нет соединения с интернетом' : 'No internet connection',
          _C.red,
        );
      }
    } on AuthException catch (e) {
      if (mounted) {
        _showSnackBar(_authErrorMessage(e.message), _C.red);
      }
      // Логируем неудачу в guard
      if (_isLogin) {
        await _callLoginGuard(email: email, success: false);
      }
    } catch (e) {
      if (mounted) {
        _showSnackBar(
          _isRussian
              ? 'Не удалось выполнить вход: ${errorOf(e)}'
              : 'Sign-in failed: ${errorOf(e)}',
          _C.red,
        );
      }
    } finally {
      if (mounted && !_show2FAField) setState(() => _isLoading = false);
    }
  }

  /// Проверка 6-значного кода из письма для нового устройства.
  Future<void> _verify2FACode() async {
    final code = _twoFAController.text.trim();
    if (code.length != 6) {
      _showSnackBar(
        _isRussian ? 'Введите 6 цифр' : 'Enter 6 digits',
        _C.amber,
      );
      return;
    }
    if (_savedFingerprint == null) {
      _showSnackBar('Session lost, retry login', _C.red);
      setState(() => _show2FAField = false);
      return;
    }

    setState(() => _isLoading = true);
    try {
      final res = await _supabase
          .from('device_verifications')
          .select('id, expires_at')
          .eq('fingerprint', _savedFingerprint!)
          .eq('code', code)
          .gte('expires_at', DateTime.now().toUtc().toIso8601String())
          .maybeSingle();

      if (res == null) {
        _showSnackBar(
          _isRussian ? 'Неверный или истёкший код' : 'Invalid or expired code',
          _C.red,
        );
        return;
      }

      final uid = _supabase.auth.currentUser?.id;
      if (uid == null) {
        _showSnackBar('Auth lost', _C.red);
        return;
      }

      // Доверяем устройство
      await _supabase.from('user_devices').upsert({
        'user_id': uid,
        'fingerprint': _savedFingerprint,
        'device_name': _savedDeviceName,
        'device_type': _savedDeviceType,
        'is_trusted': true,
        'last_seen_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'user_id,fingerprint');

      // Удаляем использованный код
      await _supabase.from('device_verifications').delete().eq('id', res['id']);

      _showSnackBar(
        _isRussian ? 'Устройство подтверждено!' : 'Device verified!',
        _C.primary,
      );

      setState(() => _show2FAField = false);
      if (mounted) {
        await _handlePostAuthRouting(_supabase.auth.currentUser!);
      }
    } catch (e) {
      _showSnackBar('Error: $e', _C.red);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    setState(() => _isLoading = true);
    try {
      final response = await _supabase.auth.getOAuthSignInUrl(
        provider: OAuthProvider.google,
        redirectTo: kOAuthRedirect,
      );

      final rawUrl = response.url;
      final base = _normalizeBaseUrl(Env.supabaseUrl);

      String absoluteUrl;
      if (rawUrl.startsWith('http://') || rawUrl.startsWith('https://')) {
        absoluteUrl = rawUrl;
      } else if (rawUrl.startsWith('/')) {
        absoluteUrl = '$base$rawUrl';
      } else {
        absoluteUrl = '$base/$rawUrl';
      }

      final uri = Uri.parse(absoluteUrl);
      if (uri.scheme != 'https' && uri.scheme != 'http') {
        throw 'Некорректный URL авторизации (scheme=${uri.scheme})';
      }
      if (uri.host.isEmpty) {
        throw 'Некорректный URL авторизации (host пуст)';
      }

      if (!mounted) return;
      setState(() => _isLoading = false);

      // SYS//: модальное окно вместо ухода в системный браузер.
      final ok = await GoogleSignInSheet.show(
        context,
        authUrl: absoluteUrl,
        primary: _C.primary,
        surface: const Color(0xFF0D1612),
      );

      if (!mounted) return;
      if (!ok) {
        _showSnackBar(
          _isRussian ? 'Вход отменён' : 'Sign in cancelled',
          _C.textDim,
        );
        return;
      }

      // Ждём, пока Supabase установит сессию после обмена code.
      for (var i = 0; i < 20; i++) {
        if (_supabase.auth.currentSession != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }

      if (!mounted) return;
      if (_supabase.auth.currentSession != null) {
        // SYS//: сохраняем Google-аккаунт сразу после OAuth, чтобы
        // следующий вход был тихим (без окна).
        await AccountManager().saveCurrentSession();
        final user = _supabase.auth.currentUser;
        if (!mounted) return;
        if (user != null) {
          await _handlePostAuthRouting(user);
        } else {
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (_) => const DialogsScreen()),
            (route) => false,
          );
        }
      } else {
        _showSnackBar(
          _isRussian ? 'Не удалось войти через Google' : 'Google sign-in failed',
          _C.red,
        );
      }
    } catch (e) {
      debugPrint('SYS// OAuth Error: $e');
      if (mounted) {
        _showSnackBar(
          _isRussian
              ? 'Не удалось войти через Google. Попробуйте ещё раз.'
              : 'Google sign-in failed. Please try again.',
          _C.red,
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _handleTitleTap() {
    final isTimerActive = DateTime.now().isBefore(betaCutoffDate);
    if (!isTimerActive) return;
    setState(() => _secretTapCount++);
    if (_secretTapCount >= 3) {
      _secretTapCount = 0;
      _showSnackBar(
        _isRussian
            ? 'Секретный доступ активирован!'
            : 'Secret access activated!',
        _C.primary,
      );
      _signInWithGoogle();
    }
  }

  void _navigateToPlug() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const BetaPlugScreen()),
    );
  }

  void _toggleAuthMode() {
    setState(() {
      _isLogin = !_isLogin;
      _show2FAField = false;
      _twoFAController.clear();
    });
  }

  void _showSnackBar(String message, Color bg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(
            color: Colors.black,
            fontSize: 12,
            fontFamily: 'monospace',
          ),
        ),
        backgroundColor: bg,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// SYS//: список сохранённых аккаунтов над формой входа.
  Widget _buildSavedAccounts() {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: _C.deep.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _C.primary.withValues(alpha: 0.16)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 8),
            child: Text(
              _isRussian ? '// СОХРАНЁННЫЕ АККАУНТЫ' : '// SAVED ACCOUNTS',
              style: TextStyle(
                color: _C.textDim,
                fontFamily: 'monospace',
                fontSize: 10,
                letterSpacing: 1.1,
              ),
            ),
          ),
          ..._savedAccounts.map((account) {
            final email = account['email']?.toString() ?? '';
            final username = account['username']?.toString();
            final isGoogle = (account['auth_provider']?.toString() ?? '') == 'google';
            final avatar = account['avatar_url']?.toString();
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => _pickSavedAccount(account),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                  decoration: BoxDecoration(
                    color: _C.surface,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: _C.primary.withValues(alpha: 0.10)),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 14,
                        backgroundColor: _C.primaryFaint,
                        backgroundImage: (avatar != null && avatar.isNotEmpty)
                            ? NetworkImage(avatar)
                            : null,
                        child: (avatar == null || avatar.isEmpty)
                            ? Icon(
                                isGoogle ? Icons.g_mobiledata : Icons.person_outline,
                                size: 18,
                                color: _C.primary,
                              )
                            : null,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              email,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _C.text,
                                fontFamily: 'monospace',
                                fontSize: 12,
                              ),
                            ),
                            if (username != null && username.isNotEmpty)
                              Text(
                                '@$username',
                                style: TextStyle(
                                  color: _C.textDim,
                                  fontFamily: 'monospace',
                                  fontSize: 10,
                                ),
                              ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: _C.primaryFaint,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          isGoogle ? 'GOOGLE' : 'EMAIL',
                          style: TextStyle(
                            color: _C.primary,
                            fontFamily: 'monospace',
                            fontSize: 9,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_showBoot) {
      return _BootScreen(
        onComplete: () {
          if (mounted) setState(() => _showBoot = false);
        },
      );
    }

    final isTimerActive = DateTime.now().isBefore(betaCutoffDate);
    final days = _timeRemaining.inDays;
    final hours = (_timeRemaining.inHours % 24).toString().padLeft(2, '0');
    final minutes =
    (_timeRemaining.inMinutes % 60).toString().padLeft(2, '0');
    final seconds =
    (_timeRemaining.inSeconds % 60).toString().padLeft(2, '0');
    final timerText = '$daysд $hours:$minutes:$seconds';

    return Scaffold(
      backgroundColor: _C.bg,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _handleTitleTap,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedBuilder(
                animation: _cursorCtrl,
                builder: (_, __) => Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: _C.primary
                        .withValues(alpha: 0.35 + 0.45 * _cursorCtrl.value),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                _isRussian
                    ? (_isLogin ? 'SYS://АВТОРИЗАЦИЯ' : 'SYS://РЕГИСТРАЦИЯ')
                    : (_isLogin
                    ? 'SYS://AUTHORIZATION'
                    : 'SYS://REGISTRATION'),
                style: const TextStyle(
                  color: _C.primary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.4,
                  fontFamily: 'monospace',
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: _C.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(color: _C.primaryDim),
                ),
                child: const Text(
                  'BETA 3.0',
                  style: TextStyle(
                    color: _C.primary,
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(
              _isRussian ? Icons.language : Icons.translate,
              color: _C.primary.withValues(alpha: 0.85),
              size: 20,
            ),
            onPressed: () => setState(() => _isRussian = !_isRussian),
          ),
        ],
      ),
      body: Stack(
        children: [
          _CyberBackground(scan: _scanCtrl),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 50, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // ─── HEADER ───
                    AnimatedBuilder(
                      animation: _glowCtrl,
                      builder: (_, __) => Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 7),
                        decoration: BoxDecoration(
                          color: _C.deep,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: _C.primary.withValues(alpha:
                            0.10 + 0.10 * _glowCtrl.value,
                            ),
                          ),
                        ),
                        child: Text(
                          '> SECURE_CHANNEL :: ESTABLISHED',
                          style: TextStyle(
                            color: _C.primary.withValues(alpha: 0.8),
                            fontFamily: 'monospace',
                            fontSize: 10.5,
                            letterSpacing: 1.4,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),

                    // ─── MAIN CARD ───
                    AnimatedBuilder(
                      animation: _glowCtrl,
                      builder: (_, child) => Container(
                        constraints: const BoxConstraints(maxWidth: 440),
                        padding: const EdgeInsets.all(22),
                        decoration: BoxDecoration(
                          color: _C.surface.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: _C.primary.withValues(alpha:
                            0.14 + 0.10 * _glowCtrl.value,
                            ),
                            width: 1.2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: _C.primary.withValues(alpha:
                              0.04 + 0.05 * _glowCtrl.value,
                              ),
                              blurRadius: 26,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                        child: child,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TypewriterText(
                            key: ValueKey('${_isLogin}_$_show2FAField'),
                            text: _show2FAField
                                ? (_isRussian
                                ? '// Новое устройство. Введите код:'
                                : '// New device. Enter code:')
                                : (_isRussian
                                ? (_isLogin
                                ? '// Введите учетные данные для доступа:'
                                : '// Создайте аккаунт и укажите данные:')
                                : (_isLogin
                                ? '// Enter credentials for access:'
                                : '// Create an account and enter details:')),
                            style: TextStyle(
                              color: _C.textDim,
                              fontSize: 12,
                              height: 1.5,
                              fontFamily: 'monospace',
                              letterSpacing: 0.5,
                            ),
                          ),
                          const SizedBox(height: 20),

                          if (_show2FAField) ...[
                            _buildCyberTextField(
                              controller: _twoFAController,
                              label: _isRussian
                                  ? 'КОД ИЗ ПИСЬМА (6 ЦИФР)'
                                  : 'CODE FROM EMAIL (6 DIGITS)',
                              icon: Icons.security,
                              type: TextInputType.number,
                              hint: '123456',
                            ),
                            const SizedBox(height: 20),
                            _buildPrimaryButton(
                              label: _isRussian
                                  ? 'ПОДТВЕРДИТЬ КОД'
                                  : 'CONFIRM CODE',
                              onPressed: _isLoading ? null : _verify2FACode,
                            ),
                            const SizedBox(height: 6),
                            TextButton(
                              onPressed: () => setState(() {
                                _show2FAField = false;
                                _twoFAController.clear();
                                _savedFingerprint = null;
                              }),
                              child: Text(
                                _isRussian
                                    ? '> Назад'
                                    : '> Back',
                                style: TextStyle(
                                  color: _C.primary.withValues(alpha: 0.72),
                                  fontFamily: 'monospace',
                                  fontSize: 11.5,
                                ),
                              ),
                            ),
                          ] else ...[
                            if (_isLogin && _savedAccounts.isNotEmpty) ...[
                              _buildSavedAccounts(),
                              const SizedBox(height: 14),
                            ],
                            _buildCyberTextField(
                              controller: _emailController,
                              label: 'EMAIL',
                              icon: Icons.alternate_email,
                              type: TextInputType.emailAddress,
                            ),
                            const SizedBox(height: 12),
                            _buildCyberTextField(
                              controller: _passwordController,
                              label: _isRussian ? 'ПАРОЛЬ' : 'PASSWORD',
                              icon: Icons.lock_outline,
                              obscure: true,
                            ),
                            if (!_isLogin) ...[
                              const SizedBox(height: 12),
                              _buildCyberTextField(
                                controller: _usernameController,
                                label: _isRussian
                                    ? 'ЮЗЕРНЕЙМ *'
                                    : 'USERNAME *',
                                icon: Icons.tag,
                                prefixText: '@',
                              ),
                              const SizedBox(height: 12),
                              _buildCyberTextField(
                                controller: _phoneController,
                                label: _isRussian
                                    ? 'ТЕЛЕФОН (7 / 8) *'
                                    : 'PHONE (7/8) *',
                                icon: Icons.phone_outlined,
                                type: TextInputType.phone,
                                hint: '79001234567',
                              ),
                              const SizedBox(height: 12),
                              _buildCyberTextField(
                                controller: _fullNameController,
                                label: _isRussian
                                    ? 'ИМЯ (НЕОБЯЗАТЕЛЬНО)'
                                    : 'FULL NAME (OPTIONAL)',
                                icon: Icons.badge_outlined,
                              ),
                            ],
                            if (_isBlocked) ...[
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: _C.red.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                      color: _C.red.withValues(alpha: 0.5)),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.lock,
                                        color: _C.red, size: 16),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        _blockMessage ??
                                            (_isRussian
                                                ? 'Аккаунт заблокирован. Подождите 30 минут.'
                                                : 'Account blocked. Wait 30 minutes.'),
                                        style: const TextStyle(
                                          color: _C.red,
                                          fontSize: 11,
                                          fontFamily: 'monospace',
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 20),
                            _buildPrimaryButton(
                              label: _isRussian
                                  ? (_isLogin
                                  ? 'ВОЙТИ В СИСТЕМУ'
                                  : 'СОЗДАТЬ АККАУНТ')
                                  : (_isLogin ? 'SIGN IN' : 'SIGN UP'),
                              onPressed: (_isLoading || _isBlocked)
                                  ? null
                                  : _authenticate,
                            ),
                            const SizedBox(height: 10),
                            _buildGoogleButton(
                              isTimerActive: isTimerActive,
                              timerText: timerText,
                              onPressed: isTimerActive
                                  ? _navigateToPlug
                                  : (_isLoading ? null : _signInWithGoogle),
                            ),
                            const SizedBox(height: 6),
                            TextButton(
                              onPressed: _toggleAuthMode,
                              child: Text(
                                _isRussian
                                    ? (_isLogin
                                    ? '> Нет аккаунта? Зарегистрироваться'
                                    : '> Уже есть аккаунт? Войти')
                                    : (_isLogin
                                    ? '> No account? Sign Up'
                                    : '> Already have an account? Sign In'),
                                style: TextStyle(
                                  color: _C.primary.withValues(alpha: 0.72),
                                  fontFamily: 'monospace',
                                  fontSize: 11.5,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                    const SizedBox(height: 16),
                    Text(
                      '// E2EE AES-256 · SUPABASE · FCM',
                      style: TextStyle(
                        color: _C.primary.withValues(alpha: 0.22),
                        fontFamily: 'monospace',
                        fontSize: 10,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCyberTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    bool obscure = false,
    TextInputType type = TextInputType.text,
    String? prefixText,
    String? hint,
  }) {
    return _CyberTextFieldWidget(
      controller: controller,
      label: label,
      icon: icon,
      obscure: obscure,
      type: type,
      prefixText: prefixText,
      hint: hint,
    );
  }

  Widget _buildPrimaryButton({
    required String label,
    required VoidCallback? onPressed,
  }) {
    final enabled = onPressed != null;
    return AnimatedBuilder(
      animation: _glowCtrl,
      builder: (_, __) => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          boxShadow: enabled
              ? [
            BoxShadow(
              color: _C.primary
                  .withValues(alpha: 0.10 + 0.08 * _glowCtrl.value),
              blurRadius: 18,
              spreadRadius: 0.5,
            ),
          ]
              : null,
        ),
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: _C.primary,
            foregroundColor: Colors.black,
            disabledBackgroundColor: _C.primary.withValues(alpha: 0.28),
            padding: const EdgeInsets.symmetric(vertical: 15),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            elevation: 0,
          ),
          onPressed: onPressed,
          child: _isLoading
              ? const SizedBox(
            height: 18,
            width: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Colors.black,
            ),
          )
              : Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text(
                '> ',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
              Text(
                label,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                  fontSize: 13.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGoogleButton({
    required bool isTimerActive,
    required String timerText,
    required VoidCallback? onPressed,
  }) {
    final color = isTimerActive ? _C.amber : _C.primary;
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color.withValues(alpha: 0.30)),
        padding: const EdgeInsets.symmetric(vertical: 13),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
      ),
      icon: Icon(
        isTimerActive ? Icons.timer_outlined : Icons.g_mobiledata,
        size: 20,
        color: color.withValues(alpha: 0.9),
      ),
      label: Text(
        isTimerActive
            ? (_isRussian
            ? '// ДОСТУП ЗАКРЫТ: $timerText'
            : '// LOCKED: $timerText')
            : (_isRussian ? '// ВХОД ЧЕРЕЗ GOOGLE' : '// GOOGLE SIGN IN'),
        style: TextStyle(
          fontWeight: FontWeight.w600,
          letterSpacing: 1.0,
          fontSize: 11,
          fontFamily: 'monospace',
          color: color.withValues(alpha: 0.9),
        ),
      ),
      onPressed: onPressed,
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
//  6. CYBER TEXTFIELD — приглушённый
// ═══════════════════════════════════════════════════════════════════════════
class _CyberTextFieldWidget extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final bool obscure;
  final TextInputType type;
  final String? prefixText;
  final String? hint;

  const _CyberTextFieldWidget({
    required this.controller,
    required this.label,
    required this.icon,
    this.obscure = false,
    this.type = TextInputType.text,
    this.prefixText,
    this.hint,
  });

  @override
  State<_CyberTextFieldWidget> createState() => _CyberTextFieldWidgetState();
}

class _CyberTextFieldWidgetState extends State<_CyberTextFieldWidget> {
  final FocusNode _focusNode = FocusNode();
  bool _isFocused = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(
            () => setState(() => _isFocused = _focusNode.hasFocus));
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        color: const Color(0xFF060D0A),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: _isFocused ? _C.primary : _C.primary.withValues(alpha: 0.14),
          width: _isFocused ? 1.2 : 1.0,
        ),
        boxShadow: _isFocused
            ? [
          BoxShadow(
            color: _C.primary.withValues(alpha: 0.10),
            blurRadius: 12,
            spreadRadius: 0.5,
          ),
        ]
            : [],
      ),
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 12, right: 4),
            child: Text(
              '>',
              style: TextStyle(
                color: _isFocused
                    ? _C.primary
                    : _C.primary.withValues(alpha: 0.30),
                fontFamily: 'monospace',
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
          ),
          Expanded(
            child: TextField(
              controller: widget.controller,
              focusNode: _focusNode,
              obscureText: widget.obscure,
              keyboardType: widget.type,
              style: const TextStyle(
                color: _C.text,
                fontFamily: 'monospace',
                fontSize: 13.5,
                letterSpacing: 0.4,
              ),
              decoration: InputDecoration(
                icon: Icon(
                  widget.icon,
                  color: _isFocused
                      ? _C.primary.withValues(alpha: 0.85)
                      : _C.primary.withValues(alpha: 0.25),
                  size: 16,
                ),
                prefixText: widget.prefixText,
                prefixStyle: TextStyle(
                  color: _C.primary.withValues(alpha: 0.7),
                  fontWeight: FontWeight.w600,
                  fontFamily: 'monospace',
                ),
                labelText: widget.label,
                hintText: widget.hint,
                hintStyle: TextStyle(
                  color: Colors.white.withValues(alpha: 0.14),
                  fontFamily: 'monospace',
                ),
                labelStyle: TextStyle(
                  color: _isFocused
                      ? _C.primary.withValues(alpha: 0.75)
                      : _C.textDim.withValues(alpha: 0.7),
                  fontFamily: 'monospace',
                  fontSize: 10.5,
                  letterSpacing: 1.1,
                ),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(
                    horizontal: 6, vertical: 15),
              ),
            ),
          ),
          const SizedBox(width: 10),
        ],
      ),
    );
  }
}