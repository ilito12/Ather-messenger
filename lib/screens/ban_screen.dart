// SYS//: экран блокировки доступа («Вы забанены»).
//
// Показывается вместо чатов, если BanService нашёл активный бан.
// Содержит причину, срок разбана и кнопку выхода из аккаунта.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ather_messenger/screens/auth_screen.dart';
import 'package:ather_messenger/services/ban_service.dart';

class BanScreen extends StatefulWidget {
  final BanInfo info;

  const BanScreen({super.key, required this.info});

  @override
  State<BanScreen> createState() => _BanScreenState();
}

class _BanScreenState extends State<BanScreen> {
  static const Color _accent = Color(0xFF3EE68A);
  static const Color _danger = Color(0xFFFF6B7A);

  Timer? _ticker;
  Duration _left = Duration.zero;

  @override
  void initState() {
    super.initState();
    _recompute();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      _recompute();
    });
  }

  void _recompute() {
    final until = widget.info.until;
    if (until == null) {
      if (_left != Duration.zero) setState(() => _left = Duration.zero);
      return;
    }
    final diff = until.difference(DateTime.now());
    setState(() => _left = diff.isNegative ? Duration.zero : diff);
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String get _deadlineLine {
    if (widget.info.forever) return 'БАН БЕССРОЧНЫЙ';
    if (_left == Duration.zero) return 'СРОК БЛОКИРОВКИ ИСТЁК';
    final d = _left.inDays;
    final h = _left.inHours % 24;
    final m = _left.inMinutes % 60;
    final s = _left.inSeconds % 60;
    final parts = <String>[
      if (d > 0) '$d д',
      if (d > 0 || h > 0) '$h ч',
      if (d == 0) '$m мин',
      if (d == 0) '$s с',
    ];
    return 'ДО РАЗБАНА: ${parts.join(' ')}';
  }

  Future<void> _logout() async {
    try {
      await Supabase.instance.client.auth.signOut();
    } catch (e) {
      debugPrint('SYS// BAN: signOut failed: $e');
    }
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const AuthScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0A0C),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Красный «замок» в неоновом ореоле.
                Container(
                  width: 104,
                  height: 104,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _danger.withValues(alpha: 0.08),
                    border: Border.all(color: _danger.withValues(alpha: 0.45)),
                    boxShadow: [
                      BoxShadow(
                        color: _danger.withValues(alpha: 0.22),
                        blurRadius: 34,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: const Icon(Icons.gpp_bad_outlined,
                      color: _danger, size: 46),
                ),
                const SizedBox(height: 26),
                const Text(
                  'ДОСТУП ОГРАНИЧЕН',
                  style: TextStyle(
                    color: _danger,
                    fontFamily: 'monospace',
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2.4,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'SYS// АККАУНТ ЗАБЛОКИРОВАН',
                  style: TextStyle(
                    color: _accent.withValues(alpha: 0.55),
                    fontFamily: 'monospace',
                    fontSize: 10.5,
                    letterSpacing: 1.6,
                  ),
                ),
                const SizedBox(height: 26),

                // Карточка с причиной.
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.03),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _danger.withValues(alpha: 0.22)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '// ПРИЧИНА',
                        style: TextStyle(
                          color: _danger.withValues(alpha: 0.8),
                          fontFamily: 'monospace',
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        widget.info.reason,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '// СРОК',
                        style: TextStyle(
                          color: _accent.withValues(alpha: 0.65),
                          fontFamily: 'monospace',
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _deadlineLine,
                        style: TextStyle(
                          color: _deadlineLine.startsWith('СРОК')
                              ? _accent
                              : Colors.white70,
                          fontFamily: 'monospace',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
                        ),
                      ),
                      if (widget.info.until != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          _formatDate(widget.info.until!),
                          style: const TextStyle(
                            color: Colors.white38,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Если вы считаете блокировку ошибкой — напишите в поддержку\n'
                  'через @athermess_bot и укажите свой @username.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white38,
                    fontSize: 11.5,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 28),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: _logout,
                    icon: const Icon(Icons.logout, size: 18, color: _accent),
                    label: const Text(
                      'ВЫЙТИ ИЗ АККАУНТА',
                      style: TextStyle(
                        color: _accent,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                        fontSize: 12,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: _accent.withValues(alpha: 0.45)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return 'до ${two(local.day)}.${two(local.month)}.${local.year} '
        '${two(local.hour)}:${two(local.minute)}';
  }
}