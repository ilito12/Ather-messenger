import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ather_messenger/services/admin_service.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

class AdminRolesScreen extends StatefulWidget {
  const AdminRolesScreen({super.key});
  @override
  State<AdminRolesScreen> createState() => _AdminRolesScreenState();
}

class _AdminRolesScreenState extends State<AdminRolesScreen> {
  final _admin = AdminService();
  final _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _users = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      // ✅ Запрос идет через Edge Function, чтобы обойти RLS
      final list = await _admin.getAllRoles();
      final q = _searchCtrl.text.trim().toLowerCase();
      final filtered = q.isEmpty ? list : list.where((u) {
        final p = u['profiles'] as Map? ?? {};
        return (p['username'] ?? '').toString().toLowerCase().contains(q) ||
            (p['full_name'] ?? '').toString().toLowerCase().contains(q);
      }).toList();

      if (!mounted) return;
      setState(() { _users = filtered; _loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; _error = e.toString(); });
    }
  }

  Future<void> _setRole(Map<String, dynamic> u) async {
    final userId = u['user_id'].toString();
    final current = u['role'].toString();
    final newRole = await _pickRole(current);
    if (newRole == null || newRole == current) return;
    try {
      await _admin.setUserRole(targetUserId: userId, newRole: newRole);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Роль изменена на: $newRole'), backgroundColor: Colors.green));
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.redAccent));
    }
  }

  Future<String?> _pickRole(String current) async {
    const roles = ['root', 'admin_1', 'admin_2', 'admin_3', 'admin_4', 'admin_5', 'moderator', 'beta_tester', 'user'];
    return showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Выберите роль', style: TextStyle(color: Colors.white)),
        backgroundColor: const Color(0xFF1E1E1E),
        children: roles.map((r) => SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, r),
          child: Text(r, style: TextStyle(color: r == current ? Colors.green : Colors.white, fontWeight: r == current ? FontWeight.bold : FontWeight.normal)),
        )).toList(),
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
        title: Text('// РОЛИ', style: TextStyle(color: primary, fontFamily: 'monospace', fontWeight: FontWeight.w700)),
        actions: [IconButton(icon: Icon(Icons.refresh, color: primary), onPressed: _load)],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            controller: _searchCtrl,
            onSubmitted: (_) => _load(),
            style: TextStyle(color: Colors.white, fontFamily: 'monospace'),
            decoration: InputDecoration(
              hintText: 'Поиск юзера...',
              hintStyle: TextStyle(color: Colors.white24, fontFamily: 'monospace'),
              prefixIcon: Icon(Icons.search, color: primary.withValues(alpha: 0.7)),
              suffixIcon: IconButton(icon: Icon(Icons.arrow_forward, color: primary.withValues(alpha: 0.7)), onPressed: _load),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: primary.withValues(alpha: 0.3))),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: primary)),
            ),
          ),
        ),
        Expanded(
          child: _loading
              ? Center(child: CircularProgressIndicator(color: primary))
              : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text('Ошибка:\n$_error', style: const TextStyle(color: Colors.redAccent), textAlign: TextAlign.center)))
              : _users.isEmpty
              ? Center(child: Text('// НЕТ ДАННЫХ', style: TextStyle(color: primary.withValues(alpha: 0.5), fontFamily: 'monospace')))
              : ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: _users.length,
            itemBuilder: (_, i) {
              final u = _users[i];
              final p = u['profiles'] as Map? ?? {};
              final name = p['full_name'] ?? p['username'] ?? u['user_id'].toString().substring(0, 8);
              final role = u['role']?.toString() ?? 'user';
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: primary.withValues(alpha: 0.15))),
                child: ListTile(
                  title: Text(name, style: const TextStyle(color: Colors.white, fontSize: 13, fontFamily: 'monospace')),
                  subtitle: Text(role, style: TextStyle(color: primary, fontSize: 11, fontFamily: 'monospace')),
                  trailing: Icon(Icons.edit, color: primary, size: 18),
                  onTap: () => _setRole(u),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}