import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/services/channel_service.dart';
import 'package:ather_messenger/services/chat_service.dart';
import 'package:ather_messenger/services/db_service.dart';

class CommunityInfoScreen extends StatefulWidget {
  final String chatId;
  const CommunityInfoScreen({super.key, required this.chatId});

  @override
  State<CommunityInfoScreen> createState() => _CommunityInfoScreenState();
}

class _CommunityInfoScreenState extends State<CommunityInfoScreen>
    with SingleTickerProviderStateMixin {
  final SupabaseClient _supabase = Supabase.instance.client;
  final ChannelService _channelService = ChannelService();
  final ChatService _chatService = ChatService();
  final ImagePicker _picker = ImagePicker();

  late final TabController _tabController;

  bool _isLoading = true;
  bool _isSaving = false;

  Map<String, dynamic>? _chatData;
  List<Map<String, dynamic>> _participants = [];
  List<Map<String, dynamic>> _kicks = [];
  List<Map<String, dynamic>> _mutes = [];
  List<Map<String, dynamic>> _joinRequests = [];

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _descController = TextEditingController();

  // настройки
  bool _isPublic = false;
  bool _isChannel = false;
  bool _isGroup = false;
  bool _isBroadcast = false;
  bool _allowMembersInvite = false;
  bool _showViews = false;
  int _slowModeSec = 0;
  String? _username;
  bool _isVerified = false;

  // моя роль
  String _myRole = 'member';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging && mounted) setState(() {});
    });
    _loadAll();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  bool get _canModerate => _myRole == 'owner' || _myRole == 'admin' || _myRole == 'creator';
  bool get _isOwner => _myRole == 'owner' || _myRole == 'creator';
  bool get _canInvite => _canModerate || _allowMembersInvite;
  bool get _showRequestsTab => _canModerate || _joinRequests.isNotEmpty;

  // ═══════════════════════════════════════════════════════════════
  // LOAD
  // ═══════════════════════════════════════════════════════════════

  Future<void> _loadAll() async {
    if (mounted) setState(() => _isLoading = true);
    try {
      await _loadChat();
      await _loadParticipants();
      if (_canModerate) {
        await Future.wait([_loadKicks(), _loadMutes(), _loadJoinRequests()]);
      }
    } catch (e) {
      debugPrint('SYS//: community load error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _loadChat() async {
    final currentUserId = _supabase.auth.currentUser?.id;
    final chatRes = await _supabase
        .from('chats')
        .select()
        .eq('id', widget.chatId)
        .maybeSingle();
    if (chatRes == null) return;

    _chatData = Map<String, dynamic>.from(chatRes);
    _nameController.text = _chatData!['title'] ?? _chatData!['name'] ?? '';
    _descController.text = _chatData!['description'] ?? '';
    _isPublic = _chatData!['is_public'] ?? false;
    _username = _chatData!['username']?.toString();
    _slowModeSec = (_chatData!['slow_mode_sec'] ?? 0) as int;
    _isVerified = _chatData!['is_verified'] == true;
    _isBroadcast = _chatData!['is_broadcast'] == true;
    _allowMembersInvite = _chatData!['allow_members_to_invite'] == true;
    _showViews = _chatData!['show_views'] == true;

    _isChannel = _chatData!['is_channel'] == true ||
        _chatData!['type']?.toString() == 'channel';
    _isGroup = !_isChannel &&
        (_chatData!['type']?.toString() == 'group' ||
            _chatData!['is_group'] == true);

    // роль
    if (currentUserId != null) {
      final ownerId = _chatData!['owner_id']?.toString() ??
          _chatData!['created_by']?.toString();
      if (ownerId == currentUserId) {
        _myRole = 'owner';
      }
    }
  }

  Future<void> _loadParticipants() async {
    try {
      final partRes = await _supabase
          .from('chat_participants')
          .select('user_id, role, joined_at, profiles(username, avatar_url, full_name)')
          .eq('chat_id', widget.chatId);
      _participants = List<Map<String, dynamic>>.from(partRes);

      final me = _supabase.auth.currentUser?.id;
      final mine = _participants.firstWhere(
            (p) => p['user_id'] == me,
        orElse: () => <String, dynamic>{},
      );
      if (mine.isNotEmpty) {
        final r = mine['role']?.toString() ?? 'member';
        _myRole = r;
      }
    } catch (e) {
      debugPrint('SYS//: load participants err: $e');
    }
  }

  Future<void> _loadKicks() async {
    try {
      final res = await _supabase.rpc('list_chat_kicks', params: {
        'p_chat_id': widget.chatId,
      });
      // ИСПРАВЛЕНО: Убран лишний каст as Map
      _kicks = List<Map<String, dynamic>>.from(res as List? ?? const []);
    } catch (e) {
      debugPrint('SYS//: list_chat_kicks err: $e');
    }
  }

  Future<void> _loadMutes() async {
    try {
      final res = await _supabase
          .from('chat_member_mutes')
          .select('user_id, muted_at, muted_until, reason, muted_by, '
          'profile:profiles!chat_member_mutes_user_id_fkey(username, avatar_url)')
          .eq('chat_id', widget.chatId);
      _mutes = List<Map<String, dynamic>>.from(res);
    } catch (e) {
      try {
        final res = await _supabase
            .from('chat_member_mutes')
            .select('user_id, muted_at, muted_until, reason, muted_by')
            .eq('chat_id', widget.chatId);
        _mutes = List<Map<String, dynamic>>.from(res);
      } catch (e2) {
        debugPrint('SYS//: load mutes err: $e2');
      }
    }
  }

  Future<void> _loadJoinRequests() async {
    try {
      final res = await _supabase
          .from('chat_join_requests')
          .select('id, user_id, created_at, status')
          .eq('chat_id', widget.chatId)
          .eq('status', 'pending')
          .order('created_at', ascending: true);
      final list = List<Map<String, dynamic>>.from(res);

      if (list.isNotEmpty) {
        final ids = list.map((e) => e['user_id']).whereType<String>().toList();
        if (ids.isNotEmpty) {
          final profs = await _supabase
              .from('profiles')
              .select('id, username, avatar_url')
              .inFilter('id', ids);
          final byId = {
            for (final p in (profs as List)) p['id']?.toString(): p,
          };
          for (final r in list) {
            r['profile'] = byId[r['user_id']?.toString()];
          }
        }
      }
      _joinRequests = list;
    } catch (e) {
      debugPrint('SYS//: load join requests err: $e');
    }
  }

  // ═══════════════════════════════════════════════════════════════
  // HELPERS
  // ═══════════════════════════════════════════════════════════════

  Map<String, dynamic>? _profileOf(Map<String, dynamic> row) {
    final raw = row['profiles'] ?? row['profile'];
    if (raw is Map<String, dynamic>) return raw;
    if (raw is List && raw.isNotEmpty) {
      return Map<String, dynamic>.from(raw.first as Map);
    }
    return null;
  }

  String _usernameOf(Map<String, dynamic> row, {String fallback = 'Участник'}) {
    final p = _profileOf(row);
    return (p?['username'] ?? row['username'] ?? fallback).toString();
  }

  String? _avatarOf(Map<String, dynamic> row) {
    final p = _profileOf(row);
    return (p?['avatar_url'] ?? row['avatar_url'])?.toString();
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg, style: const TextStyle(fontFamily: 'monospace')),
      backgroundColor: error ? const Color(0xFFFF6B7A) : null,
    ));
  }

  String _fmtUntil(String? iso) {
    if (iso == null) return 'навсегда';
    try {
      final dt = DateTime.parse(iso).toLocal();
      return 'до ${dt.day.toString().padLeft(2, '0')}.${dt.month.toString().padLeft(2, '0')} '
          '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return iso;
    }
  }

  // ═══════════════════════════════════════════════════════════════
  // ACTIONS: модерация
  // ═══════════════════════════════════════════════════════════════

  Future<void> _kickUser(String userId) async {
    final dur = await _showDurationPicker(
      title: '// ИСКЛЮЧИТЬ',
      allowForever: true,
    );
    if (dur == null) return;

    final reasonCtrl = TextEditingController();
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Provider.of<ThemeProvider>(context, listen: false).surfaceColor,
        title: Text('Причина (опционально)',
            style: TextStyle(
                color: Provider.of<ThemeProvider>(context, listen: false).primaryColor,
                fontFamily: 'monospace',
                fontSize: 13)),
        content: TextField(
          controller: reasonCtrl,
          style: const TextStyle(color: Colors.white),
          maxLength: 200,
          decoration: const InputDecoration(hintText: 'Например: спам'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Исключить')),
        ],
      ),
    );
    if (ok != true) return;

    try {
      await _supabase.rpc('kick_user_from_chat', params: {
        'p_chat_id': widget.chatId,
        'p_user_id': userId,
        'p_duration_sec': dur == Duration.zero ? null : dur.inSeconds,
        'p_reason': reasonCtrl.text.trim().isEmpty ? null : reasonCtrl.text.trim(),
      }).timeout(const Duration(seconds: 6));

      _snack('Исключён ${dur == Duration.zero ? "навсегда" : "до ${_fmtUntil(DateTime.now().add(dur).toIso8601String())}"}');
      await _refreshAll();
    } catch (e) {
      _snack('Ошибка: $e', error: true);
    }
  }

  Future<void> _unkickUser(String userId) async {
    try {
      await _supabase.rpc('unkick_user', params: {
        'p_chat_id': widget.chatId,
        'p_user_id': userId,
      }).timeout(const Duration(seconds: 6));
      _snack('Разблокирован');
      await _refreshAll();
    } catch (e) {
      _snack('Ошибка: $e', error: true);
    }
  }

  Future<void> _muteUser(String userId) async {
    final dur = await _showDurationPicker(
      title: '// ЗАГЛУШИТЬ',
      allowForever: true,
    );
    if (dur == null) return;

    try {
      final until = dur == Duration.zero
          ? null
          : DateTime.now().add(dur).toUtc().toIso8601String();

      await _supabase.rpc('mute_member', params: {
        'p_chat_id': widget.chatId,
        'p_user_id': userId,
        'p_until': until,
        'p_reason': null,
      }).timeout(const Duration(seconds: 6));

      _snack(dur == Duration.zero ? 'Заглушён навсегда' : 'Заглушён до ${_fmtUntil(until)}');
      await _refreshAll();
    } catch (e) {
      _snack('Ошибка: $e', error: true);
    }
  }

  Future<void> _unmuteUser(String userId) async {
    try {
      await _supabase.rpc('unmute_member', params: {
        'p_chat_id': widget.chatId,
        'p_user_id': userId,
      }).timeout(const Duration(seconds: 6));
      _snack('Размьючен');
      await _refreshAll();
    } catch (e) {
      _snack('Ошибка: $e', error: true);
    }
  }

  Future<void> _promote(String userId) async {
    try {
      await _supabase.rpc('promote_member', params: {
        'p_chat_id': widget.chatId,
        'p_user_id': userId,
      }).timeout(const Duration(seconds: 6));
      _snack('Назначен админом');
      await _refreshAll();
    } catch (e) {
      _snack('Ошибка: $e', error: true);
    }
  }

  Future<void> _demote(String userId) async {
    try {
      await _supabase.rpc('demote_member', params: {
        'p_chat_id': widget.chatId,
        'p_user_id': userId,
      }).timeout(const Duration(seconds: 6));
      _snack('Сняты права админа');
      await _refreshAll();
    } catch (e) {
      _snack('Ошибка: $e', error: true);
    }
  }

  Future<void> _transferOwnership(String userId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Provider.of<ThemeProvider>(context, listen: false).surfaceColor,
        title: const Text('Передать права владельца?',
            style: TextStyle(fontFamily: 'monospace', fontSize: 14)),
        content: const Text(
          'Вы станете администратором. Новый владелец получит полный контроль над сообществом. Это действие нельзя отменить.',
          style: TextStyle(fontSize: 12),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Передать', style: TextStyle(color: Color(0xFFFF6B7A))),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await _supabase.rpc('transfer_ownership', params: {
        'p_chat_id': widget.chatId,
        'p_new_owner': userId,
      }).timeout(const Duration(seconds: 6));
      _snack('Права переданы');
      await _refreshAll();
    } catch (e) {
      _snack('Ошибка: $e', error: true);
    }
  }

  Future<void> _toggleBroadcast(bool on) async {
    try {
      await _supabase.rpc('toggle_broadcast_mode', params: {
        'p_chat_id': widget.chatId,
        'p_on': on,
      }).timeout(const Duration(seconds: 6));
      setState(() => _isBroadcast = on);
      _snack(on ? 'Только админы могут писать' : 'Все участники могут писать');
    } catch (e) {
      _snack('Ошибка: $e', error: true);
    }
  }

  Future<void> _setAllowMembersInvite(bool v) async {
    try {
      await _supabase.from('chats')
          .update({'allow_members_to_invite': v}).eq('id', widget.chatId);
      setState(() => _allowMembersInvite = v);
      _snack(v ? 'Участники могут приглашать' : 'Приглашать могут только админы');
    } catch (e) {
      _snack('Ошибка: $e', error: true);
    }
  }

  Future<void> _createInviteLink() async {
    final dur = await _showDurationPicker(
      title: '// СРОК ДЕЙСТВИЯ ССЫЛКИ',
      allowForever: true,
      foreverLabel: 'Бессрочная',
    );
    if (dur == null) return;

    final maxUses = await _showMaxUsesPicker();
    if (maxUses == null) return;

    final requiresApproval = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Provider.of<ThemeProvider>(context, listen: false).surfaceColor,
        title: const Text('Вступление по заявке?',
            style: TextStyle(fontFamily: 'monospace', fontSize: 13)),
        content: const Text(
          'Если включено — админы должны одобрять каждое вступление по этой ссылке.',
          style: TextStyle(fontSize: 12),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Нет')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Да')),
        ],
      ),
    );
    if (requiresApproval == null) return;

    try {
      final res = await _supabase.rpc('create_invite_link', params: {
        'p_chat_id': widget.chatId,
        'p_expires_in_sec': dur == Duration.zero ? null : dur.inSeconds,
        'p_max_uses': maxUses == -1 ? null : maxUses,
        'p_requires_approval': requiresApproval,
      }).timeout(const Duration(seconds: 6));

      final data = res is Map ? Map<String, dynamic>.from(res) : null;
      final link = data?['link']?.toString() ?? '';
      final code = data?['code']?.toString() ?? '';

      if (!mounted) return;
      await Clipboard.setData(ClipboardData(text: link));
      _snack('Ссылка скопирована: $link');

      if (mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: Provider.of<ThemeProvider>(context, listen: false).surfaceColor,
            title: const Text('Ссылка создана',
                style: TextStyle(fontFamily: 'monospace', fontSize: 14)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText('ather.app/+$code',
                    style: const TextStyle(
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text(
                    '${dur == Duration.zero ? "Бессрочная" : "До ${_fmtUntil(DateTime.now().add(dur).toIso8601String())}"}'
                        ' · ${maxUses == -1 ? "∞" : "$maxUses"} использований'
                        '${requiresApproval ? " · по заявке" : ""}',
                    style: const TextStyle(fontSize: 11, color: Colors.white70)),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
            ],
          ),
        );
      }
    } catch (e) {
      _snack('Ошибка: $e', error: true);
    }
  }

  Future<void> _resolveJoinRequest(String requestId, bool approve) async {
    try {
      await _supabase.rpc('resolve_join_request', params: {
        'p_request_id': requestId,
        'p_approve': approve,
        'p_reason': null,
      }).timeout(const Duration(seconds: 6));
      _snack(approve ? 'Принят' : 'Отклонён');
      await _refreshAll();
    } catch (e) {
      _snack('Ошибка: $e', error: true);
    }
  }

  Future<void> _refreshAll() async {
    await _loadParticipants();
    if (_canModerate) {
      await Future.wait([_loadKicks(), _loadMutes(), _loadJoinRequests()]);
    }
    if (mounted) setState(() {});
  }

  // ═══════════════════════════════════════════════════════════════
  // PICKERS
  // ═══════════════════════════════════════════════════════════════

  Future<Duration?> _showDurationPicker({
    required String title,
    bool allowForever = true,
    String foreverLabel = 'Навсегда',
  }) async {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    return showModalBottomSheet<Duration?>(
      context: context,
      backgroundColor: theme.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40, height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                Icon(Icons.timer, color: theme.primaryColor, size: 18),
                const SizedBox(width: 8),
                Text(title, style: TextStyle(
                    color: theme.primaryColor,
                    fontSize: 12,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2)),
              ]),
            ),
            const SizedBox(height: 12),
            _durItem(ctx, theme, '1 час', const Duration(hours: 1)),
            _durItem(ctx, theme, '8 часов', const Duration(hours: 8)),
            _durItem(ctx, theme, '24 часа', const Duration(hours: 24)),
            _durItem(ctx, theme, '7 дней', const Duration(days: 7)),
            _durItem(ctx, theme, '30 дней', const Duration(days: 30)),
            if (allowForever)
              ListTile(
                leading: const Icon(Icons.block, color: Color(0xFFFF6B7A)),
                title: Text(foreverLabel, style: const TextStyle(color: Color(0xFFFF6B7A))),
                onTap: () => Navigator.pop(ctx, Duration.zero),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _durItem(BuildContext ctx, ThemeProvider theme, String label, Duration d) {
    return ListTile(
      leading: Icon(Icons.timer_outlined, color: theme.primaryColor),
      title: Text(label, style: const TextStyle(color: Colors.white)),
      onTap: () => Navigator.pop(ctx, d),
    );
  }

  Future<int?> _showMaxUsesPicker() async {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final ctrl = TextEditingController();
    return showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.surfaceColor,
        title: Text('Максимум использований',
            style: TextStyle(
                color: theme.primaryColor,
                fontFamily: 'monospace',
                fontSize: 13)),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Оставь пустым для ∞',
            helperText: 'Число или пусто (безлимит)',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          TextButton(
            onPressed: () {
              final t = ctrl.text.trim();
              if (t.isEmpty) {
                Navigator.pop(ctx, -1);
              } else {
                final n = int.tryParse(t);
                if (n != null && n > 0) Navigator.pop(ctx, n);
              }
            },
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // УЧАСТНИК: long-press меню
  // ═══════════════════════════════════════════════════════════════

  void _showMemberActions(Map<String, dynamic> p) {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final userId = p['user_id']?.toString() ?? '';
    final role = p['role']?.toString() ?? 'member';
    final me = _supabase.auth.currentUser?.id;
    if (userId == me) return;

    final isMuted = _mutes.any((m) => m['user_id']?.toString() == userId);
    final canModerate = _canModerate;
    final isOwnerRow = role == 'owner' || role == 'creator';

    showModalBottomSheet(
      context: context,
      backgroundColor: theme.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Row(children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: theme.primaryColor.withValues(alpha: 0.15),
                  backgroundImage: _avatarOf(p) != null && _avatarOf(p)!.isNotEmpty
                      ? CachedNetworkImageProvider(_avatarOf(p)!)
                      : null,
                  child: _avatarOf(p) == null || _avatarOf(p)!.isEmpty
                      ? Text(
                    _usernameOf(p, fallback: '?')[0].toUpperCase(),
                    style: TextStyle(color: theme.primaryColor, fontWeight: FontWeight.w700),
                  )
                      : null,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('@${_usernameOf(p)}',
                          style: TextStyle(
                              color: theme.primaryColor,
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w700)),
                      Text(_roleLabel(role),
                          style: const TextStyle(color: Colors.white54, fontSize: 11)),
                    ],
                  ),
                ),
              ]),
            ),
            const Divider(height: 1, color: Colors.white10),
            if (canModerate && !isOwnerRow) ...[
              ListTile(
                leading: Icon(isMuted ? Icons.volume_up : Icons.volume_off,
                    color: theme.primaryColor),
                title: Text(isMuted ? 'Размьютить' : 'Заглушить',
                    style: const TextStyle(color: Colors.white)),
                onTap: () {
                  Navigator.pop(ctx);
                  isMuted ? _unmuteUser(userId) : _muteUser(userId);
                },
              ),
              if (role == 'member')
                ListTile(
                  leading: Icon(Icons.shield, color: theme.primaryColor),
                  title: const Text('Назначить админом',
                      style: TextStyle(color: Colors.white)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _promote(userId);
                  },
                ),
              if (role == 'admin' && _isOwner)
                ListTile(
                  leading: const Icon(Icons.shield_outlined, color: Colors.orangeAccent),
                  title: const Text('Снять админа',
                      style: TextStyle(color: Colors.white)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _demote(userId);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.person_remove, color: Color(0xFFFF6B7A)),
                title: const Text('Исключить',
                    style: TextStyle(color: Color(0xFFFF6B7A))),
                onTap: () {
                  Navigator.pop(ctx);
                  _kickUser(userId);
                },
              ),
              if (_isOwner)
                ListTile(
                  leading: const Icon(Icons.workspace_premium, color: Colors.amber),
                  title: const Text('Передать права владельца',
                      style: TextStyle(color: Colors.white)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _transferOwnership(userId);
                  },
                ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  String _roleLabel(String r) {
    switch (r) {
      case 'owner':
      case 'creator':
        return 'Владелец';
      case 'admin':
        return 'Администратор';
      default:
        return 'Участник';
    }
  }

  // ═══════════════════════════════════════════════════════════════
  // BUILD
  // ═══════════════════════════════════════════════════════════════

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
        elevation: 0,
        title: Text(
          '// ИНФО ${_isChannel ? "КАНАЛ" : (_isGroup ? "ГРУППА" : "СООБЩЕСТВО")}',
          style: TextStyle(
              color: primary,
              fontWeight: FontWeight.bold,
              fontSize: 13,
              fontFamily: 'monospace'),
        ),
        iconTheme: IconThemeData(color: primary),
        actions: [
          if (_tabController.index == 0 && _isOwner)
            IconButton(
              icon: _isSaving
                  ? SizedBox(
                  width: 18, height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: primary))
                  : Icon(Icons.check, color: primary),
              onPressed: _isSaving ? null : _saveSettings,
              tooltip: 'Сохранить изменения',
            ),
        ],
        bottom: _isLoading
            ? null
            : TabBar(
          controller: _tabController,
          isScrollable: true,
          indicatorColor: primary,
          labelColor: primary,
          unselectedLabelColor: Colors.white54,
          labelStyle: const TextStyle(
              fontFamily: 'monospace', fontWeight: FontWeight.w700, fontSize: 11),
          tabs: [
            const Tab(text: 'ОБЗОР'),
            Tab(text: 'УЧАСТНИКИ (${_participants.length})'),
            if (_canModerate) Tab(text: 'ИСКЛ. (${_kicks.length})'),
            if (_canModerate) Tab(text: 'МЬЮТЫ (${_mutes.length})'),
            if (_showRequestsTab) Tab(text: 'ЗАЯВКИ (${_joinRequests.length})'),
            if (!_canModerate && !_showRequestsTab) const Tab(text: '—'),
          ],
        ),
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: primary))
          : TabBarView(
        controller: _tabController,
        children: [
          _buildOverviewTab(primary, surface),
          _buildMembersTab(primary, surface),
          if (_canModerate) _buildKicksTab(primary, surface),
          if (_canModerate) _buildMutesTab(primary, surface),
          if (_showRequestsTab) _buildRequestsTab(primary, surface),
          if (!_canModerate && !_showRequestsTab)
            const Center(child: Text('// нет данных',
                style: TextStyle(color: Colors.white38, fontFamily: 'monospace'))),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // TAB 1: OVERVIEW
  // ═══════════════════════════════════════════════════════════════

  Widget _buildOverviewTab(Color primary, Color surface) {
    final avatarUrl = _chatData?['avatar_url']?.toString();
    final title = _chatData?['title'] ?? _chatData?['name'] ?? 'Сообщество';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Stack(children: [
              CircleAvatar(
                radius: 50,
                backgroundColor: primary.withValues(alpha: 0.15),
                backgroundImage: (avatarUrl != null && avatarUrl.isNotEmpty)
                    ? CachedNetworkImageProvider(avatarUrl)
                    : null,
                child: (avatarUrl == null || avatarUrl.isEmpty)
                    ? Icon(_isChannel ? Icons.campaign : Icons.groups, size: 48, color: primary)
                    : null,
              ),
              if (_isOwner)
                Positioned(
                  bottom: 0, right: 0,
                  child: GestureDetector(
                    onTap: () => _changeAvatar(primary),
                    child: CircleAvatar(
                      radius: 18, backgroundColor: primary,
                      child: const Icon(Icons.camera_alt, size: 18, color: Colors.black),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 16),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Flexible(
              child: Text(title,
                  style: TextStyle(color: primary, fontSize: 20, fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center),
            ),
            if (_isVerified)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Icon(Icons.verified, color: primary, size: 18),
              ),
          ]),
          if (_username != null && _username!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: GestureDetector(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: 'https://ather.app/@$_username'));
                  _snack('@$_username скопирован');
                },
                child: Text('@$_username',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: primary.withValues(alpha: 0.75),
                        fontSize: 13,
                        fontFamily: 'monospace')),
              ),
            ),
          const SizedBox(height: 6),
          Text('${_participants.length} ${_isChannel ? "подписчик(ов)" : "участник(ов)"}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 12)),
          const SizedBox(height: 6),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(_isPublic ? Icons.public : Icons.lock_outline,
                size: 13, color: primary.withValues(alpha: 0.7)),
            const SizedBox(width: 4),
            Text(_isPublic ? 'Публичный' : 'Приватный',
                style: TextStyle(
                    color: primary.withValues(alpha: 0.7),
                    fontSize: 11,
                    fontFamily: 'monospace')),
          ]),
          const SizedBox(height: 24),

          if (_isOwner) ...[
            TextField(
              controller: _nameController,
              style: TextStyle(color: primary),
              decoration: _inputDeco(primary, 'Название', Icons.title),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _descController,
              maxLines: 3,
              style: TextStyle(color: primary),
              decoration: _inputDeco(primary, 'Описание / Правила', Icons.description),
            ),
            const SizedBox(height: 16),
          ] else if (_descController.text.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: primary.withValues(alpha: 0.2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('// ОПИСАНИЕ',
                      style: TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                          fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(_descController.text,
                      style: const TextStyle(color: Colors.white, fontSize: 13)),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          // публичность + ссылка
          Container(
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: primary.withValues(alpha: 0.2)),
            ),
            child: Column(children: [
              SwitchListTile(
                activeColor: primary,
                title: Text(_isPublic ? 'Публичный статус' : 'Приватный статус',
                    style: TextStyle(color: primary, fontWeight: FontWeight.bold, fontSize: 14)),
                subtitle: Text(
                  _isPublic
                      ? (_isChannel ? 'Канал виден в поиске' : 'Группа открыта для входа')
                      : (_isChannel ? 'Доступ только по ссылке' : 'Вход только по приглашению'),
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                value: _isPublic,
                onChanged: _isOwner ? (v) => setState(() => _isPublic = v) : null,
              ),
              if (_canInvite) ...[
                const Divider(color: Colors.white10, height: 1),
                ListTile(
                  leading: Icon(Icons.link, color: primary),
                  title: const Text('Пригласительная ссылка',
                      style: TextStyle(color: Colors.white, fontSize: 13)),
                  subtitle: const Text('Создать одноразовую или бессрочную',
                      style: TextStyle(color: Colors.white54, fontSize: 11)),
                  trailing: const Icon(Icons.add, color: Colors.white54, size: 18),
                  onTap: _createInviteLink,
                ),
              ],
            ]),
          ),
          const SizedBox(height: 16),

          // права
          if (_canModerate) ...[
            Container(
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: primary.withValues(alpha: 0.2)),
              ),
              child: Column(children: [
                SwitchListTile(
                  activeColor: primary,
                  title: Text('Только админы пишут',
                      style: TextStyle(color: primary, fontWeight: FontWeight.bold, fontSize: 13)),
                  subtitle: const Text(
                      'Режим трансляции: участники только читают',
                      style: TextStyle(color: Colors.white54, fontSize: 11)),
                  value: _isBroadcast,
                  onChanged: _isOwner ? _toggleBroadcast : null,
                ),
                const Divider(color: Colors.white10, height: 1),
                SwitchListTile(
                  activeColor: primary,
                  title: Text('Участники могут приглашать',
                      style: TextStyle(color: primary, fontWeight: FontWeight.bold, fontSize: 13)),
                  subtitle: const Text('Разрешить member\'ам создавать ссылки',
                      style: TextStyle(color: Colors.white54, fontSize: 11)),
                  value: _allowMembersInvite,
                  onChanged: _isOwner ? _setAllowMembersInvite : null,
                ),
                if (_isChannel) ...[
                  const Divider(color: Colors.white10, height: 1),
                  SwitchListTile(
                    activeColor: primary,
                    title: Text('Счётчик просмотров',
                        style: TextStyle(color: primary, fontWeight: FontWeight.bold, fontSize: 13)),
                    subtitle: const Text('Показывать N просмотров под постами',
                        style: TextStyle(color: Colors.white54, fontSize: 11)),
                    value: _showViews,
                    onChanged: _isOwner
                        ? (v) async {
                      try {
                        await _supabase.from('chats')
                            .update({'show_views': v}).eq('id', widget.chatId);
                        setState(() => _showViews = v);
                      } catch (e) {
                        _snack('Ошибка: $e', error: true);
                      }
                    }
                        : null,
                  ),
                ],
              ]),
            ),
            const SizedBox(height: 16),
          ],

          // slow mode
          if (_canModerate)
            Container(
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: primary.withValues(alpha: 0.2)),
              ),
              child: Column(children: [
                ListTile(
                  leading: Icon(Icons.timer, color: primary),
                  title: Text('Slow mode',
                      style: TextStyle(color: primary, fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: Text(
                    _slowModeSec == 0
                        ? 'Без ограничений'
                        : 'Не чаще 1 сообщения в ${_slowModeSec < 60 ? "$_slowModeSec сек" : "${_slowModeSec ~/ 60} мин"}',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ),
                const Divider(color: Colors.white10, height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Wrap(
                    spacing: 8, runSpacing: 8,
                    children: [
                      _slowChip(0, 'Off', primary),
                      _slowChip(10, '10 сек', primary),
                      _slowChip(30, '30 сек', primary),
                      _slowChip(60, '1 мин', primary),
                      _slowChip(300, '5 мин', primary),
                    ],
                  ),
                ),
              ]),
            ),

          const SizedBox(height: 24),
          Divider(color: const Color(0xFFFF6B7A).withValues(alpha: 0.3)),
          if (_isOwner)
            ListTile(
              leading: const Icon(Icons.delete_forever, color: Color(0xFFFF6B7A)),
              title: Text('Удалить ${_isChannel ? "канал" : "группу"} навсегда',
                  style: const TextStyle(
                      color: Color(0xFFFF6B7A), fontWeight: FontWeight.bold, fontSize: 14)),
              onTap: _confirmDelete,
            )
          else
            ListTile(
              leading: const Icon(Icons.logout, color: Color(0xFFFF6B7A)),
              title: Text('Покинуть ${_isChannel ? "канал" : "группу"}',
                  style: const TextStyle(
                      color: Color(0xFFFF6B7A), fontWeight: FontWeight.bold, fontSize: 14)),
              onTap: _confirmLeave,
            ),
        ],
      ),
    );
  }

  InputDecoration _inputDeco(Color primary, String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: Colors.white70),
      prefixIcon: Icon(icon, color: primary),
      enabledBorder: OutlineInputBorder(
        borderSide: BorderSide(color: primary.withValues(alpha: 0.3)),
        borderRadius: BorderRadius.circular(10),
      ),
      focusedBorder: OutlineInputBorder(
        borderSide: BorderSide(color: primary),
        borderRadius: BorderRadius.circular(10),
      ),
    );
  }

  Widget _slowChip(int sec, String label, Color primary) {
    final selected = _slowModeSec == sec;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: primary.withValues(alpha: 0.22),
      backgroundColor: Colors.white10,
      side: BorderSide(
          color: selected ? primary : Colors.white24,
          width: selected ? 1.4 : 1.0),
      labelStyle: TextStyle(
        color: selected ? primary : Colors.white70,
        fontWeight: FontWeight.w600, fontSize: 12,
      ),
      onSelected: (_) async {
        try {
          await _chatService.setSlowMode(widget.chatId, sec);
          setState(() => _slowModeSec = sec);
          _snack(sec == 0 ? 'Slow mode выключен' : 'Slow mode: $sec сек');
        } catch (e) {
          _snack('Ошибка: $e', error: true);
        }
      },
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // TAB 2: MEMBERS
  // ═══════════════════════════════════════════════════════════════

  Widget _buildMembersTab(Color primary, Color surface) {
    if (_participants.isEmpty) {
      return const Center(child: Text('// нет участников',
          style: TextStyle(color: Colors.white38, fontFamily: 'monospace')));
    }

    final sorted = List<Map<String, dynamic>>.from(_participants);
    sorted.sort((a, b) {
      int w(String r) => r == 'owner' || r == 'creator' ? 0 : (r == 'admin' ? 1 : 2);
      final c = w(a['role']?.toString() ?? 'member')
          .compareTo(w(b['role']?.toString() ?? 'member'));
      if (c != 0) return c;
      return _usernameOf(a).toLowerCase().compareTo(_usernameOf(b).toLowerCase());
    });

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: sorted.length,
      itemBuilder: (ctx, i) {
        final p = sorted[i];
        final role = p['role']?.toString() ?? 'member';
        final isMuted = _mutes.any((m) => m['user_id']?.toString() == p['user_id']?.toString());
        final username = _usernameOf(p);
        final avatar = _avatarOf(p);

        return Card(
          color: surface.withValues(alpha: 0.5),
          margin: const EdgeInsets.symmetric(vertical: 3),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: primary.withValues(alpha: 0.15)),
          ),
          child: ListTile(
            onLongPress: _canModerate && p['user_id'] != _supabase.auth.currentUser?.id
                ? () => _showMemberActions(p)
                : null,
            leading: CircleAvatar(
              radius: 18,
              backgroundColor: primary.withValues(alpha: 0.15),
              backgroundImage: avatar != null && avatar.isNotEmpty
                  ? CachedNetworkImageProvider(avatar)
                  : null,
              child: avatar == null || avatar.isEmpty
                  ? Text(username.isNotEmpty ? username[0].toUpperCase() : '?',
                  style: TextStyle(color: primary, fontSize: 12))
                  : null,
            ),
            title: Row(children: [
              Flexible(
                child: Text(username,
                    style: TextStyle(
                        color: primary,
                        fontWeight: FontWeight.bold,
                        fontSize: 13),
                    overflow: TextOverflow.ellipsis),
              ),
              if (role == 'owner' || role == 'creator')
                const Padding(
                  padding: EdgeInsets.only(left: 4),
                  child: Icon(Icons.workspace_premium, color: Colors.amber, size: 13),
                ),
              if (role == 'admin')
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Icon(Icons.shield, color: primary, size: 13),
                ),
              if (isMuted)
                const Padding(
                  padding: EdgeInsets.only(left: 4),
                  child: Icon(Icons.volume_off, color: Color(0xFFFF6B7A), size: 13),
                ),
            ]),
            subtitle: Text(_roleLabel(role),
                style: const TextStyle(color: Colors.white54, fontSize: 11)),
            trailing: _canModerate && p['user_id'] != _supabase.auth.currentUser?.id
                ? IconButton(
              icon: Icon(Icons.more_vert, color: primary.withValues(alpha: 0.7), size: 18),
              onPressed: () => _showMemberActions(p),
            )
                : null,
          ),
        );
      },
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // TAB 3: KICKS
  // ═══════════════════════════════════════════════════════════════

  Widget _buildKicksTab(Color primary, Color surface) {
    if (_kicks.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.person_off, color: primary.withValues(alpha: 0.4), size: 48),
              const SizedBox(height: 12),
              const Text('// нет исключённых',
                  style: TextStyle(
                      color: Colors.white38, fontFamily: 'monospace', fontSize: 12)),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _kicks.length,
      itemBuilder: (ctx, i) {
        final k = _kicks[i];
        final username = (k['username'] ?? k['kicked_by_username'] ?? 'unknown').toString();
        final avatar = k['avatar_url']?.toString();
        final expires = k['expires_at']?.toString();
        final reason = k['reason']?.toString();

        return Card(
          color: surface.withValues(alpha: 0.5),
          margin: const EdgeInsets.symmetric(vertical: 3),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: primary.withValues(alpha: 0.15)),
          ),
          child: ListTile(
            leading: CircleAvatar(
              radius: 18,
              backgroundColor: primary.withValues(alpha: 0.15),
              backgroundImage: avatar != null && avatar.isNotEmpty
                  ? CachedNetworkImageProvider(avatar) : null,
              child: avatar == null || avatar.isEmpty
                  ? Text(username.isNotEmpty ? username[0].toUpperCase() : '?',
                  style: TextStyle(color: primary, fontSize: 12))
                  : null,
            ),
            title: Text('@$username',
                style: TextStyle(color: primary, fontWeight: FontWeight.bold, fontSize: 13)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(expires == null ? 'Навсегда' : 'До ${_fmtUntil(expires)}',
                    style: const TextStyle(color: Color(0xFFFF6B7A), fontSize: 11)),
                if (reason != null && reason.isNotEmpty)
                  Text('Причина: $reason',
                      style: const TextStyle(color: Colors.white54, fontSize: 11)),
              ],
            ),
            trailing: IconButton(
              icon: Icon(Icons.check_circle_outline, color: primary),
              tooltip: 'Разблокировать',
              onPressed: () => _unkickUser(k['user_id']?.toString() ?? ''),
            ),
          ),
        );
      },
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // TAB 4: MUTES
  // ═══════════════════════════════════════════════════════════════

  Widget _buildMutesTab(Color primary, Color surface) {
    if (_mutes.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.volume_off, color: primary.withValues(alpha: 0.4), size: 48),
              const SizedBox(height: 12),
              const Text('// нет заглушённых',
                  style: TextStyle(
                      color: Colors.white38, fontFamily: 'monospace', fontSize: 12)),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _mutes.length,
      itemBuilder: (ctx, i) {
        final m = _mutes[i];
        final userId = m['user_id']?.toString() ?? '';
        final profile = _profileOf(m);
        final username = (profile?['username'] ?? 'unknown').toString();
        final avatar = profile?['avatar_url']?.toString();
        final until = m['muted_until']?.toString();
        final reason = m['reason']?.toString();

        return Card(
          color: surface.withValues(alpha: 0.5),
          margin: const EdgeInsets.symmetric(vertical: 3),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: primary.withValues(alpha: 0.15)),
          ),
          child: ListTile(
            leading: CircleAvatar(
              radius: 18,
              backgroundColor: primary.withValues(alpha: 0.15),
              backgroundImage: avatar != null && avatar.isNotEmpty
                  ? CachedNetworkImageProvider(avatar) : null,
              child: avatar == null || avatar.isEmpty
                  ? Text(username.isNotEmpty ? username[0].toUpperCase() : '?',
                  style: TextStyle(color: primary, fontSize: 12))
                  : null,
            ),
            title: Text('@$username',
                style: TextStyle(color: primary, fontWeight: FontWeight.bold, fontSize: 13)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(until == null ? 'Навсегда' : 'До ${_fmtUntil(until)}',
                    style: const TextStyle(color: Color(0xFFFF6B7A), fontSize: 11)),
                if (reason != null && reason.isNotEmpty)
                  Text('Причина: $reason',
                      style: const TextStyle(color: Colors.white54, fontSize: 11)),
              ],
            ),
            trailing: IconButton(
              icon: Icon(Icons.volume_up, color: primary),
              tooltip: 'Размьютить',
              onPressed: () => _unmuteUser(userId),
            ),
          ),
        );
      },
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // TAB 5: JOIN REQUESTS
  // ═══════════════════════════════════════════════════════════════

  Widget _buildRequestsTab(Color primary, Color surface) {
    if (_joinRequests.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.inbox, color: primary.withValues(alpha: 0.4), size: 48),
              const SizedBox(height: 12),
              const Text('// нет активных заявок',
                  style: TextStyle(
                      color: Colors.white38, fontFamily: 'monospace', fontSize: 12)),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _joinRequests.length,
      itemBuilder: (ctx, i) {
        final r = _joinRequests[i];
        final reqId = r['id']?.toString() ?? '';
        final profile = r['profile'] is Map
            ? Map<String, dynamic>.from(r['profile'])
            : null;
        final username = (profile?['username'] ?? 'unknown').toString();
        final avatar = profile?['avatar_url']?.toString();
        final createdAt = r['created_at']?.toString();

        return Card(
          color: surface.withValues(alpha: 0.5),
          margin: const EdgeInsets.symmetric(vertical: 4),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: primary.withValues(alpha: 0.2)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: primary.withValues(alpha: 0.15),
                backgroundImage: avatar != null && avatar.isNotEmpty
                    ? CachedNetworkImageProvider(avatar) : null,
                child: avatar == null || avatar.isEmpty
                    ? Text(username.isNotEmpty ? username[0].toUpperCase() : '?',
                    style: TextStyle(color: primary, fontSize: 13))
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('@$username',
                        style: TextStyle(
                            color: primary, fontWeight: FontWeight.bold, fontSize: 13)),
                    if (createdAt != null)
                      Text('Подана: ${_fmtUntil(createdAt)}',
                          style: const TextStyle(color: Colors.white54, fontSize: 11)),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, color: Color(0xFFFF6B7A)),
                tooltip: 'Отклонить',
                onPressed: () => _resolveJoinRequest(reqId, false),
              ),
              IconButton(
                icon: Icon(Icons.check, color: primary),
                tooltip: 'Одобрить',
                onPressed: () => _resolveJoinRequest(reqId, true),
              ),
            ]),
          ),
        );
      },
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // ACTION: save settings / avatar / delete / leave
  // ═══════════════════════════════════════════════════════════════

  Future<void> _saveSettings() async {
    if (!_isOwner) return;
    final newName = _nameController.text.trim();
    if (newName.isEmpty) {
      _snack('Укажите название', error: true);
      return;
    }

    setState(() => _isSaving = true);
    try {
      await _chatService.updateChatMeta(
        chatId: widget.chatId,
        title: newName,
        description: _descController.text.trim(),
      );
      await _supabase.from('chats').update({
        'is_public': _isPublic,
      }).eq('id', widget.chatId);

      setState(() {
        _chatData?['title'] = newName;
        _chatData?['description'] = _descController.text.trim();
        _chatData?['is_public'] = _isPublic;
      });
      _snack('Сохранено');
    } catch (e) {
      _snack('Ошибка: $e', error: true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _changeAvatar(Color primary) async {
    if (!_isOwner) return;
    final image = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 80);
    if (image == null) return;

    setState(() => _isSaving = true);
    try {
      final file = File(image.path);
      final fileName = 'avatar_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final storagePath = 'chats/${widget.chatId}/$fileName';
      await _supabase.storage.from('avatars').upload(storagePath, file);
      final publicUrl = _supabase.storage.from('avatars').getPublicUrl(storagePath);
      await _chatService.updateChatMeta(chatId: widget.chatId, avatarUrl: publicUrl);
      setState(() => _chatData?['avatar_url'] = publicUrl);
      _snack('Аватарка обновлена');
    } catch (e) {
      _snack('Ошибка: $e', error: true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Provider.of<ThemeProvider>(context, listen: false).surfaceColor,
        title: Text('Удалить ${_isChannel ? "канал" : "группу"}?',
            style: const TextStyle(
                color: Color(0xFFFF6B7A), fontWeight: FontWeight.bold)),
        content: const Text('Действие необратимо. Все сообщения, файлы и участники будут удалены навсегда.',
            style: TextStyle(color: Colors.white70)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить', style: TextStyle(color: Color(0xFFFF6B7A))),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _isSaving = true);
    final ok = await _channelService.deleteChannelOrGroup(widget.chatId);
    await DBService().deleteChatLocally(widget.chatId);
    if (ok && mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Future<void> _confirmLeave() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Provider.of<ThemeProvider>(context, listen: false).surfaceColor,
        title: Text('Покинуть ${_isChannel ? "канал" : "группу"}?',
            style: const TextStyle(fontWeight: FontWeight.bold)),
        content: const Text('Можно вернуться, если чат публичный.',
            style: TextStyle(color: Colors.white70)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Покинуть', style: TextStyle(color: Color(0xFFFF6B7A))),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await _chatService.leaveChat(widget.chatId);
      await DBService().deleteChatLocally(widget.chatId);
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } catch (e) {
      _snack('Ошибка: $e', error: true);
    }
  }
}