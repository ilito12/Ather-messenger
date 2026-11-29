import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';

import 'package:ather_messenger/services/admin_service.dart';
import 'package:ather_messenger/services/impersonation_service.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

class AdminUserCardScreen extends StatefulWidget {
  final String userId;
  const AdminUserCardScreen({super.key, required this.userId});

  @override
  State<AdminUserCardScreen> createState() => _AdminUserCardScreenState();
}

class _AdminUserCardScreenState extends State<AdminUserCardScreen> {
  final _admin = AdminService();
  bool _loading = true;
  Map<String, dynamic> _card = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _admin.getUserCard(widget.userId);
      if (!mounted) return;
      setState(() {
        _card = res;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'), backgroundColor: Colors.redAccent),
      );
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
      appBar: AppBar(
        backgroundColor: surface,
        iconTheme: IconThemeData(color: primary),
        title: Text('// КАРТОЧКА',
            style: TextStyle(color: primary, fontFamily: 'monospace', fontWeight: FontWeight.w700)),
        actions: [IconButton(icon: Icon(Icons.refresh, color: primary), onPressed: _load)],
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: primary))
          : ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _profileHeader(primary, surface),
          const SizedBox(height: 14),
          _section('УСТРОЙСТВА / IP', primary, surface,
              (_card['devices'] as List? ?? []).map(_deviceTile).toList()),
          const SizedBox(height: 14),
          _section('ИСТОРИЯ БАНОВ', primary, surface,
              (_card['bans'] as List? ?? []).map(_banTile).toList()),
          const SizedBox(height: 14),
          _section('ЖАЛОБЫ НА ЮЗЕРА', primary, surface,
              (_card['reports'] as List? ?? []).map(_reportTile).toList()),
        ],
      ),
    );
  }

  Widget _profileHeader(Color primary, Color surface) {
    final p = _card['profile'] as Map<String, dynamic>? ?? {};
    final avatar = p['avatar_url']?.toString() ?? '';
    final username = p['username']?.toString() ?? '?';
    final fullName = p['full_name']?.toString() ?? '';
    final role = p['role']?.toString() ?? 'user';
    final banned = p['is_banned'] == true;
    final premium = p['is_premium'] == true;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: banned ? Colors.redAccent : primary.withValues(alpha: 0.3)),
      ),
      child: Column(children: [
        Row(children: [
          CircleAvatar(
            radius: 30,
            backgroundColor: primary.withValues(alpha: 0.15),
            backgroundImage: avatar.isNotEmpty ? CachedNetworkImageProvider(avatar) : null,
            child: avatar.isEmpty ? Text(username[0].toUpperCase(),
                style: TextStyle(color: primary, fontSize: 22)) : null,
          ),
          const SizedBox(width: 14),
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(fullName.isNotEmpty ? fullName : '@$username',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
              Text('@$username', style: TextStyle(color: primary.withValues(alpha: 0.7), fontSize: 12)),
              const SizedBox(height: 4),
              Wrap(spacing: 6, children: [
                _chip('ROLE: $role', primary),
                if (premium) _chip('PREMIUM', Colors.amber),
                if (banned) _chip('BANNED', Colors.redAccent),
              ]),
            ],
          )),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: _actionBtn('IMPERSONATE', Icons.login, Colors.amber,
                  () => _impersonate())),
        ]),
      ]),
    );
  }

  Future<void> _impersonate() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Войти под юзером?'),
        content: const Text('Все действия будут залогированы в audit-log.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('OK')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      // SYS//: сервер выдаёт OTP, клиент свапает сессию и показывает баннер.
      final err = await ImpersonationService.start(widget.userId);
      if (!mounted) return;
      if (err != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(err), backgroundColor: Colors.redAccent),
        );
        return;
      }
      final username = ((_card['profile'] as Map?)?['username'] ?? '').toString();
      Navigator.of(context).popUntil((r) => r.isFirst);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            username.isEmpty
                ? 'Вы вошли под пользователем'
                : 'Вы вошли как @$username',
            style: const TextStyle(fontFamily: 'monospace'),
          ),
          backgroundColor: const Color(0xFFC0392B),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'), backgroundColor: Colors.redAccent),
      );
    }
  }

  Widget _chip(String t, Color c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: c.withValues(alpha: 0.15),
      borderRadius: BorderRadius.circular(3),
      border: Border.all(color: c),
    ),
    child: Text(t, style: TextStyle(color: c, fontSize: 9, fontFamily: 'monospace', fontWeight: FontWeight.bold)),
  );

  Widget _actionBtn(String label, IconData icon, Color c, VoidCallback onTap) =>
      ElevatedButton.icon(
        style: ElevatedButton.styleFrom(backgroundColor: c.withValues(alpha: 0.15),
            foregroundColor: c, elevation: 0,
            side: BorderSide(color: c)),
        onPressed: onTap,
        icon: Icon(icon, size: 16),
        label: Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, fontFamily: 'monospace')),
      );

  Widget _section(String title, Color primary, Color surface, List<Widget> children) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 6),
        child: Text('// $title', style: TextStyle(color: primary.withValues(alpha: 0.7),
            fontSize: 11, fontWeight: FontWeight.bold, fontFamily: 'monospace')),
      ),
      Container(
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: primary.withValues(alpha: 0.15)),
        ),
        child: children.isEmpty
            ? Padding(padding: const EdgeInsets.all(12),
            child: Text('// ПУСТО', style: TextStyle(color: primary.withValues(alpha: 0.4), fontSize: 11)))
            : Column(children: children),
      ),
    ]);
  }

  Widget _deviceTile(dynamic d) {
    final m = d as Map<String, dynamic>;
    return ListTile(
      dense: true,
      leading: const Icon(Icons.phone_android, color: Colors.grey, size: 18),
      title: Text(m['device_name']?.toString() ?? '?', style: const TextStyle(color: Colors.white, fontSize: 12)),
      subtitle: Text('IP: ${m['ip_address'] ?? '-'} · ${m['city'] ?? '?'}, ${m['country'] ?? '?'}',
          style: const TextStyle(color: Colors.grey, fontSize: 10, fontFamily: 'monospace')),
      trailing: Text('${m['last_seen_at'] ?? ''}'.split('T').first,
          style: const TextStyle(color: Colors.grey, fontSize: 9)),
    );
  }

  Widget _banTile(dynamic b) {
    final m = b as Map<String, dynamic>;
    final active = m['is_active'] == true;
    return ListTile(
      dense: true,
      leading: Icon(Icons.block, color: active ? Colors.redAccent : Colors.grey, size: 18),
      title: Text(m['reason']?.toString() ?? '(без причины)',
          style: TextStyle(color: active ? Colors.redAccent : Colors.white70, fontSize: 12)),
      subtitle: Text('${m['ban_type'] ?? ''} · ${m['ends_at'] ?? '∞'}',
          style: const TextStyle(color: Colors.grey, fontSize: 10, fontFamily: 'monospace')),
    );
  }

  Widget _reportTile(dynamic r) {
    final m = r as Map<String, dynamic>;
    return ListTile(
      dense: true,
      leading: const Icon(Icons.flag, color: Colors.orangeAccent, size: 18),
      title: Text(m['reason']?.toString() ?? '', style: const TextStyle(color: Colors.white70, fontSize: 12)),
      subtitle: Text('от @${m['reporter_username'] ?? '?'} · ${m['status'] ?? ''}',
          style: const TextStyle(color: Colors.grey, fontSize: 10, fontFamily: 'monospace')),
    );
  }
}