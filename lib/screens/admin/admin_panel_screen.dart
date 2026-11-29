import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:ather_messenger/models/admin_models.dart';
import 'package:ather_messenger/services/admin_service.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

import 'admin_users_screen.dart';
import 'admin_chats_screen.dart';
import 'admin_promocodes_screen.dart';
import 'admin_moderation_screen.dart';
import 'admin_logs_screen.dart';
import 'admin_system_screen.dart';
import 'admin_live_map_screen.dart';
import 'admin_reports_screen.dart';
import 'admin_roles_screen.dart';
import 'admin_dashboard_screen.dart';

class AdminPanelScreen extends StatefulWidget {
  const AdminPanelScreen({super.key});

  @override
  State<AdminPanelScreen> createState() => _AdminPanelScreenState();
}

class _AdminPanelScreenState extends State<AdminPanelScreen> {
  final AdminService _admin = AdminService();
  bool _isLoading = true;
  Map<String, dynamic> _metrics = {};

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      await _admin.refreshCache();
      await _loadMetrics();
    } catch (e) {
      debugPrint('SYS// ADMIN: init error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _loadMetrics() async {
    try {
      final res = await _admin.getMetrics();
      if (mounted) setState(() => _metrics = res);
    } catch (e) {
      debugPrint('SYS// ADMIN: metrics load error: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;
    final bg = theme.backgroundColor;

    final role = _admin.role;
    final perms = _admin.permissions;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: surface,
        elevation: 0,
        iconTheme: IconThemeData(color: primary),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '// ADMIN',
              style: TextStyle(color: primary, fontWeight: FontWeight.bold, letterSpacing: 1.4),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: role.color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(3),
                border: Border.all(color: role.color, width: 1.5),
              ),
              child: Text(
                role.label,
                style: TextStyle(
                  color: role.color,
                  fontSize: 9,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.1,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.refresh, color: primary),
            onPressed: () async {
              setState(() => _isLoading = true);
              await _init();
            },
          ),
        ],
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: primary))
          : role == AdminRole.unknown
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.shield_outlined, color: primary, size: 48),
                    const SizedBox(height: 14),
                    Text(
                      'Не удалось определить права администратора.\n'
                      'Проверьте интернет и повторите.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: primary.withValues(alpha: 0.8), fontSize: 12),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: () async {
                        setState(() => _isLoading = true);
                        await _init();
                      },
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('ПОВТОРИТЬ'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primary,
                        foregroundColor: Colors.black,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
        color: primary,
        backgroundColor: surface,
        onRefresh: () async => await _init(),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // ── КАРТОЧКА ПРОФИЛЯ ──
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: role.color.withValues(alpha: 0.4), width: 1.5),
              ),
              child: Row(
                children: [
                  Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      color: role.color.withValues(alpha: 0.15),
                      border: Border.all(color: role.color, width: 2),
                    ),
                    child: Icon(Icons.admin_panel_settings, color: role.color, size: 26),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _roleTitle(role),
                          style: TextStyle(color: primary, fontSize: 15, fontWeight: FontWeight.bold, letterSpacing: 0.6),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Уровень доступа: ${role.level}',
                          style: const TextStyle(color: Colors.grey, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  if (role.isRoot)
                    IconButton(
                      icon: Icon(Icons.group_add, color: primary),
                      tooltip: 'Выдать роль',
                      onPressed: () => _push(const AdminRolesScreen()),
                    ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // ── БЫСТРАЯ СТАТИСТИКА ──
            _sectionHeader('// СТАТИСТИКА', primary),
            Row(
              children: [
                Expanded(child: _miniStat('Юзеры', _metrics['users_total'], primary, surface)),
                const SizedBox(width: 10),
                Expanded(child: _miniStat('Жалобы', _metrics['reports_pending'], const Color(0xFFFFBB44), surface)),
                const SizedBox(width: 10),
                Expanded(child: _miniStat('Чаты', _metrics['chats_total'], const Color(0xFF2196F3), surface)),
              ],
            ),

            const SizedBox(height: 20),
            _sectionHeader('// УПРАВЛЕНИЕ', primary),

            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 1.05,
              children: [
                _card(
                  icon: Icons.dashboard_customize,
                  title: 'Дашборд',
                  subtitle: 'Метрики · График · Бэкап',
                  color: const Color(0xFF00BCD4),
                  enabled: role.isRoot || role.isAdmin,
                  onTap: () => _push(const AdminDashboardScreen()),
                  primary: primary,
                  surface: surface,
                ),
                _card(
                  icon: Icons.people_alt,
                  title: 'Пользователи',
                  subtitle: 'Баны · Premium',
                  color: const Color(0xFF4CAF50),
                  enabled: perms.canBanUsers || perms.canGivePremium,
                  onTap: () => _push(const AdminUsersScreen()),
                  primary: primary,
                  surface: surface,
                ),
                _card(
                  icon: Icons.gavel,
                  title: 'Модерация',
                  subtitle: 'Shadowban · Карточки',
                  color: const Color(0xFFFF8C00),
                  enabled: perms.canModeratePosts || perms.canBanUsers,
                  onTap: () => _push(const AdminModerationScreen()),
                  primary: primary,
                  surface: surface,
                ),
                _card(
                  icon: Icons.flag,
                  title: 'Жалобы',
                  subtitle: 'Репорты · Очередь',
                  color: const Color(0xFFFF7043),
                  enabled: perms.canViewLogs || role.isRoot || role.isModerator,
                  onTap: () => _push(const AdminReportsScreen()),
                  primary: primary,
                  surface: surface,
                ),
                _card(
                  icon: Icons.admin_panel_settings,
                  title: 'Выдать роль',
                  subtitle: 'Админы · Модеры',
                  color: const Color(0xFF7E57C2),
                  enabled: role.isRoot || perms.canAssignRoles,
                  onTap: () => _push(const AdminRolesScreen()),
                  primary: primary,
                  surface: surface,
                ),
                _card(
                  icon: Icons.forum,
                  title: 'Чаты',
                  subtitle: 'Все чаты · Вход',
                  color: const Color(0xFF2196F3),
                  enabled: perms.canJoinAnyChat || perms.canDeleteChats,
                  onTap: () => _push(const AdminChatsScreen()),
                  primary: primary,
                  surface: surface,
                ),
                _card(
                  icon: Icons.local_offer,
                  title: 'Промокоды',
                  subtitle: 'Создать · Revoke',
                  color: const Color(0xFFFFC107),
                  enabled: perms.canCreatePromocodes,
                  onTap: () => _push(const AdminPromocodesScreen()),
                  primary: primary,
                  surface: surface,
                ),
                _card(
                  icon: Icons.my_location,
                  title: 'Live Radar',
                  subtitle: 'IP · Геолокация',
                  color: const Color(0xFF00E5FF),
                  enabled: role.isRoot || perms.canViewLogs,
                  onTap: () => _push(const AdminLiveMapScreen()),
                  primary: primary,
                  surface: surface,
                ),
                _card(
                  icon: Icons.history,
                  title: 'Логи',
                  subtitle: 'Действия админов',
                  color: const Color(0xFF9C27B0),
                  enabled: perms.canViewLogs,
                  onTap: () => _push(const AdminLogsScreen()),
                  primary: primary,
                  surface: surface,
                ),
                _card(
                  icon: Icons.settings_suggest,
                  title: 'Система',
                  subtitle: 'Рассылки · Флаги',
                  color: const Color(0xFFE91E63),
                  enabled: role.isRoot,
                  onTap: () => _push(const AdminSystemScreen()),
                  primary: primary,
                  surface: surface,
                ),
              ],
            ),

            const SizedBox(height: 20),
            _sectionHeader('// ПРАВА', primary),
            _permissionsBlock(perms, primary, surface),
          ],
        ),
      ),
    );
  }

  void _push(Widget screen) => Navigator.push(context, MaterialPageRoute(builder: (_) => screen));

  String _roleTitle(AdminRole role) {
    switch (role) {
      case AdminRole.root: return 'ВЛАДЕЛЕЦ · ROOT';
      case AdminRole.admin1: return 'АДМИН · 1 УРОВЕНЬ';
      case AdminRole.admin2: return 'АДМИН · 2 УРОВЕНЬ';
      case AdminRole.admin3: return 'АДМИН · 3 УРОВЕНЬ';
      case AdminRole.admin4: return 'АДМИН · 4 УРОВЕНЬ';
      case AdminRole.admin5: return 'АДМИН · 5 УРОВЕНЬ';
      case AdminRole.moderator: return 'МОДЕРАТОР';
      default: return 'ПОЛЬЗОВАТЕЛЬ';
    }
  }

  Widget _sectionHeader(String title, Color primary) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 10, top: 4),
      child: Text(title, style: TextStyle(color: primary.withValues(alpha: 0.7), fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1.4)),
    );
  }

  Widget _miniStat(String label, dynamic value, Color color, Color surface) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
      decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: color.withValues(alpha: 0.3))),
      child: Column(
        children: [
          Text('${value ?? '—'}', style: TextStyle(color: color, fontSize: 18, fontWeight: FontWeight.bold, fontFamily: 'monospace')),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(color: Colors.grey, fontSize: 10)),
        ],
      ),
    );
  }

  Widget _card({
    required IconData icon, required String title, required String subtitle,
    required Color color, required bool enabled, required VoidCallback onTap,
    required Color primary, required Color surface,
  }) {
    return Material(
      color: surface, borderRadius: BorderRadius.circular(14), elevation: enabled ? 2 : 0, shadowColor: color.withValues(alpha: 0.15),
      child: InkWell(
        borderRadius: BorderRadius.circular(14), onTap: enabled ? onTap : null,
        child: Opacity(
          opacity: enabled ? 1.0 : 0.4,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: enabled ? color.withValues(alpha: 0.5) : Colors.white.withValues(alpha: 0.1), width: 1.5)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(width: 40, height: 40, decoration: BoxDecoration(color: color.withValues(alpha: 0.15), border: Border.all(color: color, width: 1.6)), child: Icon(icon, color: color, size: 20)),
                const Spacer(),
                Text(title, style: TextStyle(color: primary, fontSize: 13, fontWeight: FontWeight.bold, letterSpacing: 0.5), maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(subtitle, style: const TextStyle(color: Colors.grey, fontSize: 10, height: 1.2), maxLines: 2, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _permissionsBlock(AdminPermissions perms, Color primary, Color surface) {
    final rows = <MapEntry<String, bool>>[
      MapEntry('Банить пользователей', perms.canBanUsers),
      MapEntry('Банить админов', perms.canBanAdmins),
      MapEntry('Удалять чужие чаты', perms.canDeleteChats),
      MapEntry('Входить в любой чат', perms.canJoinAnyChat),
      MapEntry('Выдавать Premium', perms.canGivePremium),
      MapEntry('Создавать промокоды', perms.canCreatePromocodes),
      MapEntry('Смотреть логи', perms.canViewLogs),
      MapEntry('Модерировать посты', perms.canModeratePosts),
      MapEntry('Назначать роли', perms.canAssignRoles),
    ];

    return Container(
      decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: primary.withValues(alpha: 0.15))),
      child: Column(
        children: rows.map((row) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(border: row == rows.last ? null : Border(bottom: BorderSide(color: Colors.white.withValues(alpha: 0.05)))),
            child: Row(
              children: [
                Icon(row.value ? Icons.check_circle : Icons.cancel, color: row.value ? primary : Colors.grey.shade700, size: 18),
                const SizedBox(width: 10),
                Expanded(child: Text(row.key, style: TextStyle(color: row.value ? Colors.white : Colors.grey, fontSize: 12))),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}