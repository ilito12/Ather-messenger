import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/services/admin_service.dart';

// ✅ ДОБАВЛЕН ИМПОРТ НАСТОЯЩЕГО ЭКРАНА ЖАЛОБ
import 'admin_reports_screen.dart';

class AdminModerationScreen extends StatefulWidget {
  const AdminModerationScreen({super.key});

  @override
  State<AdminModerationScreen> createState() => _AdminModerationScreenState();
}

class _AdminModerationScreenState extends State<AdminModerationScreen> {
  final _supabase = Supabase.instance.client;
  List<Map<String, dynamic>> _users = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  Future<void> _loadUsers() async {
    setState(() => _loading = true);
    try {
      final res = await _supabase
          .from('user_roles')
          .select('user_id, is_shadowbanned, is_banned, role')
          .limit(100);

      final list = List<Map<String, dynamic>>.from(res as List);
      if (list.isEmpty) {
        if (mounted) setState(() { _users = []; _loading = false; });
        return;
      }

      final ids = list.map((e) => e['user_id'].toString()).toList();
      final profilesRes = await _supabase
          .from('profiles')
          .select('id, username, full_name, avatar_url')
          .inFilter('id', ids);

      final Map<String, Map<String, dynamic>> profileMap = {};
      for (var p in profilesRes) {
        profileMap[p['id'].toString()] = Map<String, dynamic>.from(p);
      }

      for (var u in list) {
        u['profiles'] = profileMap[u['user_id'].toString()] ?? {};
      }

      if (mounted) {
        setState(() {
          _users = list;
          _loading = false;
        });
      }
    } catch (e) {
      debugPrint('SYS// Moderation load error: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openUserCard(Map<String, dynamic> user) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => UserModerationDetailScreen(user: user, onRefresh: _loadUsers),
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
        title: Text('// МОДЕРАЦИЯ', style: TextStyle(color: primary, fontFamily: 'monospace', fontWeight: FontWeight.bold, letterSpacing: 1.2)),
        iconTheme: IconThemeData(color: primary),
        actions: [
          IconButton(icon: Icon(Icons.refresh, color: primary), onPressed: _loadUsers),
        ],
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: primary))
          : _users.isEmpty
          ? Center(child: Text('// НЕТ ПОЛЬЗОВАТЕЛЕЙ', style: TextStyle(color: primary.withValues(alpha: 0.5), fontFamily: 'monospace')))
          : ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _users.length,
        itemBuilder: (context, i) {
          final u = _users[i];
          final profile = u['profiles'] as Map<String, dynamic>? ?? {};

          final name = (profile['full_name'] ?? profile['username'] ?? 'Unknown').toString();
          final avatar = profile['avatar_url'];
          final isShadowbanned = u['is_shadowbanned'] == true;
          final isBanned = u['is_banned'] == true;
          final role = u['role'] ?? 'user';

          final firstLetter = name.isNotEmpty ? name[0].toUpperCase() : '?';

          Color statusColor = Colors.green;
          String statusText = 'Активен';
          if (isBanned) { statusColor = Colors.redAccent; statusText = 'ЗАБАНЕН'; }
          else if (isShadowbanned) { statusColor = Colors.orangeAccent; statusText = 'SHADOWBAN'; }

          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: statusColor.withValues(alpha: 0.5)),
            ),
            child: ListTile(
              onTap: () => _openUserCard(u),
              leading: CircleAvatar(
                radius: 20,
                backgroundColor: primary.withValues(alpha: 0.15),
                backgroundImage: (avatar != null && avatar.toString().isNotEmpty) ? CachedNetworkImageProvider(avatar.toString()) : null,
                child: (avatar == null || avatar.toString().isEmpty) ? Text(firstLetter, style: TextStyle(color: primary)) : null,
              ),
              title: Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              subtitle: Text('@${profile['username'] ?? '?'} · $role', style: TextStyle(color: primary.withValues(alpha: 0.6), fontSize: 11)),
              trailing: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: statusColor.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(4)),
                child: Text(statusText, style: TextStyle(color: statusColor, fontSize: 10, fontWeight: FontWeight.bold)),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════
// ЭКРАН ДЕТАЛЬНОЙ МОДЕРАЦИИ
// ═══════════════════════════════════════════════════════════════════════

class UserModerationDetailScreen extends StatefulWidget {
  final Map<String, dynamic> user;
  final VoidCallback onRefresh;
  const UserModerationDetailScreen({super.key, required this.user, required this.onRefresh});

  @override
  State<UserModerationDetailScreen> createState() => _UserModerationDetailScreenState();
}

class _UserModerationDetailScreenState extends State<UserModerationDetailScreen> {
  final _supabase = Supabase.instance.client;
  final _admin = AdminService();
  List<Map<String, dynamic>> _bans = [];
  List<Map<String, dynamic>> _chats = [];
  bool _loadingData = true;
  bool _actionLoading = false;

  String get _userId => widget.user['user_id'].toString();
  bool get _isBanned => widget.user['is_banned'] == true;
  bool get _isShadowbanned => widget.user['is_shadowbanned'] == true;

  @override
  void initState() {
    super.initState();
    _loadHistoryAndChats();
  }

  Future<void> _loadHistoryAndChats() async {
    setState(() => _loadingData = true);
    try {
      final bansRes = await _supabase
          .from('bans')
          .select()
          .eq('user_id', _userId)
          .order('starts_at', ascending: false)
          .limit(20);
      _bans = List<Map<String, dynamic>>.from(bansRes);

      final partsRes = await _supabase.from('chat_participants').select('chat_id').eq('user_id', _userId);
      final chatIds = (partsRes as List).map((e) => e['chat_id'].toString()).toList();

      if (chatIds.isNotEmpty) {
        final chatsRes = await _supabase.from('chats').select('id, title, type').inFilter('id', chatIds);
        _chats = List<Map<String, dynamic>>.from(chatsRes);
      } else {
        _chats = [];
      }
    } catch (e) {
      debugPrint('SYS// Moderation data load error: $e');
    } finally {
      if (mounted) setState(() => _loadingData = false);
    }
  }

  Future<void> _changeRole(String newRole) async {
    setState(() => _actionLoading = true);
    try {
      await _admin.setUserRole(targetUserId: _userId, newRole: newRole);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Роль изменена на $newRole'), backgroundColor: Colors.green));
        Navigator.pop(context);
        widget.onRefresh();
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка: $e'), backgroundColor: Colors.redAccent));
    } finally {
      if (mounted) setState(() => _actionLoading = false);
    }
  }

  Future<void> _banUser() async {
    final reasonCtrl = TextEditingController();
    final daysCtrl = TextEditingController(text: '0');

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text('Забанить?', style: TextStyle(color: Colors.redAccent)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: reasonCtrl, decoration: const InputDecoration(hintText: 'Причина')),
            const SizedBox(height: 8),
            TextField(controller: daysCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(hintText: 'Дней (0 = навсегда)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Забанить', style: TextStyle(color: Colors.redAccent))),
        ],
      ),
    );

    if (result != true) return;
    setState(() => _actionLoading = true);
    try {
      final days = int.tryParse(daysCtrl.text.trim()) ?? 0;
      await _admin.banUser(
        userId: _userId,
        reason: reasonCtrl.text.trim(),
        duration: days > 0 ? Duration(days: days) : null,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Забанен'), backgroundColor: Colors.redAccent));
        Navigator.pop(context);
        widget.onRefresh();
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка: $e'), backgroundColor: Colors.redAccent));
    } finally {
      if (mounted) setState(() => _actionLoading = false);
    }
  }

  Future<void> _unbanUser() async {
    setState(() => _actionLoading = true);
    try {
      await _admin.unbanUser(_userId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Разбанен'), backgroundColor: Colors.green));
        Navigator.pop(context);
        widget.onRefresh();
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка: $e'), backgroundColor: Colors.redAccent));
    } finally {
      if (mounted) setState(() => _actionLoading = false);
    }
  }

  Future<void> _toggleShadowban() async {
    final next = !_isShadowbanned;
    setState(() => _actionLoading = true);
    try {
      await _supabase.rpc('admin_set_shadowban', params: {
        'p_target_id': _userId,
        'p_enabled': next,
      });
      if (!mounted) return;
      setState(() => widget.user['is_shadowbanned'] = next);
      widget.onRefresh();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(next ? 'Shadowban включён' : 'Shadowban снят'),
        backgroundColor: next ? Colors.orangeAccent : Colors.green,
      ));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Ошибка: $e'),
          backgroundColor: Colors.redAccent,
        ));
      }
    } finally {
      if (mounted) setState(() => _actionLoading = false);
    }
  }

  void _pickRole() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(padding: EdgeInsets.all(16), child: Text('Выдать роль', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
            _roleTile(ctx, 'admin_1', 'Админ 1 ур.'),
            _roleTile(ctx, 'admin_2', 'Админ 2 ур.'),
            _roleTile(ctx, 'admin_3', 'Админ 3 ур.'),
            _roleTile(ctx, 'admin_4', 'Админ 4 ур.'),
            _roleTile(ctx, 'admin_5', 'Админ 5 ур.'),
            _roleTile(ctx, 'moderator', 'Модератор'),
            _roleTile(ctx, 'user', 'Снять привилегии'),
          ],
        ),
      ),
    );
  }

  Widget _roleTile(BuildContext ctx, String role, String label) {
    return ListTile(
      title: Text(label, style: const TextStyle(color: Colors.white)),
      onTap: () { Navigator.pop(ctx); _changeRole(role); },
    );
  }

  void _openReports() {
    // Теперь открывается настоящий экран жалоб
    Navigator.push(context, MaterialPageRoute(builder: (_) => const AdminReportsScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;
    final bg = theme.backgroundColor;

    final profile = widget.user['profiles'] as Map<String, dynamic>? ?? {};
    final name = (profile['full_name'] ?? profile['username'] ?? 'Unknown').toString();

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: surface,
        title: Text('// КАРТОЧКА', style: TextStyle(color: primary, fontFamily: 'monospace', fontWeight: FontWeight.bold)),
        iconTheme: IconThemeData(color: primary),
      ),
      body: _loadingData
          ? Center(child: CircularProgressIndicator(color: primary))
          : ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 30,
                backgroundColor: primary.withValues(alpha: 0.15),
                backgroundImage: (profile['avatar_url'] != null && profile['avatar_url'].toString().isNotEmpty) ? CachedNetworkImageProvider(profile['avatar_url']) : null,
                child: (profile['avatar_url'] == null || profile['avatar_url'].toString().isEmpty) ? Text(name.isNotEmpty ? name[0].toUpperCase() : '?', style: TextStyle(color: primary, fontSize: 24)) : null,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                    Text('@${profile['username'] ?? '?'} · ${_userId.substring(0, 8)}', style: TextStyle(color: primary.withValues(alpha: 0.6), fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          if (_actionLoading)
            Center(child: CircularProgressIndicator(color: primary))
          else
            Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: _isShadowbanned ? Colors.grey : Colors.orangeAccent, foregroundColor: Colors.black),
                        icon: const Icon(Icons.visibility_off, size: 18),
                        label: Text(_isShadowbanned ? 'СНЯТЬ ШБ' : 'SHADOWBAN', style: const TextStyle(fontSize: 11)),
                        onPressed: _actionLoading ? null : _toggleShadowban,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                            backgroundColor: _isBanned ? Colors.green : Colors.redAccent,
                            foregroundColor: Colors.white
                        ),
                        icon: Icon(_isBanned ? Icons.lock_open : Icons.block, size: 18),
                        label: Text(_isBanned ? 'РАЗБАНИТЬ' : 'ЗАБАНИТЬ', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        onPressed: _isBanned ? _unbanUser : _banUser,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(foregroundColor: primary, side: BorderSide(color: primary)),
                        icon: const Icon(Icons.shield, size: 18),
                        label: const Text('ВЫДАТЬ РОЛЬ', style: TextStyle(fontSize: 11)),
                        onPressed: _pickRole,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(foregroundColor: Colors.orangeAccent, side: const BorderSide(color: Colors.orangeAccent)),
                        icon: const Icon(Icons.flag, size: 18),
                        label: const Text('ЖАЛОБЫ', style: TextStyle(fontSize: 11)),
                        onPressed: _openReports,
                      ),
                    ),
                  ],
                ),
              ],
            ),

          const SizedBox(height: 24),

          Text('// ЧАТЫ ПОЛЬЗОВАТЕЛЯ', style: TextStyle(color: primary, fontFamily: 'monospace', fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (_chats.isEmpty) const Text('Нет чатов', style: TextStyle(color: Colors.grey))
          else ..._chats.map((c) => Container(
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(8), border: Border.all(color: primary.withValues(alpha: 0.2))),
            child: ListTile(
              leading: Icon(c['type'] == 'channel' ? Icons.campaign : Icons.group, color: primary),
              title: Text(c['title'] ?? 'Без названия', style: const TextStyle(color: Colors.white, fontSize: 13)),
            ),
          )),

          const SizedBox(height: 24),
          Text('// ИСТОРИЯ БАНОВ', style: TextStyle(color: primary, fontFamily: 'monospace', fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (_bans.isEmpty) const Text('Банов не было', style: TextStyle(color: Colors.grey))
          else ..._bans.map((b) => Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.redAccent.withValues(alpha: 0.3))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(b['reason'] ?? 'Без причины', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                Text('До: ${b['ends_at'] ?? 'Навсегда'}', style: const TextStyle(color: Colors.grey, fontSize: 10)),
              ],
            ),
          )),
        ],
      ),
    );
  }
}

// ❌ Я УДАЛИЛ ЗАГЛУШКУ AdminReportsScreen ОТСЮДА,
// чтобы не было конфликта имен (ambiguous_import) с настоящим файлом admin_reports_screen.dart