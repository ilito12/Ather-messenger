import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:ather_messenger/theme/app_theme.dart';
import 'package:ather_messenger/screens/dialogs_screen.dart';
import 'package:ather_messenger/screens/profile_setup_screen.dart';
import 'package:ather_messenger/services/notification_service.dart';

// Глобальная дата окончания работы заглушки (11 сентября 2026 года, 00:00:00)
final DateTime betaCutoffDate = DateTime(2026, 9, 11, 0, 0, 0);

// ============================================================================
// 1. ЭКРАН ЗАГЛУШКИ (BETA PLUG SCREEN)
// ============================================================================
class BetaPlugScreen extends StatefulWidget {
  final DateTime? targetDate;

  const BetaPlugScreen({
    super.key,
    this.targetDate,
  });

  @override
  State<BetaPlugScreen> createState() => _BetaPlugScreenState();
}

class _BetaPlugScreenState extends State<BetaPlugScreen> {
  static const Color matrixGreen = Color(0xFF00FF66);
  static const Color matrixSurface = Color(0xFF0B140B);

  Timer? _timer;
  Duration _remaining = Duration.zero;
  bool _isMinimized = false;

  @override
  void initState() {
    super.initState();
    _updateRemaining();
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => _updateRemaining());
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
      setState(() {
        _remaining = target.difference(now);
      });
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
          ((profile['phone'] != null && profile['phone'].toString().trim().isNotEmpty) ||
              (profile['phone_number'] != null && profile['phone_number'].toString().trim().isNotEmpty));

      if (!mounted) return;

      if (hasUsername && hasPhone) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const DialogsScreen()),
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

  String _formatDuration(Duration d) {
    if (d.isNegative || d == Duration.zero) return "До релиза: 0 дн. 00:00:00";
    final days = d.inDays;
    final hours = (d.inHours % 24).toString().padLeft(2, '0');
    final minutes = (d.inMinutes % 60).toString().padLeft(2, '0');
    final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
    return "До релиза: $days дн. $hours:$minutes:$seconds";
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AtherColors.background,
      appBar: AppBar(
        backgroundColor: matrixSurface,
        elevation: 0,
        title: const Text(
          '// РЕГИСТРАЦИЯ ЗАКРЫТА',
          style: TextStyle(
            color: matrixGreen,
            fontSize: 14,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.2,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout, color: Colors.redAccent),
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
                  padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 12.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // КОНТЕЙНЕР ДЛЯ ЛОКАЛЬНОЙ КАРТИНКИ SEPTEMBER_PLUG.PNG
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        height: _isMinimized ? 0 : 350,
                        constraints: const BoxConstraints(maxWidth: 380),
                        margin: const EdgeInsets.only(bottom: 20),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: matrixGreen, width: 1.5),
                          boxShadow: [
                            BoxShadow(
                              color: matrixGreen.withValues(alpha: 0.25),
                              blurRadius: 18,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.asset(
                            'assets/icon/september_plug.png',
                            fit: BoxFit.contain,
                            width: double.infinity,
                            height: double.infinity,
                            errorBuilder: (context, error, stackTrace) => const Center(
                              child: Text(
                                '// ОШИБКА ЗАГРУЗКИ\nassets/icon/september_plug.png',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.redAccent, fontSize: 12),
                              ),
                            ),
                          ),
                        ),
                      ),

                      // Табло таймера
                      Container(
                        constraints: const BoxConstraints(maxWidth: 380),
                        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
                        decoration: BoxDecoration(
                          color: matrixSurface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: matrixGreen.withValues(alpha: 0.4), width: 1),
                        ),
                        child: Center(
                          child: Text(
                            _formatDuration(_remaining),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'Monospace',
                              letterSpacing: 1.1,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Кнопка действия
                      SizedBox(
                        width: 380,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: matrixGreen,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          onPressed: () => setState(() => _isMinimized = !_isMinimized),
                          child: Text(
                            _isMinimized ? '// РАЗВЕРНУТЬ' : '// РАСШИФРОВАТЬ',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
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

            // Кнопки соцсетей
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white70,
                        side: BorderSide(color: matrixGreen.withValues(alpha: 0.3)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: () => _launchUrl('https://t.me/your_dev_tg'),
                      child: const Text('ТГК Разработчика', style: TextStyle(fontSize: 12)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white70,
                        side: BorderSide(color: matrixGreen.withValues(alpha: 0.3)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: () => _launchUrl('https://t.me/your_project_tg'),
                      child: const Text('ТГК Проекта', style: TextStyle(fontSize: 12)),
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

// ============================================================================
// 2. ЭКРАН АВТОРИЗАЦИИ И РЕГИСТРАЦИИ (AUTH SCREEN)
// ============================================================================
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
        setState(() {
          _isFinished = true;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      _displayedText + (_isFinished ? '' : '█'),
      style: widget.style,
    );
  }
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  bool _isRussian = true;
  bool _isLogin = true;
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _usernameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _fullNameController = TextEditingController();
  bool _isLoading = false;

  double _tiltX = 0.0;
  double _tiltY = 0.0;

  static const bool _enableBetaCheck = true;

  SupabaseClient get _supabase => Supabase.instance.client;

  static const Color matrixGreen = Color(0xFF00FF66);
  static const Color matrixSurface = Color(0xFF0B140B);
  static const Color matrixGreenAlpha40 = Color(0x6600FF66);
  static const Color matrixGreenAlpha50 = Color(0x8000FF66);

  String _normalizePhone(String input) {
    return input.replaceAll(RegExp(r'\D'), '');
  }

  bool _isValidEmail(String email) {
    return RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$').hasMatch(email);
  }

  Future<void> _handlePostAuthRouting(User user) async {
    final now = DateTime.now();

    if (_enableBetaCheck && now.isBefore(betaCutoffDate)) {
      if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => BetaPlugScreen(targetDate: betaCutoffDate)),
        );
      }
      return;
    }

    final profileCheck = await _supabase
        .from('profiles')
        .select('username, phone, phone_number')
        .eq('id', user.id)
        .maybeSingle();

    final hasUsername = profileCheck != null &&
        profileCheck['username'] != null &&
        profileCheck['username'].toString().trim().isNotEmpty;

    final hasPhone = profileCheck != null &&
        ((profileCheck['phone'] != null && profileCheck['phone'].toString().trim().isNotEmpty) ||
            (profileCheck['phone_number'] != null && profileCheck['phone_number'].toString().trim().isNotEmpty));

    if (!mounted) return;

    if (hasUsername && hasPhone) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const DialogsScreen()),
      );
    } else {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const ProfileSetupScreen()),
      );
    }
  }

  Future<void> _authenticate() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();
    final username = _usernameController.text.trim().replaceAll('@', '').toLowerCase();
    final phoneRaw = _phoneController.text.trim();
    final phoneClean = _normalizePhone(phoneRaw);
    final fullName = _fullNameController.text.trim();

    if (email.isEmpty || password.isEmpty) {
      _showSnackBar(_isRussian ? 'Заполните Email и Пароль' : 'Enter Email and Password', Colors.orange);
      return;
    }

    if (!_isValidEmail(email)) {
      _showSnackBar(_isRussian ? 'Введите корректный Email' : 'Enter a valid Email', Colors.orange);
      return;
    }

    if (password.length < 6) {
      _showSnackBar(_isRussian ? 'Пароль должен быть от 6 символов' : 'Password must be at least 6 chars', Colors.orange);
      return;
    }

    if (!_isLogin) {
      if (username.isEmpty || phoneClean.isEmpty) {
        _showSnackBar(_isRussian ? 'Заполните юзернейм и телефон' : 'Fill in username and phone', Colors.orange);
        return;
      }
      if (username.length < 3 || username.length > 20) {
        _showSnackBar(_isRussian ? 'Юзернейм должен быть от 3 до 20 символов' : 'Username length must be 3-20 chars', Colors.orange);
        return;
      }
      if (!RegExp(r'^[a-zA-Z0-9_]+$').hasMatch(username)) {
        _showSnackBar(
          _isRussian
              ? 'Юзернейм должен содержать только латинские буквы, цифры и _'
              : 'Username can only contain letters, numbers and _',
          Colors.orange,
        );
        return;
      }
      if (!phoneClean.startsWith('7') && !phoneClean.startsWith('8')) {
        _showSnackBar(_isRussian ? 'Номер телефона должен начинаться с 7 или 8' : 'Phone must start with 7 or 8', Colors.orange);
        return;
      }
      if (phoneClean.length < 10 || phoneClean.length > 11) {
        _showSnackBar(_isRussian ? 'Некорректная длина номера телефона' : 'Invalid phone number length', Colors.orange);
        return;
      }
    }

    setState(() => _isLoading = true);
    try {
      User? user;

      if (_isLogin) {
        final response = await _supabase.auth
            .signInWithPassword(
          email: email,
          password: password,
        )
            .timeout(
          const Duration(seconds: 10),
          onTimeout: () => throw TimeoutException(
            _isRussian
                ? 'Сервер Supabase не отвечает. Проверьте сеть или VPN.'
                : 'Supabase server timeout. Check network or VPN.',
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
                ? 'Сервер Supabase не отвечает. Проверьте сеть или VPN.'
                : 'Supabase server timeout. Check network or VPN.',
          ),
        );
        user = response.user;

        if (user != null && response.session == null) {
          if (mounted) {
            _showSnackBar(
              _isRussian
                  ? 'Регистрация успешна! Проверьте почту для подтверждения.'
                  : 'Registration successful! Check your email.',
              Colors.green,
            );
            setState(() => _isLogin = true);
          }
          return;
        }
      }

      if (user != null) {
        if (!_isLogin) {
          await _supabase.from('profiles').upsert({
            'id': user.id,
            'username': username,
            'phone_number': phoneClean,
            'phone': phoneClean,
            if (fullName.isNotEmpty) 'full_name': fullName,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          }).timeout(
            const Duration(seconds: 10),
            onTimeout: () => throw TimeoutException(
              _isRussian ? 'Не удалось сохранить профиль (таймаут)' : 'Failed to save profile (timeout)',
            ),
          );
        }

        try {
          await NotificationService.saveFCMToken().timeout(const Duration(seconds: 5));
        } catch (e) {
          debugPrint('FCM Token Save Skipped/Failed: $e');
        }

        if (mounted) {
          await _handlePostAuthRouting(user);
        }
      }
    } on TimeoutException catch (e) {
      if (mounted) _showSnackBar(e.message ?? 'Timeout', Colors.orange);
    } on SocketException {
      if (mounted) {
        _showSnackBar(
          _isRussian ? 'Нет соединения с интернетом' : 'No internet connection',
          Colors.red,
        );
      }
    } on AuthException catch (e) {
      if (mounted) {
        String msg = e.message;
        if (msg.contains('Invalid login credentials')) {
          msg = _isRussian ? 'Неверный email или пароль' : 'Invalid email or password';
        } else if (msg.contains('User already registered')) {
          msg = _isRussian ? 'Пользователь с таким email уже существует' : 'User already registered';
        }
        _showSnackBar(msg, Colors.red);
      }
    } on PostgrestException catch (e) {
      if (mounted) {
        String msg = e.message;
        if (e.code == '23505') {
          msg = _isRussian ? 'Этот юзернейм или номер телефона уже занят' : 'Username or phone is already taken';
        } else if (e.code == '23514') {
          msg = _isRussian ? 'Некорректный формат данных' : 'Invalid data format';
        } else if (e.code == '42501') {
          msg = _isRussian ? 'Ошибка доступа к базе данных (RLS Policy)' : 'Database permission denied (RLS)';
        }
        _showSnackBar(msg, Colors.red);
      }
    } catch (e) {
      if (mounted) _showSnackBar(_isRussian ? 'Неизвестная ошибка: $e' : 'Unknown error: $e', Colors.red);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    setState(() => _isLoading = true);
    try {
      await _supabase.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: 'io.supabase.athermessenger://login-callback',
      );
    } on SocketException {
      if (mounted) {
        _showSnackBar(
          _isRussian ? 'Нет соединения с интернетом' : 'No internet connection',
          Colors.red,
        );
      }
    } on AuthException catch (e) {
      if (mounted) _showSnackBar('Google Auth Error: ${e.message}', Colors.red);
    } catch (e) {
      if (mounted) _showSnackBar('Google Sign-In Error: $e', Colors.red);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showSnackBar(String message, Color bg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: bg),
    );
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _usernameController.dispose();
    _phoneController.dispose();
    _fullNameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AtherColors.background,
      appBar: AppBar(
        backgroundColor: matrixSurface,
        elevation: 0,
        title: Row(
          children: [
            Text(
              _isRussian
                  ? (_isLogin ? 'SYS//АВТОРИЗАЦИЯ' : 'SYS//РЕГИСТРАЦИЯ')
                  : (_isLogin ? 'SYS//AUTHORIZATION' : 'SYS//REGISTRATION'),
              style: const TextStyle(
                color: matrixGreen,
                fontSize: 16,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: matrixGreen.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: matrixGreen),
              ),
              child: const Text(
                'BETA 2.0',
                style: TextStyle(color: matrixGreen, fontSize: 10, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(_isRussian ? Icons.language : Icons.translate, color: matrixGreen),
            onPressed: () => setState(() => _isRussian = !_isRussian),
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: GestureDetector(
            onPanUpdate: (details) {
              setState(() {
                _tiltY -= details.delta.dx * 0.001;
                _tiltX += details.delta.dy * 0.001;
                _tiltX = _tiltX.clamp(-0.15, 0.15);
                _tiltY = _tiltY.clamp(-0.15, 0.15);
              });
            },
            onPanEnd: (_) {
              setState(() {
                _tiltX = 0.0;
                _tiltY = 0.0;
              });
            },
            child: MouseRegion(
              onHover: (event) {
                final size = MediaQuery.of(context).size;
                setState(() {
                  _tiltX = (event.position.dy / size.height - 0.5) * 0.2;
                  _tiltY = -(event.position.dx / size.width - 0.5) * 0.2;
                });
              },
              onExit: (_) => setState(() {
                _tiltX = 0.0;
                _tiltY = 0.0;
              }),
              child: Transform(
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.001)
                  ..rotateX(_tiltX)
                  ..rotateY(_tiltY),
                alignment: FractionalOffset.center,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  constraints: const BoxConstraints(maxWidth: 420),
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: matrixSurface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: matrixGreenAlpha40, width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: matrixGreen.withValues(alpha: 0.15),
                        blurRadius: 25,
                        spreadRadius: 2,
                      )
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TypewriterText(
                        key: ValueKey(_isLogin),
                        text: _isRussian
                            ? (_isLogin ? '// Введите учетные данные для доступа:' : '// Создайте аккаунт и укажите данные:')
                            : (_isLogin ? '// Enter credentials for access:' : '// Create an account and enter details:'),
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                          height: 1.4,
                          fontFamily: 'Monospace',
                        ),
                      ),
                      const SizedBox(height: 24),
                      _buildCyberTextField(
                        controller: _emailController,
                        label: 'Email',
                        icon: Icons.email_outlined,
                        type: TextInputType.emailAddress,
                      ),
                      const SizedBox(height: 16),
                      _buildCyberTextField(
                        controller: _passwordController,
                        label: _isRussian ? 'Пароль' : 'Password',
                        icon: Icons.lock_outline,
                        obscure: true,
                      ),
                      if (!_isLogin) ...[
                        const SizedBox(height: 16),
                        _buildCyberTextField(
                          controller: _usernameController,
                          label: _isRussian ? 'Юзернейм *' : 'Username *',
                          icon: Icons.alternate_email,
                          prefixText: '@',
                        ),
                        const SizedBox(height: 16),
                        _buildCyberTextField(
                          controller: _phoneController,
                          label: _isRussian ? 'Телефон (7 или 8) *' : 'Phone (starts with 7/8) *',
                          icon: Icons.phone_outlined,
                          type: TextInputType.phone,
                          hint: '79001234567',
                        ),
                        const SizedBox(height: 16),
                        _buildCyberTextField(
                          controller: _fullNameController,
                          label: _isRussian ? 'Имя (необязательно)' : 'Full Name (optional)',
                          icon: Icons.badge_outlined,
                        ),
                      ],
                      const SizedBox(height: 24),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: matrixGreen,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          elevation: 8,
                          shadowColor: matrixGreen.withValues(alpha: 0.5),
                        ),
                        onPressed: _isLoading ? null : _authenticate,
                        child: _isLoading
                            ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                        )
                            : Text(
                          _isRussian ? (_isLogin ? 'ВОЙТИ' : 'ЗАРЕГИСТРИРОВАТЬСЯ') : (_isLogin ? 'SIGN IN' : 'SIGN UP'),
                          style: const TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1.2, fontSize: 15),
                        ),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: matrixGreen,
                          side: const BorderSide(color: matrixGreenAlpha50),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: const Icon(Icons.g_mobiledata, size: 28),
                        label: Text(
                          _isRussian ? '// ВХОД ЧЕРЕЗ GOOGLE' : '// SIGN IN WITH GOOGLE',
                          style: const TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1.1),
                        ),
                        onPressed: _isLoading ? null : _signInWithGoogle,
                      ),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: () => setState(() => _isLogin = !_isLogin),
                        child: Text(
                          _isRussian
                              ? (_isLogin ? 'Нет аккаунта? Зарегистрироваться' : 'Уже есть аккаунт? Войти')
                              : (_isLogin ? 'No account? Sign Up' : 'Already have an account? Sign In'),
                          style: const TextStyle(color: matrixGreen),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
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
}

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
    _focusNode.addListener(() => setState(() => _isFocused = _focusNode.hasFocus));
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const matrixGreen = Color(0xFF00FF66);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        color: const Color(0xFF070D07),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: _isFocused ? matrixGreen : matrixGreen.withValues(alpha: 0.2),
          width: _isFocused ? 1.5 : 1.0,
        ),
        boxShadow: _isFocused
            ? [BoxShadow(color: matrixGreen.withValues(alpha: 0.3), blurRadius: 10, spreadRadius: 1)]
            : [],
      ),
      child: TextField(
        controller: widget.controller,
        focusNode: _focusNode,
        obscureText: widget.obscure,
        keyboardType: widget.type,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          prefixIcon: Icon(widget.icon, color: _isFocused ? matrixGreen : Colors.grey),
          prefixText: widget.prefixText,
          prefixStyle: const TextStyle(color: matrixGreen, fontWeight: FontWeight.bold),
          labelText: widget.label,
          hintText: widget.hint,
          hintStyle: const TextStyle(color: Colors.white24),
          labelStyle: TextStyle(color: _isFocused ? matrixGreen : Colors.grey),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        ),
      ),
    );
  }
}