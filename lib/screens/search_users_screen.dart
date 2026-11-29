import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ather_messenger/screens/chat_screen.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

class SearchUsersScreen extends StatefulWidget {
  final bool isRussian;
  final VoidCallback onLanguageToggle;

  const SearchUsersScreen({
    super.key,
    this.isRussian = true,
    required this.onLanguageToggle,
  });

  @override
  State<SearchUsersScreen> createState() => _SearchUsersScreenState();
}

class _SearchUsersScreenState extends State<SearchUsersScreen> {
  final _supabase = Supabase.instance.client;
  final _searchCtrl = TextEditingController();

  Timer? _debounce;
  List<Map<String, dynamic>> _results = [];
  bool _isLoading = false;
  bool _searched = false;

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchCtrl.removeListener(_onSearchChanged);
    _searchCtrl.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _onSearchChanged() {
    _debounce?.cancel();
    final q = _searchCtrl.text.trim();
    if (q.length < 2) {
      setState(() {
        _results = [];
        _searched = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 400), () => _search(q));
  }

  Future<void> _search(String query) async {
    setState(() => _isLoading = true);
    try {
      // Поддерживаем поиск по @username, #number и просто по username/full_name
      String cleanQuery = query;
      final lower = query.toLowerCase();

      if (lower.startsWith('#')) {
        // Поиск по user_number
        final numStr = query.substring(1).trim();
        final number = int.tryParse(numStr);
        if (number != null) {
          final res = await _supabase
              .from('profiles')
              .select('id, username, full_name, avatar_url, user_number, is_premium, is_verified')
              .eq('user_number', number)
              .limit(20);
          _setResults(List<Map<String, dynamic>>.from(res as List));
          return;
        }
      } else if (cleanQuery.startsWith('@')) {
        cleanQuery = cleanQuery.substring(1);
      }

      final res = await _supabase.rpc('search_users', params: {
        'p_query': cleanQuery,
        'p_limit': 30,
      });

      _setResults(List<Map<String, dynamic>>.from(res as List));
    } catch (e) {
      debugPrint('SYS// SEARCH: error: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
          _searched = true;
        });
      }
    }
  }

  void _setResults(List<Map<String, dynamic>> list) {
    if (!mounted) return;
    setState(() {
      _results = list;
      _isLoading = false;
      _searched = true;
    });
  }

  Future<void> _openChatWith(Map<String, dynamic> user) async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return;
    if (user['id'] == uid) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Это ваш профиль')),
      );
      return;
    }

    try {
      final rpcRes = await _supabase.rpc(
        'find_or_create_direct_chat',
        params: {'p_user_id': user['id']},
      );
      final chatId = rpcRes?.toString();
      if (chatId == null || chatId.isEmpty) {
        throw Exception('Не удалось создать чат');
      }

      if (!mounted) return;
      await Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            chatId: chatId,
            chatTitle: (user['full_name'] ?? '@${user['username']}').toString(),
            chatAvatarUrl: user['avatar_url']?.toString(),
            chatType: 'direct',
            recipientId: user['id']?.toString(),
          ),
        ),
      );
    } catch (e) {
      debugPrint('SYS// SEARCH: open chat error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ошибка: $e')),
        );
      }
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
        title: TextField(
          controller: _searchCtrl,
          autofocus: true,
          style: TextStyle(color: primary, fontFamily: 'monospace', fontSize: 14),
          decoration: InputDecoration(
            hintText: '@username, #номер или имя',
            hintStyle: TextStyle(color: primary.withValues(alpha: 0.4), fontSize: 13),
            border: InputBorder.none,
          ),
        ),
        actions: [
          if (_isLoading)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: primary),
                ),
              ),
            ),
        ],
      ),
      body: _buildBody(primary, surface),
    );
  }

  Widget _buildBody(Color primary, Color surface) {
    if (!_searched && _searchCtrl.text.trim().length < 2) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.person_search,
                  color: primary.withValues(alpha: 0.55), size: 56),
              const SizedBox(height: 14),
              Text(
                '// ПОИСК ЛЮДЕЙ',
                style: TextStyle(
                  color: primary.withValues(alpha: 0.7),
                  fontFamily: 'monospace',
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Введите @username, #номер\nили имя пользователя',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: primary.withValues(alpha: 0.4),
                  fontSize: 11,
                  fontFamily: 'monospace',
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_searched && _results.isEmpty && !_isLoading) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.search_off,
                  color: primary.withValues(alpha: 0.55), size: 56),
              const SizedBox(height: 14),
              Text(
                '// НИЧЕГО НЕ НАЙДЕНО',
                style: TextStyle(
                  color: primary.withValues(alpha: 0.65),
                  fontFamily: 'monospace',
                  fontSize: 12,
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _results.length,
      itemBuilder: (_, i) {
        final u = _results[i];
        final username = (u['username'] ?? '').toString();
        final fullName = (u['full_name'] ?? '').toString();
        final avatar = u['avatar_url']?.toString();
        final userNumber = u['user_number'];
        final isPremium = u['is_premium'] == true;
        final isVerified = u['is_verified'] == true;

        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: surface,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _openChatWith(u),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: primary.withValues(alpha: 0.16)),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: primary.withValues(alpha: 0.15),
                      backgroundImage: (avatar != null && avatar.isNotEmpty)
                          ? CachedNetworkImageProvider(avatar)
                          : null,
                      child: (avatar == null || avatar.isEmpty)
                          ? Text(
                        username.isNotEmpty
                            ? username[0].toUpperCase()
                            : '?',
                        style: TextStyle(
                            color: primary,
                            fontSize: 16,
                            fontWeight: FontWeight.w700),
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
                                  '@$username',
                                  style: TextStyle(
                                    color: primary,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    fontFamily: 'monospace',
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (isVerified) ...[
                                const SizedBox(width: 4),
                                Icon(Icons.verified,
                                    color: primary, size: 13),
                              ],
                              if (isPremium) ...[
                                const SizedBox(width: 4),
                                Icon(Icons.workspace_premium,
                                    color: primary, size: 13),
                              ],
                            ],
                          ),
                          if (fullName.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                fullName,
                                style: const TextStyle(
                                    color: Colors.white70, fontSize: 12),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          if (userNumber != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                '#$userNumber',
                                style: TextStyle(
                                  color: primary.withValues(alpha: 0.5),
                                  fontSize: 10,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Icon(Icons.chat_bubble_outline,
                        color: primary.withValues(alpha: 0.65), size: 20),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}