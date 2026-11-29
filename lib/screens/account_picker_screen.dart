// SYS//: Экран выбора аккаунта при холодном старте.
//
// Приложение больше не входит автоматически в последний аккаунт: сначала
// показываем список сохранённых профилей. Тихий вход (`signInSilently`)
// возможен только по явному тапу. Если refresh-токен истёк — подставляем
// email в форму входа и просим пароль.
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ather_messenger/screens/auth_screen.dart';
import 'package:ather_messenger/screens/dialogs_screen.dart';
import 'package:ather_messenger/screens/profile_setup_screen.dart';
import 'package:ather_messenger/screens/terms_shield_screen.dart';
import 'package:ather_messenger/screens/whats_new_screen.dart';
import 'package:ather_messenger/services/account_manager.dart';

class AccountPickerScreen extends StatefulWidget {
  const AccountPickerScreen({super.key});

  @override
  State<AccountPickerScreen> createState() => _AccountPickerScreenState();
}

class _AccountPickerScreenState extends State<AccountPickerScreen> {
  static const Color _accent = Color(0xFF3EE68A);
  static const Color _bg = Color(0xFF040705);
  static const Color _surface = Color(0xFF0D1612);
  static const Color _text = Color(0xFFE5F0EA);
  static const Color _textDim = Color(0xFF7A9589);
  static const Color _amber = Color(0xFFFFC560);

  final _manager = AccountManager();
  final _supabase = Supabase.instance.client;

  List<Map<String, dynamic>> _accounts = const [];
  bool _loading = true;
  String? _busyId;
  /// SYS//: аккаунты, у которых refresh-токен уже не сработал.
  final Set<String> _expired = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await _manager.init();
    if (!mounted) return;
    setState(() {
      _accounts = List<Map<String, dynamic>>.from(_manager.accounts);
      _loading = false;
    });
  }

  bool _hasToken(Map<String, dynamic> acc) =>
      (acc['refresh_token'] as String?)?.isNotEmpty == true;

  bool _isCurrent(Map<String, dynamic> acc) =>
      acc['id']?.toString() == _supabase.auth.currentUser?.id;

  String _provider(Map<String, dynamic> acc) =>
      (acc['auth_provider']?.toString() ?? 'email') == 'google'
          ? 'GOOGLE'
          : 'EMAIL';

  Future<void> _pick(Map<String, dynamic> acc) async {
    if (_busyId != null) return;
    final id = acc['id']?.toString() ?? '';
    final email = acc['email']?.toString() ?? '';
    if (id.isEmpty) return;

    setState(() => _busyId = id);

    // Уже активная сессия — сеть не нужна.
    if (_isCurrent(acc) && _supabase.auth.currentSession != null) {
      await _proceed();
      if (mounted) setState(() => _busyId = null);
      return;
    }

    if (_hasToken(acc) && !_expired.contains(id)) {
      final ok = await _manager.signInSilently(id);
      if (!mounted) return;
      if (ok) {
        setState(() => _busyId = null);
        await _proceed();
        return;
      }
      // Токен истёк/отозван — помечаем и просим пароль.
      _expired.add(id);
    }

    if (!mounted) return;
    setState(() => _busyId = null);
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => AuthScreen(initialEmail: email)),
    );
    await _load();
  }

  Future<void> _proceed() async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return;

    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool('accepted_terms') ?? false)) {
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const TermsShieldScreen()),
        (route) => false,
      );
      return;
    }

    var hasUsername = false;
    try {
      final row = await _supabase
          .from('profiles')
          .select('username')
          .eq('id', uid)
          .maybeSingle()
          .timeout(const Duration(seconds: 5));
      hasUsername = (row?['username']?.toString().trim().isNotEmpty) ?? false;
    } catch (_) {
      // SYS//: сеть недоступна — открываем чаты, профиль проверится позже.
      hasUsername = true;
    }

    if (!mounted) return;
    Widget next = hasUsername
        ? const DialogsScreen()
        : const ProfileSetupScreen();

    // SYS//: после обновления — сначала «Что нового», затем чаты.
    if (hasUsername) {
      next = await WhatsNewScreen.gate(next);
      if (!mounted) return;
    }

    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => next),
      (route) => false,
    );
  }

  Future<void> _openOtherAccount() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const AuthScreen()),
    );
    await _load();
  }

  Future<void> _continueAsGuest() async {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _surface,
        title: const Text(
          '// ГОСТЕВОЙ РЕЖИМ',
          style: TextStyle(color: _accent, fontFamily: 'monospace', fontSize: 14),
        ),
        content: const Text(
          'Доступен только локальный кэш чатов. Для отправки сообщений '
          'нужен аккаунт.',
          style: TextStyle(color: _textDim, fontSize: 12.5, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Войти', style: TextStyle(color: _accent)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Продолжить', style: TextStyle(color: _textDim)),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const DialogsScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _accent.withValues(alpha: 0.10),
                        border: Border.all(color: _accent.withValues(alpha: 0.4)),
                      ),
                      child: const Icon(Icons.switch_account,
                          color: _accent, size: 28),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Center(
                    child: Text(
                      '// ВЫБЕРИТЕ АККАУНТ',
                      style: TextStyle(
                        color: _accent,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        letterSpacing: 1.6,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Center(
                    child: Text(
                      'Вход без пароля — только по вашему выбору',
                      style: TextStyle(
                        color: _textDim.withValues(alpha: 0.85),
                        fontFamily: 'monospace',
                        fontSize: 10.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  if (_loading)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: CircularProgressIndicator(color: _accent),
                      ),
                    )
                  else if (_accounts.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: _surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: _accent.withValues(alpha: 0.14)),
                      ),
                      child: Text(
                        'Сохранённых аккаунтов нет.\nВойдите или создайте новый.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: _textDim, fontSize: 12, height: 1.5),
                      ),
                    )
                  else
                    ..._accounts.map(_buildAccountTile),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: _busyId == null ? _openOtherAccount : null,
                    icon: const Icon(Icons.person_add_alt_1, size: 18),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _accent,
                      side: BorderSide(color: _accent.withValues(alpha: 0.45)),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    label: const Text(
                      '// ВОЙТИ ПОД ДРУГИМ АККАУНТОМ',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _busyId == null ? _continueAsGuest : null,
                    child: Text(
                      '// ПРОДОЛЖИТЬ БЕЗ ВХОДА',
                      style: TextStyle(
                        color: _textDim,
                        fontFamily: 'monospace',
                        fontSize: 10.5,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAccountTile(Map<String, dynamic> acc) {
    final id = acc['id']?.toString() ?? '';
    final email = acc['email']?.toString() ?? '';
    final username = acc['username']?.toString();
    final avatarUrl = acc['avatar_url']?.toString();
    final current = _isCurrent(acc);
    final hasToken = _hasToken(acc) && !_expired.contains(id);
    final busy = _busyId == id;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: _surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: _busyId == null ? () => _pick(acc) : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _accent.withValues(alpha: current ? 0.55 : 0.16),
              ),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: _accent.withValues(alpha: 0.14),
                  backgroundImage: (avatarUrl != null && avatarUrl.isNotEmpty)
                      ? CachedNetworkImageProvider(avatarUrl)
                      : null,
                  child: (avatarUrl == null || avatarUrl.isEmpty)
                      ? Text(
                          (username?.isNotEmpty ?? false)
                              ? username![0].toUpperCase()
                              : (email.isNotEmpty ? email[0].toUpperCase() : '?'),
                          style: const TextStyle(
                            color: _accent,
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.bold,
                          ),
                        )
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              email,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _text,
                                fontFamily: 'monospace',
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          _badge(_provider(acc), _accent),
                          if (current) ...[
                            const SizedBox(width: 4),
                            _badge('АКТИВЕН', _accent, filled: true),
                          ],
                        ],
                      ),
                      if (username != null && username.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          '@$username',
                          style: TextStyle(color: _textDim, fontSize: 10.5),
                        ),
                      ],
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            hasToken ? Icons.lock_open : Icons.lock_outline,
                            size: 11,
                            color: hasToken ? _accent : _amber,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            hasToken
                                ? '// СЕССИЯ АКТИВНА'
                                : '// ТРЕБУЕТСЯ ПАРОЛЬ',
                            style: TextStyle(
                              color: hasToken ? _accent : _amber,
                              fontFamily: 'monospace',
                              fontSize: 9.5,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (busy)
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: _accent),
                  )
                else
                  Icon(Icons.chevron_right, color: _accent.withValues(alpha: 0.65)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _badge(String text, Color color, {bool filled = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: filled ? 0.22 : 0.10),
        borderRadius: BorderRadius.circular(4),
        border: filled
            ? Border.all(color: color.withValues(alpha: 0.5), width: 0.8)
            : null,
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontFamily: 'monospace',
          fontSize: 8,
          letterSpacing: 0.7,
        ),
      ),
    );
  }
}