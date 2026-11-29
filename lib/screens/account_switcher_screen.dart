import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/services/account_manager.dart';
import 'package:ather_messenger/screens/auth_screen.dart';
import 'package:ather_messenger/screens/dialogs_screen.dart';

class AccountSwitcherSheet extends StatefulWidget {
  const AccountSwitcherSheet({super.key});

  @override
  State<AccountSwitcherSheet> createState() => _AccountSwitcherSheetState();
}

class _AccountSwitcherSheetState extends State<AccountSwitcherSheet> {
  final manager = AccountManager();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await manager.init();
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _switchTo(Map<String, dynamic> acc) async {
    Navigator.pop(context);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    final ok = await manager.switchAccount(acc['id']?.toString() ?? '');

    if (context.mounted) Navigator.pop(context); // лоадер

    if (ok && context.mounted) {
      // SYS//: сессия нового user_id уже установлена — сразу в чаты.
      // DialogsScreen заново поднимет кэш и realtime для нового пользователя.
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const DialogsScreen()),
        (route) => false,
      );
    } else if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Не удалось переключить аккаунт — войдите заново'),
        ),
      );
    }
  }

  Future<void> _remove(Map<String, dynamic> acc) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF15181D),
        title: const Text('Удалить аккаунт?',
            style: TextStyle(color: Colors.white, fontSize: 15)),
        content: Text(
          '${acc['email'] ?? ''} будет удалён с этого устройства.',
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена', style: TextStyle(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить',
                style: TextStyle(color: Color(0xFFFF6B7A))),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await manager.removeAccount(acc['id']?.toString() ?? '');
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;
    final currentUserId = Supabase.instance.client.auth.currentUser?.id;

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40, height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '// АККАУНТЫ',
              style: TextStyle(
                color: primary,
                fontFamily: 'monospace',
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 16),

            if (_loading)
              Padding(
                padding: const EdgeInsets.all(24),
                child: CircularProgressIndicator(color: primary),
              )
            else if (manager.accounts.isEmpty)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  'Сохранённых аккаунтов нет',
                  style: TextStyle(color: Colors.grey, fontSize: 12),
                ),
              )
            else
              ...manager.accounts.map((acc) {
                final isActive = acc['id'] == currentUserId;
                final username = acc['username'] ?? acc['email'] ?? 'Аккаунт';
                final avatarUrl = acc['avatar_url'] as String?;
                final isGoogle =
                    (acc['auth_provider']?.toString() ?? '') == 'google';

                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: primary.withValues(alpha: 0.15),
                    backgroundImage: (avatarUrl != null && avatarUrl.isNotEmpty)
                        ? CachedNetworkImageProvider(avatarUrl)
                        : null,
                    child: (avatarUrl == null || avatarUrl.isEmpty)
                        ? Text(username.toString()[0].toUpperCase(),
                            style: TextStyle(color: primary))
                        : null,
                  ),
                  title: Row(
                    children: [
                      Expanded(
                        child: Text('@$username',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold)),
                      ),
                      Container(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: primary.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          isGoogle ? 'GOOGLE' : 'EMAIL',
                          style: TextStyle(
                            color: primary,
                            fontFamily: 'monospace',
                            fontSize: 9,
                          ),
                        ),
                      ),
                    ],
                  ),
                  subtitle: Text(acc['email'] ?? '',
                      style: const TextStyle(color: Colors.grey, fontSize: 12)),
                  trailing: isActive
                      ? Icon(Icons.check_circle, color: primary)
                      : IconButton(
                          tooltip: 'Убрать',
                          icon: Icon(Icons.close,
                              size: 18,
                              color: Colors.grey.withValues(alpha: 0.6)),
                          onPressed: () => _remove(acc),
                        ),
                  onTap: isActive ? null : () => _switchTo(acc),
                );
              }),

            const Divider(color: Colors.white10),

            ListTile(
              leading: Icon(Icons.add, color: primary),
              title: Text('Добавить аккаунт', style: TextStyle(color: primary)),
              onTap: () async {
                // SYS//: сохраняем текущий аккаунт перед выходом.
                await manager.saveCurrentSession();

                if (context.mounted) Navigator.pop(context);
                await Supabase.instance.client.auth
                    .signOut(scope: SignOutScope.local);

                if (context.mounted) {
                  Navigator.of(context).pushAndRemoveUntil(
                    MaterialPageRoute(builder: (_) => const AuthScreen()),
                        (route) => false,
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}
