import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:ather_messenger/services/admin_service.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

class AdminLogsScreen extends StatefulWidget {
  const AdminLogsScreen({super.key});
  @override
  State<AdminLogsScreen> createState() => _AdminLogsScreenState();
}

class _AdminLogsScreenState extends State<AdminLogsScreen> {
  final AdminService _admin = AdminService();
  List<Map<String, dynamic>> _logs = [];
  List<Map<String, dynamic>> _filtered = [];
  bool _loading = true;
  String _filter = 'all'; // all | ban | role | report | premium | chat | promo | system

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final res = await _admin.listLogs(limit: 300);
    if (!mounted) return;
    setState(() {
      _logs = res;
      _applyFilter();
      _loading = false;
    });
  }

  void _applyFilter() {
    if (_filter == 'all') {
      _filtered = List.of(_logs);
      return;
    }
    _filtered = _logs.where((l) {
      final a = (l['action']?.toString() ?? '').toLowerCase();
      switch (_filter) {
        case 'ban':
          return a.contains('ban');
        case 'role':
          return a.contains('role') || a.contains('impersonate');
        case 'report':
          return a.contains('report');
        case 'premium':
          return a.contains('premium');
        case 'chat':
          return a.contains('chat');
        case 'promo':
          return a.contains('promo');
        case 'system':
          return a.contains('sentinel') ||
              a.contains('feature') ||
              a.contains('broadcast') ||
              a.contains('metric') ||
              a.contains('flag');
        default:
          return true;
      }
    }).toList();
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
        title: Text(
          '// ЛОГИ  (${_filtered.length}/${_logs.length})',
          style: TextStyle(
            color: primary,
            fontFamily: 'monospace',
            fontWeight: FontWeight.bold,
            letterSpacing: 1.2,
            fontSize: 14,
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.refresh, color: primary),
            onPressed: _load,
          ),
        ],
      ),
      body: Column(
        children: [
          // ── ФИЛЬТР ────────────────────────────────────────
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: [
                _chip('all', 'ВСЕ', primary, surface),
                _chip('ban', 'БАНЫ', primary, surface),
                _chip('role', 'РОЛИ', primary, surface),
                _chip('report', 'ЖАЛОБЫ', primary, surface),
                _chip('premium', 'PREMIUM', primary, surface),
                _chip('chat', 'ЧАТЫ', primary, surface),
                _chip('promo', 'ПРОМО', primary, surface),
                _chip('system', 'СИСТЕМА', primary, surface),
              ],
            ),
          ),

          // ── СПИСОК ────────────────────────────────────────
          Expanded(
            child: _loading
                ? Center(child: CircularProgressIndicator(color: primary))
                : _filtered.isEmpty
                ? Center(
              child: Text(
                '// ПУСТО',
                style: TextStyle(
                  color: primary.withValues(alpha: 0.5),
                  fontFamily: 'monospace',
                ),
              ),
            )
                : RefreshIndicator(
              color: primary,
              onRefresh: _load,
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
                itemCount: _filtered.length,
                itemBuilder: (_, i) =>
                    _tile(_filtered[i], primary, surface),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════
  //  CHIP
  // ═══════════════════════════════════════════════════════
  Widget _chip(String key, String label, Color primary, Color surface) {
    final selected = _filter == key;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.black : primary,
            fontFamily: 'monospace',
            fontSize: 10,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.6,
          ),
        ),
        selected: selected,
        selectedColor: primary,
        backgroundColor: surface,
        side: BorderSide(color: primary.withValues(alpha: 0.4)),
        onSelected: (_) {
          setState(() {
            _filter = key;
            _applyFilter();
          });
        },
      ),
    );
  }

  // ═══════════════════════════════════════════════════════
  //  TILE
  // ═══════════════════════════════════════════════════════
  Widget _tile(Map<String, dynamic> l, Color primary, Color surface) {
    final action = l['action']?.toString() ?? '';
    final target =
        l['target_user']?.toString() ?? l['target_id']?.toString() ?? '';
    final actor =
        l['moderator_id']?.toString() ?? l['actor_id']?.toString() ?? '';
    final chatId = l['chat_id']?.toString() ?? '';
    final messageId = l['message_id']?.toString() ?? '';
    final details = l['details'];
    final ts = l['created_at']?.toString() ?? '';

    final (icon, color, label) = _metaFor(action, primary);

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: surface,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _showDetails(l, primary, surface),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: color.withValues(alpha: 0.25)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Иконка
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    border: Border.all(color: color, width: 1.2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, color: color, size: 18),
                ),
                const SizedBox(width: 10),

                // Текст
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          letterSpacing: 0.6,
                          fontFamily: 'monospace',
                        ),
                      ),
                      if (actor.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            'actor: ${_short(actor)}',
                            style: const TextStyle(
                              color: Colors.grey,
                              fontSize: 9,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ),
                      if (target.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            '→ target: ${_short(target)}',
                            style: TextStyle(
                              color: primary.withValues(alpha: 0.7),
                              fontSize: 9,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ),
                      if (chatId.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            'chat: ${_short(chatId)}',
                            style: const TextStyle(
                              color: Colors.grey,
                              fontSize: 9,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ),
                      if (messageId.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            'msg: ${_short(messageId)}',
                            style: const TextStyle(
                              color: Colors.grey,
                              fontSize: 9,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ),
                      if (details is Map && details.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            details.entries
                                .take(3)
                                .map((e) => '${e.key}: ${e.value}')
                                .join(' · '),
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 9,
                              fontFamily: 'monospace',
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  ),
                ),

                // Время
                Text(
                  _fmt(ts),
                  style: const TextStyle(
                    color: Colors.grey,
                    fontSize: 9,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════
  //  ДЕТАЛИ (bottom sheet)
  // ═══════════════════════════════════════════════════════
  void _showDetails(
      Map<String, dynamic> l, Color primary, Color surface) {
    final action = l['action']?.toString() ?? '';
    final (icon, color, label) = _metaFor(action, primary);

    showModalBottomSheet(
      context: context,
      backgroundColor: surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: color, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: color,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close, color: primary),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const Divider(color: Colors.white12),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.6,
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    const JsonEncoder.withIndent('  ').convert(l),
                    style: const TextStyle(
                      color: Colors.white70,
                      fontFamily: 'monospace',
                      fontSize: 11,
                      height: 1.4,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════
  //  ХЕЛПЕРЫ
  // ═══════════════════════════════════════════════════════
  String _short(String id) {
    if (id.length <= 8) return id;
    return '${id.substring(0, 8)}…';
  }

  String _fmt(String iso) {
    try {
      final d = DateTime.parse(iso).toLocal();
      return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')} '
          '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return '';
    }
  }

  /// Возвращает (иконка, цвет, читаемый заголовок)
  (IconData, Color, String) _metaFor(String a, Color primary) {
    final low = a.toLowerCase();

    // ── БАНЫ ──────────────────────────────────────────────
    if (low == 'ban' || low.contains('ban_user')) {
      return (Icons.block, const Color(0xFFFF6B7A), 'БАН');
    }
    if (low.contains('unban')) {
      return (Icons.lock_open, const Color(0xFF4CAF50), 'РАЗБАН');
    }
    if (low.contains('shadowban')) {
      return (Icons.visibility_off, const Color(0xFFFF8C00), 'SHADOWBAN');
    }

    // ── РОЛИ ──────────────────────────────────────────────
    if (low.contains('assign_role') || low.contains('set_user_role')) {
      return (Icons.shield, const Color(0xFF7E57C2), 'РОЛЬ ИЗМЕНЕНА');
    }
    if (low.contains('impersonate')) {
      return (Icons.login, const Color(0xFFFFC107), 'IMPERSONATE');
    }

    // ── ЖАЛОБЫ ────────────────────────────────────────────
    if (low.contains('resolve_report')) {
      return (Icons.flag, const Color(0xFFFF7043), 'ЖАЛОБА РЕШЕНА');
    }
    if (low.contains('report')) {
      return (Icons.flag_outlined, const Color(0xFFFF7043), 'ЖАЛОБА');
    }

    // ── PREMIUM ───────────────────────────────────────────
    if (low.contains('premium')) {
      return (Icons.workspace_premium, const Color(0xFFFFC560), 'PREMIUM');
    }

    // ── ЧАТЫ ──────────────────────────────────────────────
    if (low.contains('chat')) {
      return (Icons.forum, const Color(0xFF2196F3), 'ЧАТ');
    }

    // ── ПРОМО ─────────────────────────────────────────────
    if (low.contains('promo')) {
      return (Icons.local_offer, const Color(0xFF00C853), 'ПРОМОКОД');
    }

    // ── РАССЫЛКА ──────────────────────────────────────────
    if (low.contains('broadcast')) {
      return (Icons.campaign, const Color(0xFFE91E63), 'РАССЫЛКА');
    }

    // ── СИСТЕМА ───────────────────────────────────────────
    if (low.contains('sentinel')) {
      return (Icons.cleaning_services, const Color(0xFF00BCD4), 'SENTINEL');
    }
    if (low.contains('feature') || low.contains('flag')) {
      return (Icons.toggle_on, const Color(0xFF9C27B0), 'FEATURE FLAG');
    }
    if (low.contains('metric')) {
      return (Icons.analytics, const Color(0xFF3F51B5), 'МЕТРИКИ');
    }

    // ── FALLBACK ──────────────────────────────────────────
    return (Icons.history, primary, a.toUpperCase());
  }
}