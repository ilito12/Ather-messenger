import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:cached_network_image/cached_network_image.dart';

import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/widgets/premium_badge.dart';
import 'package:ather_messenger/services/impersonation_service.dart';

class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({super.key});

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  final _supabase = Supabase.instance.client;
  final _searchCtrl = TextEditingController();

  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _users = [];
  int _offset = 0;
  static const _limit = 50;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = true}) async {
    if (reset) {
      setState(() { _loading = true; _error = null; _offset = 0; });
    }
    try {
      final res = await _supabase.rpc('admin_list_users', params: {
        'p_query': _searchCtrl.text.trim(),
        'p_limit': _limit,
        'p_offset': _offset,
      }).timeout(const Duration(seconds: 8));
      final list = List<Map<String, dynamic>>.from(res as List);
      if (!mounted) return;
      setState(() {
        if (reset) _users = list;
        else _users = [..._users, ...list];
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = '$e'; _loading = false; });
    }
  }

  Future<void> _warn(Map<String, dynamic> u) async {
    final userId = u['id']?.toString();
    if (userId == null || userId.isEmpty) {
      _snack('Ошибка: ID пользователя не найден', Colors.redAccent);
      return;
    }

    final reason = await _askReason(
      title: 'Предупреждение',
      targetUsername: (u['username'] ?? '').toString(),
    );
    if (reason == null) return;

    try {
      await _supabase.rpc('admin_warn_user', params: {
        'p_user_id': userId,
        'p_reason': reason,
      });
      _snack('Предупреждение выдано', Colors.green);
    } catch (e) {
      _snack('$e', Colors.redAccent);
    }
  }

  Future<void> _ban(Map<String, dynamic> u) async {
    final userId = u['id']?.toString();
    if (userId == null || userId.isEmpty) {
      _snack('Ошибка: ID пользователя не найден', Colors.redAccent);
      return;
    }

    final isBanned = u['is_banned'] == true;
    if (isBanned) {
      final ok = await _confirm(title: 'Разбанить?', body: '@${u['username']}');
      if (ok != true) return;
      try {
        await _supabase.rpc('admin_unban_user', params: {'p_user_id': userId});
        _snack('Разбанен', Colors.green);
        _load();
      } catch (e) {
        _snack('$e', Colors.redAccent);
      }
      return;
    }

    final reason = await _askReason(
      title: 'Забанить',
      targetUsername: (u['username'] ?? '').toString(),
      showDaysField: true,
    );
    if (reason == null) return;

    final parts = reason.split('|||');
    final days = int.tryParse(parts[1]) ?? 0;
    final realReason = parts[0];

    try {
      await _supabase.rpc('admin_ban_user', params: {
        'p_user_id': userId,
        'p_reason': realReason,
        'p_days': days,
      });
      _snack(days == 0 ? 'Забанен навсегда' : 'Забанен на $days дн.', Colors.orangeAccent);
      _load();
    } catch (e) {
      _snack('$e', Colors.redAccent);
    }
  }

  Future<void> _impersonate(Map<String, dynamic> u) async {
    final userId = u['id']?.toString();
    if (userId == null || userId.isEmpty) {
      _snack('Ошибка: ID пользователя не найден', Colors.redAccent);
      return;
    }

    final username = (u['username'] ?? '').toString();
    final ok = await _confirm(
      title: 'Войти как @$username?',
      body: 'Все ваши действия будут залогированы в audit-log.\nВверху появится красный баннер.',
    );
    if (ok != true) return;

    _snack('Вход под @$username...', Colors.amber);

    final err = await ImpersonationService.start(userId);
    if (!mounted) return;

    if (err != null) {
      _snack('Ошибка: $err', Colors.redAccent);
      return;
    }

    Navigator.of(context).popUntil((r) => r.isFirst);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Вы вошли как @$username', style: const TextStyle(fontFamily: 'monospace')),
        backgroundColor: const Color(0xFFC0392B),
      ),
    );
  }

  void _snack(String text, Color color) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text, style: const TextStyle(fontFamily: 'monospace')), backgroundColor: color),
    );
  }

  Future<String?> _askReason({
    required String title,
    required String targetUsername,
    bool showDaysField = false,
  }) async {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;
    final reasonCtrl = TextEditingController();
    final daysCtrl = TextEditingController(text: '0');

    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: primary.withValues(alpha: 0.3)),
        ),
        title: Text('$title · @$targetUsername',
            style: TextStyle(color: primary, fontFamily: 'monospace', fontWeight: FontWeight.w700, fontSize: 14)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: reasonCtrl,
              maxLines: 3,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                labelText: 'Причина',
                labelStyle: TextStyle(color: primary.withValues(alpha: 0.7)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: primary.withValues(alpha: 0.3))),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: primary)),
              ),
            ),
            if (showDaysField) ...[
              const SizedBox(height: 10),
              TextField(
                controller: daysCtrl,
                keyboardType: TextInputType.number,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  labelText: 'Дней (0 = навсегда)',
                  labelStyle: TextStyle(color: primary.withValues(alpha: 0.7)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: primary.withValues(alpha: 0.3))),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: primary)),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Отмена', style: TextStyle(color: primary.withValues(alpha: 0.7)))),
          TextButton(
            onPressed: () {
              final r = reasonCtrl.text.trim();
              if (r.length < 3) return;
              Navigator.pop(ctx, '$r|||${daysCtrl.text.trim()}');
            },
            child: Text('OK', style: TextStyle(color: primary, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    return res;
  }

  Future<bool?> _confirm({required String title, required String body}) {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.surfaceColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: theme.primaryColor.withValues(alpha: 0.3)),
        ),
        title: Text(title, style: TextStyle(color: theme.primaryColor, fontFamily: 'monospace', fontSize: 14, fontWeight: FontWeight.w700)),
        content: Text(body, style: const TextStyle(color: Colors.white70, fontSize: 13)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Отмена', style: TextStyle(color: theme.primaryColor.withValues(alpha: 0.7)))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('OK', style: TextStyle(color: theme.primaryColor, fontWeight: FontWeight.w700))),
        ],
      ),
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
        title: Text('// ПОЛЬЗОВАТЕЛИ', style: TextStyle(color: primary, fontFamily: 'monospace', fontWeight: FontWeight.w700, letterSpacing: 1.2, fontSize: 14)),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: TextField(
              controller: _searchCtrl,
              onSubmitted: (_) => _load(),
              style: const TextStyle(color: Colors.white, fontFamily: 'monospace', fontSize: 13),
              decoration: InputDecoration(
                hintText: '@username, #user_number или ФИО',
                hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.28), fontSize: 12),
                prefixIcon: Icon(Icons.search, color: primary.withValues(alpha: 0.7), size: 20),
                suffixIcon: IconButton(icon: Icon(Icons.arrow_forward, color: primary.withValues(alpha: 0.7), size: 18), onPressed: () => _load()),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: primary.withValues(alpha: 0.22))),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: primary, width: 1.3)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? Center(child: CircularProgressIndicator(color: primary))
                : _error != null
                ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12), textAlign: TextAlign.center)))
                : RefreshIndicator(
              color: primary,
              onRefresh: () => _load(),
              child: ListView.builder(
                padding: const EdgeInsets.all(14),
                itemCount: _users.length,
                itemBuilder: (_, i) => _userTile(_users[i], primary, surface),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _userTile(Map<String, dynamic> u, Color primary, Color surface) {
    final avatar = (u['avatar_url'] ?? '').toString();
    final username = (u['username'] ?? '').toString();
    final fullName = (u['full_name'] ?? '').toString();
    final userNumber = u['user_number'];
    final isBanned = u['is_banned'] == true;
    final isPremium = u['is_premium'] == true;
    final isVerified = u['is_verified'] == true;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onLongPress: () => _showActions(u),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: isBanned ? const Color(0xFFFF6B7A).withValues(alpha: 0.4) : primary.withValues(alpha: 0.16)),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: primary.withValues(alpha: 0.15),
                  backgroundImage: avatar.isNotEmpty ? CachedNetworkImageProvider(avatar) : null,
                  child: avatar.isEmpty ? Text(username.isNotEmpty ? username[0].toUpperCase() : '?', style: TextStyle(color: primary, fontWeight: FontWeight.w700)) : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(child: Text(fullName.isNotEmpty ? fullName : '@$username', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14), overflow: TextOverflow.ellipsis)),
                          if (isPremium) const Padding(padding: EdgeInsets.only(left: 4), child: PremiumBadge(size: 12)),
                          if (isVerified) const Padding(padding: EdgeInsets.only(left: 4), child: VerifiedBadge(size: 12)),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text('@$username${userNumber != null ? '  ·  #$userNumber' : ''}', style: TextStyle(color: primary.withValues(alpha: 0.65), fontSize: 11, fontFamily: 'monospace')),
                      if (isBanned) Padding(padding: const EdgeInsets.only(top: 4), child: Text('● ЗАБАНЕН: ${u['ban_reason'] ?? ''}', style: const TextStyle(color: Color(0xFFFF6B7A), fontSize: 10, fontFamily: 'monospace'))),
                    ],
                  ),
                ),
                IconButton(icon: Icon(Icons.more_vert, color: primary.withValues(alpha: 0.7)), onPressed: () => _showActions(u)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showActions(Map<String, dynamic> u) {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final primary = theme.primaryColor;
    final isBanned = u['is_banned'] == true;

    showModalBottomSheet(
      context: context,
      backgroundColor: theme.surfaceColor,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: Icon(Icons.warning_amber, color: primary),
              title: const Text('Предупреждение', style: TextStyle(color: Colors.white)),
              onTap: () { Navigator.pop(ctx); _warn(u); },
            ),
            ListTile(
              leading: Icon(isBanned ? Icons.lock_open : Icons.block, color: isBanned ? Colors.green : const Color(0xFFFF6B7A)),
              title: Text(isBanned ? 'Разбанить' : 'Забанить', style: TextStyle(color: isBanned ? Colors.green : const Color(0xFFFF6B7A))),
              onTap: () { Navigator.pop(ctx); _ban(u); },
            ),
            ListTile(
              leading: const Icon(Icons.login, color: Colors.amber),
              title: const Text('Impersonate', style: TextStyle(color: Colors.white)),
              subtitle: const Text('Войти под пользователем (только root)', style: TextStyle(color: Colors.grey, fontSize: 11)),
              onTap: () { Navigator.pop(ctx); _impersonate(u); },
            ),
          ],
        ),
      ),
    );
  }
}