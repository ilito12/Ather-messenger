import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show ImageFilter;
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'package:ather_messenger/theme/app_theme.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/widgets/wallpaper_renderer.dart';
import 'package:ather_messenger/widgets/user_avatar_with_status.dart';
import 'package:ather_messenger/services/ghost_mode.dart';
import 'package:ather_messenger/services/crypto_service.dart';
import 'package:ather_messenger/services/db_service.dart';
import 'package:ather_messenger/services/offline_queue_service.dart';
import 'package:ather_messenger/core/network/backend_health.dart';
import 'package:ather_messenger/services/feature_flags_service.dart';
import 'package:ather_messenger/services/media_service.dart';
import 'package:ather_messenger/services/presence_service.dart';
import 'package:ather_messenger/services/report_service.dart';
import 'package:ather_messenger/services/premium_service.dart';
import 'package:ather_messenger/screens/premium_screen.dart';
import 'package:ather_messenger/services/sticker_service.dart';
import 'package:ather_messenger/services/file_download_service.dart';
import 'package:ather_messenger/utils/time_formatter.dart';
import 'package:ather_messenger/widgets/media_upload_progress.dart';
import 'package:ather_messenger/widgets/chat_attach_menu.dart';
import 'package:ather_messenger/widgets/sticker_picker.dart';
import 'package:ather_messenger/widgets/sticker_bubble.dart';
import 'package:ather_messenger/widgets/swipe_to_reply.dart';
import 'package:ather_messenger/widgets/photo_group_bubble.dart';
import 'package:ather_messenger/widgets/circle_note_player.dart';
import 'package:ather_messenger/widgets/record_button.dart';
import 'package:ather_messenger/widgets/voice_message_bubble.dart';
import 'package:ather_messenger/widgets/empty_state.dart';
import 'package:ather_messenger/services/sound_service.dart';
import 'package:ather_messenger/models/circle_style.dart';
import 'package:ather_messenger/screens/circle_note_recorder.dart';
import 'package:ather_messenger/screens/custom_shape_drawer.dart';
import 'package:ather_messenger/screens/community_info_screen.dart';
import 'package:ather_messenger/screens/user_profile_screen.dart';
import 'package:ather_messenger/screens/photo_editor_screen.dart';
import 'package:ather_messenger/screens/photo_viewer_screen.dart';
import 'package:ather_messenger/screens/album_picker_screen.dart';

class ChatScreen extends StatefulWidget {
  final String chatId;
  final String chatTitle;
  final String? chatAvatarUrl;
  final String chatType;
  final String? recipientId;
  final String? initialText;
  final String? initialFilePath;
  final String? initialFileKind;

  static String? currentOpenChatId;

  const ChatScreen({
    super.key,
    required this.chatId,
    required this.chatTitle,
    this.chatAvatarUrl,
    this.chatType = 'direct',
    this.recipientId,
    this.initialText,
    this.initialFilePath,
    this.initialFileKind,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final SupabaseClient _supabase = Supabase.instance.client;
  final CryptoService _cryptoService = CryptoService();
  final MediaService _mediaService = MediaService();
  final StickerService _stickerService = StickerService();
  final TextEditingController _messageController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _forwardSearchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final ImagePicker _picker = ImagePicker();

  final AudioRecorder _audioRecorder = AudioRecorder();
  final AudioPlayer _audioPlayer = AudioPlayer();
  final FocusNode _inputFocusNode = FocusNode();

  List<Map<String, dynamic>> _messages = [];
  bool _isLoading = true;
  bool _isUploading = false;
  bool _isRecordingVoice = false;
  bool _showStickerPanel = false;
  bool _stickerAutoImport = false;
  int _voiceRecordSeconds = 0;
  Timer? _voiceTimer;
  String? _recordingPath;

  String? _currentPlayingUrl;
  bool _isPlayingAudio = false;

  double _voicePlaybackProgress = 0.0;
  int _voicePlaybackTotal = 0;

  bool _isOtherUserTyping = false;
  Timer? _typingDebounce;
  Timer? _typingBroadcastDebounce;
  DateTime? _otherUserLastSeen;

  Map<String, dynamic>? _pinnedMessage;
  Map<String, dynamic> _premiumLimits = const {};

  bool get _isPremiumUser => _premiumLimits['is_premium'] == true;

  bool _isSearching = false;
  String _searchQuery = '';

  RealtimeChannel? _chatChannel;
  RealtimeChannel? _readChannel;
  late String _chatKey;

  Map<String, dynamic>? _replyingToMessage;
  Map<String, dynamic>? _editingMessage;

  final Set<String> _animatedMessageIds = {};
  final Set<String> _deletedForMeIds = {};

  bool _isSelectionMode = false;
  final Set<String> _selectedMessageIds = {};

  List<Map<String, dynamic>>? _cachedChats;
  bool _isForwarding = false;

  String? _mentionQuery;
  List<Map<String, dynamic>>? _cachedMembers;

  Duration? _selectedTtl;
  // SYS//: «Чёрная дыра» — секунды жизни после прочтения получателем.
  int? _burnAfterReadSeconds;

  String? _highlightedMessageId;
  Timer? _highlightTimer;

  /// SYS//: режим кнопки записи — ГС или кружок (переключается свайпом).
  RecordMode _recordMode = RecordMode.voice;

  final Map<String, int> _uploadProgress = {};
  final Map<String, double> _downloadProgress = {};

  bool _isAdminOrOwner = false;
  bool _isMutedNotifications = false;
  bool _isAdminMuted = false;
  DateTime? _adminMuteUntil;
  bool _isReadOnly = false;

  final Set<String> _readMessageIds = {};
  final Map<String, int> _viewsCounts = {};

  final Map<String, bool> _showHeartMap = {};

  Timer? _pollingTimer;
  StreamSubscription<void>? _flagsSub;
  StreamSubscription<MessageDeliveryStatus>? _queueStatusSub;

  static const _uuid = Uuid();

  static const List<String> _quickEmojis = [
    '❤️', '😂', '🔥', '👍', '😢', '😮', '🎉', '💯', '😍', '🙏',
    '😡', '🤔', '👏', '✅', '❌', '👀', '🤯', '🥰', '😎', '🤝',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ChatScreen.currentOpenChatId = widget.chatId;

    final bytes = utf8.encode(widget.chatId);
    _chatKey = base64Url.encode(sha256.convert(bytes).bytes);

    _initAudioListeners();
    _checkPermissions();
    _loadPeerProfile();
    unawaited(_loadChatMembers().then((_) {
      if (mounted) setState(() {});
    }));
    _loadMessages();
    _loadPremiumLimits();
    if (widget.initialText?.trim().isNotEmpty == true) {
      _messageController.text = widget.initialText!;
    }
    if (widget.initialFilePath != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final file = File(widget.initialFilePath!);
        if (await file.exists() && mounted) {
          await _uploadAndSendFile(file, widget.initialFileKind ?? 'file');
        }
      });
    }
    _subscribeToMessages();
    _subscribeToReads();
    _markAsRead();
    _loadNotificationMuteState();

    _flagsSub = FeatureFlagsService.changes.listen((_) {
      if (mounted) setState(() {});
    });

    _queueStatusSub = OfflineQueueService.statusChanges.listen(_onQueueStatus);
    if (FeatureFlagsService.all.isEmpty) {
      FeatureFlagsService.refresh();
    }

    _pollingTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (mounted && !_isLoading && !_isSelectionMode) {
        _purgeExpired();
        _silentRefreshMessages();
      }
    });

    _messageController.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadMessages();
      _subscribeToMessages();
    }
  }

  // SYS//: удаляем из UI сообщения, чей срок жизни истёк (TTL / «чёрная дыра»).
  void _purgeExpired() {
    if (_messages.isEmpty) return;
    final now = DateTime.now();
    final expiredIds = <String>{};
    for (final m in _messages) {
      final raw = m['expires_at'];
      if (raw == null) continue;
      final dt = DateTime.tryParse(raw.toString());
      if (dt != null && !dt.isAfter(now)) {
        expiredIds.add(m['id'].toString());
      }
    }
    if (expiredIds.isEmpty) return;
    setState(() {
      _messages.removeWhere((m) => expiredIds.contains(m['id'].toString()));
    });
  }

  Future<void> _silentRefreshMessages() async {
    try {
      final response = await _supabase.rpc('get_visible_messages', params: {
        'p_chat_id': widget.chatId,
        'p_limit': 20,
      }).timeout(const Duration(seconds: 4));

      final list = List<Map<String, dynamic>>.from(response as List);
      if (list.isEmpty) return;

      final latestServerId = list.first['id'];
      final latestLocalId = _messages.isNotEmpty ? _messages.first['id'] : null;

      if (latestServerId != latestLocalId) {
        final uid = _supabase.auth.currentUser?.id;
        if (uid != null) {
          for (final msg in list) {
            msg['decrypted_content'] = _decryptMessage(msg['content']);
          }
          await DBService().saveMessagesBatch(list.reversed.toList(), userId: uid);

          if (mounted) {
            setState(() {
              final serverIds = list.map((m) => m['id']?.toString()).toSet();
              final unsynced = _messages.where((m) {
                final id = m['id']?.toString();
                return id != null &&
                    (m['isPending'] == true || m['isError'] == true) &&
                    !serverIds.contains(id);
              }).toList();

              _messages = [...list, ...unsynced];
              _messages.sort((a, b) => (b['created_at'] ?? '')
                  .toString()
                  .compareTo((a['created_at'] ?? '').toString()));
              _animatedMessageIds.addAll(_messages.map((m) => m['id'].toString()));
            });
            _markAsRead();
          }
        }
      }
    } catch (e) {
      // Тихо игнорируем ошибки сети
    }
  }

  Future<void> _loadPeerProfile() async {
    if (widget.chatType != 'direct' || widget.recipientId == null) return;
    try {
      final res = await _supabase.rpc('get_user_profile', params: {
        'p_target_id': widget.recipientId!,
      });

      if (res != null && res['last_seen'] != null) {
        if (mounted) {
          setState(() {
            _otherUserLastSeen = DateTime.tryParse(res['last_seen'].toString());
          });
        }
      }
    } catch (e) {
      debugPrint('SYS//: load peer profile err: $e');
    }
  }

  void _initAudioListeners() {
    _audioPlayer.onPlayerStateChanged.listen((state) {
      if (mounted) {
        setState(() => _isPlayingAudio = (state == PlayerState.playing));
      }
    });
    _audioPlayer.onDurationChanged.listen((d) {
      _voicePlaybackTotal = d.inMilliseconds;
    });
    _audioPlayer.onPositionChanged.listen((p) {
      if (_voicePlaybackTotal > 0 && mounted) {
        setState(() {
          _voicePlaybackProgress = (p.inMilliseconds / _voicePlaybackTotal).clamp(0.0, 1.0);
        });
        if (_voicePlaybackProgress >= 0.7 && _currentPlayingUrl != null) {
          final idx = _messages.indexWhere((m) => (m['decrypted_content'] ?? '')
              .toString()
              .contains(_currentPlayingUrl!));
          if (idx != -1) {
            final mId = _messages[idx]['id']?.toString();
            if (mId != null && !_readMessageIds.contains(mId)) {
              _markSingleRead(mId);
            }
          }
        }
      }
    });
    _audioPlayer.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() {
          _currentPlayingUrl = null;
          _isPlayingAudio = false;
          _voicePlaybackProgress = 0;
        });
      }
    });
  }

  Future<void> _markSingleRead(String messageId) async {
    if (messageId.length != 36) return;
    if (_readMessageIds.contains(messageId)) return;

    try {
      if (mounted) setState(() => _readMessageIds.add(messageId));
      await _supabase.from('message_reads').insert({
        'message_id': messageId,
        'user_id': _supabase.auth.currentUser?.id,
        'read_at': DateTime.now().toUtc().toIso8601String(),
      }).timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('SYS//: mark single read error: $e');
    }
  }

  Future<void> _checkPermissions() async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return;

    try {
      final row = await _supabase
          .from('chat_participants')
          .select('role')
          .eq('chat_id', widget.chatId)
          .eq('user_id', uid)
          .maybeSingle();
      final role = row?['role']?.toString() ?? 'member';

      final chat = await _supabase
          .from('chats')
          .select('is_channel, is_broadcast')
          .eq('id', widget.chatId)
          .maybeSingle();
      final isChannel = chat?['is_channel'] == true || widget.chatType == 'channel';
      final isBroadcast = chat?['is_broadcast'] == true;

      final mute = await _supabase
          .from('chat_member_mutes')
          .select('muted_until')
          .eq('chat_id', widget.chatId)
          .eq('user_id', uid)
          .maybeSingle();

      bool isMutedByAdmin = false;
      DateTime? muteUntil;
      if (mute != null) {
        final untilStr = mute['muted_until']?.toString();
        if (untilStr == null) {
          isMutedByAdmin = true;
        } else {
          final dt = DateTime.tryParse(untilStr);
          if (dt != null && dt.isAfter(DateTime.now())) {
            isMutedByAdmin = true;
            muteUntil = dt;
          }
        }
      }

      if (mounted) {
        setState(() {
          _isAdminOrOwner = (role == 'owner' || role == 'admin' || role == 'creator');
          _isAdminMuted = isMutedByAdmin;
          _adminMuteUntil = muteUntil;
          _isReadOnly = (isChannel || isBroadcast) && !_isAdminOrOwner;
        });
      }
    } catch (e) {
      debugPrint('SYS//: check permissions err: $e');
    }
  }

  Future<void> _loadNotificationMuteState() async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return;
    try {
      final row = await _supabase
          .from('chat_participants')
          .select('is_muted, mute_until')
          .eq('chat_id', widget.chatId)
          .eq('user_id', uid)
          .maybeSingle();
      if (row == null) return;
      final m = row['is_muted'] == true;
      final u = row['mute_until'];
      if (m) {
        if (u == null) {
          if (mounted) setState(() => _isMutedNotifications = true);
        } else {
          final dt = DateTime.tryParse(u.toString());
          if (dt != null && dt.isAfter(DateTime.now())) {
            if (mounted) setState(() => _isMutedNotifications = true);
          }
        }
      }
    } catch (e) {
      debugPrint('SYS//: load mute err: $e');
    }
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    _flagsSub?.cancel();
    _queueStatusSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    if (ChatScreen.currentOpenChatId == widget.chatId) {
      ChatScreen.currentOpenChatId = null;
    }
    if (_isRecordingVoice) {
      _audioRecorder.stop().then((path) {
        if (path != null) {
          final file = File(path);
          if (file.existsSync()) file.delete();
        }
      });
    }
    _cleanupChannel();
    _messageController.dispose();
    _searchController.dispose();
    _forwardSearchController.dispose();
    _scrollController.dispose();
    _inputFocusNode.dispose();
    _voiceTimer?.cancel();
    _typingDebounce?.cancel();
    _typingBroadcastDebounce?.cancel();
    _highlightTimer?.cancel();
    _audioRecorder.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  Future<void> _cleanupChannel() async {
    if (_chatChannel != null) {
      await _supabase.removeChannel(_chatChannel!);
      _chatChannel = null;
    }
    if (_readChannel != null) {
      await _supabase.removeChannel(_readChannel!);
      _readChannel = null;
    }
  }

  Future<void> _markAsRead() async {
    try {
      String? lastMsgId;
      for (var m in _messages) {
        if (m['id'] != null && m['id'].toString().length == 36) {
          lastMsgId = m['id'].toString();
          break;
        }
      }

      await _supabase.rpc('mark_chat_read', params: {
        'p_chat_id': widget.chatId,
        'p_last_message_id': lastMsgId as dynamic,
      }).timeout(const Duration(seconds: 4));
    } catch (e) {
      debugPrint('SYS//: Mark as read error: $e');
    }
  }

  Future<void> _loadMessages() async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return;

    try {
      final localRows = await DBService().getMessages(widget.chatId, userId: uid);
      if (localRows.isNotEmpty && mounted) {
        setState(() {
          final localList = localRows.map((msg) {
            final m = Map<String, dynamic>.from(msg);
            m['decrypted_content'] = _decryptMessage(m['content']);
            if (m['is_pinned'] == true) _pinnedMessage = m;
            return m;
          }).where((m) {
            final id = m['id']?.toString();
            if (id != null && _deletedForMeIds.contains(id)) return false;
            final exp = m['expires_at'];
            if (exp != null) {
              final dt = DateTime.tryParse(exp.toString());
              if (dt != null && dt.isBefore(DateTime.now())) return false;
            }
            return true;
          }).toList();

          _messages = localList.reversed.toList();
          _isLoading = false;
          _animatedMessageIds.addAll(_messages.map((m) => m['id'].toString()));
        });
        _scrollToBottom();
      }

      final response = await _supabase.rpc('get_visible_messages', params: {
        'p_chat_id': widget.chatId,
        'p_limit': 100,
      }).timeout(const Duration(seconds: 6));

      final list = List<Map<String, dynamic>>.from(response as List);
      if (list.isNotEmpty) {
        await DBService().saveMessagesBatch(list.reversed.toList(), userId: uid);
      }

      Map<String, dynamic>? pinned;
      for (final msg in list) {
        msg['decrypted_content'] = _decryptMessage(msg['content']);
        if (msg['is_pinned'] == true) pinned = msg;
        if (msg['views_count'] != null) {
          _viewsCounts[msg['id'].toString()] = msg['views_count'] as int;
        }
      }

      await _loadReadsForMessages(list);

      if (mounted) {
        setState(() {
          final serverIds = list.map((m) => m['id']?.toString()).toSet();
          final unsynced = _messages.where((m) {
            final id = m['id']?.toString();
            return id != null &&
                (m['isPending'] == true || m['isError'] == true) &&
                !serverIds.contains(id);
          }).toList();

          _messages = [...list, ...unsynced];
          _messages.sort((a, b) => (b['created_at'] ?? '')
              .toString()
              .compareTo((a['created_at'] ?? '').toString()));
          _pinnedMessage = pinned;
          _isLoading = false;
          _animatedMessageIds.addAll(_messages.map((m) => m['id'].toString()));
        });
        _scrollToBottom();
        _markAsRead();
      }
    } catch (e) {
      debugPrint('SYS//: Load messages error: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _onQueueStatus(MessageDeliveryStatus change) {
    if (!mounted) return;
    final idx = _messages.indexWhere((m) => m['id']?.toString() == change.id);
    if (idx == -1) return;
    setState(() {
      _messages[idx]['isPending'] = change.status == 'pending';
      _messages[idx]['isError'] = change.status == 'error';
    });
  }

  Future<void> _retryMessage(String id) async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return;

    setState(() {
      final idx = _messages.indexWhere((m) => m['id']?.toString() == id);
      if (idx != -1) {
        _messages[idx]['isPending'] = true;
        _messages[idx]['isError'] = false;
      }
    });

    await OfflineQueueService.retryMessage(id, userId: uid);
    final state = await OfflineQueueService.localState(id, userId: uid);
    if (!mounted) return;

    setState(() {
      final idx = _messages.indexWhere((m) => m['id']?.toString() == id);
      if (idx != -1) {
        _messages[idx]['isPending'] = state == 'pending';
        _messages[idx]['isError'] = state == 'error';
      }
    });

    if (state == 'error') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Отправить не удалось. Проверьте сеть и повторите.'),
          backgroundColor: Colors.redAccent,
          duration: Duration(seconds: 3),
        ),
      );
    }
  }

  Future<void> _loadReadsForMessages(List<Map<String, dynamic>> msgs) async {
    if (msgs.isEmpty) return;
    try {
      final ids = msgs
          .map((m) => m['id'].toString())
          .where((id) => id.length == 36)
          .toList();
      if (ids.isEmpty) return;

      final myId = _supabase.auth.currentUser?.id;
      if (myId == null) return;

      final res = await _supabase
          .from('message_reads')
          .select('message_id')
          .inFilter('message_id', ids)
          .neq('user_id', myId);

      for (var r in res) {
        _readMessageIds.add(r['message_id'].toString());
      }
    } catch (e) {
      debugPrint('SYS//: load reads err: $e');
    }
  }

  String _decryptMessage(dynamic content) {
    final rawContent = (content ?? '').toString();
    if (rawContent.isEmpty) return '';
    try {
      return _cryptoService.decryptText(rawContent, _chatKey);
    } catch (_) {
      return rawContent;
    }
  }

  /// Reads `[Tag]: value` (colon and spaces optional).
  ///
  /// Older builds stored `[Стикер]:url` without a space, so the parser must
  /// not depend on the exact separator.
  static String? _afterTag(String content, String tag) {
    final trimmed = content.trimLeft();
    if (!trimmed.startsWith(tag)) return null;

    var rest = trimmed.substring(tag.length).trimLeft();
    if (rest.startsWith(':')) rest = rest.substring(1).trimLeft();
    rest = rest.trim();
    return rest.isEmpty ? null : rest;
  }

  static String? _stickerUrlOf(String content) => _afterTag(content, '[Стикер]');

  // SYS//: форма кружка уходит вместе с сообщением: `[Кружок]: url|shape:<key>`.
  static const String _circleShapeMarker = '|shape:';

  static String? _circleShapeKeyOf(String content) {
    final idx = content.indexOf(_circleShapeMarker);
    if (idx == -1) return null;
    final key = content.substring(idx + _circleShapeMarker.length).trim();
    return key.isEmpty ? null : key;
  }

  static String _circleUrlOf(String content) {
    final rest = _afterTag(content, '[Кружок]');
    if (rest == null) return '';
    final idx = rest.indexOf(_circleShapeMarker);
    return (idx == -1 ? rest : rest.substring(0, idx)).trim();
  }

  /// Старые сообщения иногда содержат голый URL — превращаем в медиа-префикс.
  static String _normalizeMediaContent(String content) {
    final text = content.trim();
    if (text.isEmpty || text.startsWith('[')) return content;

    final imageRe = RegExp(
      r'^https?://\S+\.(jpg|jpeg|png|gif|webp)(\?\S*)?$',
      caseSensitive: false,
    );
    if (imageRe.hasMatch(text)) return '[Фотография]: $text';

    final fileRe = RegExp(
      r'^https?://\S+(/files/|\.(pdf|docx?|xlsx?|zip|rar|7z|mp4|mov|mp3|m4a|wav))(\?\S*)?$',
      caseSensitive: false,
    );
    if (fileRe.hasMatch(text)) return '[Файл]: $text';

    return content;
  }

  /// SYS//: продолжение группы фото (её отрисовывает первый элемент).
  bool _isPhotoContinuation(List<Map<String, dynamic>> messages, int index) {
    if (index == 0) return false;
    final prev = messages[index - 1];
    final cur = messages[index];
    if (prev['sender_id'] != cur['sender_id']) return false;
    final prevUrl = _photoUrlOf(
      (prev['decrypted_content'] ?? prev['content'] ?? '').toString(),
    );
    final curUrl = _photoUrlOf(
      (cur['decrypted_content'] ?? cur['content'] ?? '').toString(),
    );
    if (prevUrl == null || curUrl == null) return false;
    // Не склеиваем фото из разных «пачек» (разрыв > 60 секунд).
    final a = DateTime.tryParse((prev['created_at'] ?? '').toString());
    final b = DateTime.tryParse((cur['created_at'] ?? '').toString());
    if (a != null && b != null && a.difference(b).abs().inSeconds > 60) {
      return false;
    }
    return true;
  }

  /// SYS//: все фото текущей группы, начиная с [index].
  List<String> _photoGroupUrls(List<Map<String, dynamic>> messages, int index) {
    final urls = <String>[];
    final sender = messages[index]['sender_id'];
    final first = DateTime.tryParse(
      (messages[index]['created_at'] ?? '').toString(),
    );

    for (var i = index; i < messages.length; i++) {
      final m = messages[i];
      if (m['sender_id'] != sender) break;
      final url = _photoUrlOf(
        (m['decrypted_content'] ?? m['content'] ?? '').toString(),
      );
      if (url == null) break;
      final at = DateTime.tryParse((m['created_at'] ?? '').toString());
      if (first != null && at != null && at.difference(first).abs().inSeconds > 60) {
        break;
      }
      urls.add(url);
      if (urls.length >= 10) break;
    }
    return urls;
  }

  static String? _photoUrlOf(String content) {    final raw = _afterTag(content, '[Фотография]');
    if (raw == null) return null;
    final url = raw.split('|').first.trim();
    return url.isEmpty ? null : url;
  }

  Future<List<Map<String, dynamic>>> _loadChatMembers() async {
    if (_cachedMembers != null) return _cachedMembers!;
    try {
      final rows = await _supabase
          .from('chat_participants')
          .select('user_id')
          .eq('chat_id', widget.chatId);
      final ids = (rows as List)
          .map((e) => e['user_id']?.toString())
          .whereType<String>()
          .toList();
      if (ids.isEmpty) {
        _cachedMembers = [];
        return [];
      }
      final profiles = await _supabase
          .from('profiles_public')
          .select('id, username, full_name, avatar_url')
          .inFilter('id', ids);
      final list = List<Map<String, dynamic>>.from(profiles as List);
      list.sort((a, b) {
        final at = (a['username'] ?? '').toString().toLowerCase();
        final bt = (b['username'] ?? '').toString().toLowerCase();
        return at.compareTo(bt);
      });
      _cachedMembers = list;
      return list;
    } catch (e) {
      debugPrint('SYS//: loadChatMembers error: $e');
      return [];
    }
  }

  Future<void> _subscribeToMessages() async {
    await _cleanupChannel();

    _chatChannel = _supabase
        .channel('chat_${widget.chatId}')
        .onBroadcast(
      event: 'typing',
      callback: (payload) {
        final senderId = payload['sender_id'];
        if (senderId != _supabase.auth.currentUser?.id && mounted) {
          setState(() => _isOtherUserTyping = true);
          _typingDebounce?.cancel();
          _typingDebounce = Timer(const Duration(seconds: 3), () {
            if (mounted) setState(() => _isOtherUserTyping = false);
          });
        }
      },
    )
        .onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'messages',
      filter: PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'chat_id',
        value: widget.chatId,
      ),
      callback: (payload) async {
        if (!mounted) return;
        final uid = _supabase.auth.currentUser?.id;
        if (uid == null) return;

        if (payload.eventType == PostgresChangeEvent.insert) {
          final newRecord = Map<String, dynamic>.from(payload.newRecord);
          final newId = newRecord['id']?.toString() ?? '';
          if (_deletedForMeIds.contains(newId)) return;
          final exp = newRecord['expires_at'];
          if (exp != null) {
            final dt = DateTime.tryParse(exp.toString());
            if (dt != null && dt.isBefore(DateTime.now())) return;
          }
          newRecord['decrypted_content'] = _decryptMessage(newRecord['content']);
          await DBService().saveMessagesBatch([newRecord], userId: uid);
          if (mounted) {
            setState(() {
              _isOtherUserTyping = false;
              int existingIdx = _messages.indexWhere((m) => m['id'] == newRecord['id']);
              if (existingIdx == -1) {
                existingIdx = _messages.indexWhere((m) =>
                m['isPending'] == true &&
                    m['sender_id'] == newRecord['sender_id'] &&
                    m['content'] == newRecord['content']);
              }
              if (existingIdx != -1) {
                final oldId = _messages[existingIdx]['id'].toString();
                _messages[existingIdx] = newRecord;
                _animatedMessageIds.add(oldId);
                _animatedMessageIds.add(newRecord['id'].toString());
              } else {
                _messages.insert(0, newRecord);
                // SYS//: входящее сообщение — короткий локальный сигнал.
                if (newRecord['sender_id'] != uid) {
                  unawaited(SoundService.playIncoming());
                }
              }
              if (newRecord['is_pinned'] == true) {
                _pinnedMessage = newRecord;
              }
            });
            _scrollToBottom();
            _markAsRead();
          }
        } else if (payload.eventType == PostgresChangeEvent.update) {
          final updated = Map<String, dynamic>.from(payload.newRecord);
          updated['decrypted_content'] = _decryptMessage(updated['content']);
          await DBService().saveMessagesBatch([updated], userId: uid);
          if (mounted) {
            setState(() {
              final idx = _messages.indexWhere((m) => m['id'] == updated['id']);
              if (idx != -1) _messages[idx] = updated;
              if (updated['is_pinned'] == true) {
                _pinnedMessage = updated;
              } else if (_pinnedMessage?['id'] == updated['id']) {
                _pinnedMessage = null;
              }
              if (updated['views_count'] != null) {
                _viewsCounts[updated['id'].toString()] = updated['views_count'];
              }
            });
          }
        } else if (payload.eventType == PostgresChangeEvent.delete) {
          final oldId = payload.oldRecord['id'];
          await DBService().deleteMessage(oldId, userId: uid);
          if (mounted) {
            setState(() {
              _messages.removeWhere((m) => m['id'] == oldId);
              _animatedMessageIds.remove(oldId);
              _selectedMessageIds.remove(oldId?.toString());
              if (_pinnedMessage?['id'] == oldId) _pinnedMessage = null;
            });
          }
        }
      },
    );

    _chatChannel?.subscribe((status, error) {
      debugPrint('SYS//: Chat channel status: $status, error: $error');
      if (status == RealtimeSubscribeStatus.channelError) {
        debugPrint('SYS//: Channel error, reconnecting in 3s...');
        Future.delayed(const Duration(seconds: 3), () {
          if (mounted) _subscribeToMessages();
        });
      }
    });
  }

  Future<void> _subscribeToReads() async {
    _readChannel = _supabase
        .channel('reads_${widget.chatId}')
        .onPostgresChanges(
      event: PostgresChangeEvent.insert,
      schema: 'public',
      table: 'message_reads',
      callback: (payload) {
        if (!mounted) return;
        final mId = payload.newRecord['message_id']?.toString();
        final uId = payload.newRecord['user_id']?.toString();
        if (mId != null && uId != _supabase.auth.currentUser?.id) {
          setState(() => _readMessageIds.add(mId));
        }
      },
    )
        .subscribe();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(0.0,
            duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      }
    });
  }

  void _scrollToMessage(String msgId, {bool highlight = false}) {
    final idx = _messages.indexWhere((m) => m['id']?.toString() == msgId);
    if (idx == -1) return;

    if (_scrollController.hasClients) {
      _scrollController.animateTo(idx * 80.0,
          duration: const Duration(milliseconds: 400), curve: Curves.easeInOut);
    }

    if (highlight && mounted) {
      setState(() => _highlightedMessageId = msgId);
      _highlightTimer?.cancel();
      _highlightTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _highlightedMessageId = null);
      });
    }
  }

  void _onTextChanged(String text) {
    // SYS//: в призрачном режиме не рассылаем «печатает…».
    if (text.isNotEmpty && _chatChannel != null && !GhostMode.enabled.value) {
      if (_typingBroadcastDebounce?.isActive != true) {
        _chatChannel!.sendBroadcastMessage(
          event: 'typing',
          payload: {'sender_id': _supabase.auth.currentUser?.id},
        );
        _typingBroadcastDebounce = Timer(const Duration(milliseconds: 1500), () {});
      }
    }

    final sel = _messageController.selection;
    final cursorPos = sel.baseOffset;
    String? newMentionQuery;

    if (cursorPos > 0) {
      final upToCursor = text.substring(0, cursorPos);
      final match = RegExp(r'@([a-zA-Z0-9_]*)$').firstMatch(upToCursor);
      if (match != null) {
        newMentionQuery = match.group(1) ?? '';
      }
    }

    setState(() {
      _mentionQuery = newMentionQuery;
    });

    if (newMentionQuery != null && _cachedMembers == null) {
      _loadChatMembers();
    }
  }

  void _insertMention(String username) {
    final text = _messageController.text;
    final cursorPos = _messageController.selection.baseOffset;
    if (cursorPos < 0) return;

    final upToCursor = text.substring(0, cursorPos);
    final match = RegExp(r'@([a-zA-Z0-9_]*)$').firstMatch(upToCursor);
    if (match == null) return;

    final start = match.start;
    final newText = text.substring(0, start) + '@$username ' + text.substring(cursorPos);
    final newOffset = start + username.length + 2;

    _messageController.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newOffset),
    );

    setState(() => _mentionQuery = null);
  }

  List<String> _extractMentions(String text) {
    final matches = RegExp(r'@([a-zA-Z0-9_]{3,20})').allMatches(text);
    final seen = <String>{};
    for (final m in matches) {
      final u = m.group(1);
      if (u != null && u.isNotEmpty) seen.add(u.toLowerCase());
    }
    return seen.toList();
  }

  void _enterSelectionMode(String msgId) {
    HapticFeedback.mediumImpact();
    setState(() {
      _isSelectionMode = true;
      _selectedMessageIds.clear();
      _selectedMessageIds.add(msgId);
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _isSelectionMode = false;
      _selectedMessageIds.clear();
    });
  }

  void _toggleSelection(String msgId) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedMessageIds.contains(msgId)) {
        _selectedMessageIds.remove(msgId);
        if (_selectedMessageIds.isEmpty) _isSelectionMode = false;
      } else {
        _selectedMessageIds.add(msgId);
      }
    });
  }

  void _selectAllVisible() {
    setState(() {
      for (final m in _messages) {
        final id = m['id']?.toString();
        if (id != null) _selectedMessageIds.add(id);
      }
    });
  }

  Future<void> _deleteSelectedMessages() async {
    if (_selectedMessageIds.isEmpty) return;
    final ids = _selectedMessageIds.toList();
    final count = ids.length;

    final myId = _supabase.auth.currentUser?.id;
    final hasMyOwn = _messages.any(
            (m) => ids.contains(m['id']?.toString()) && m['sender_id'] == myId);

    final scope = await _showDeleteDialog(
        count: count, canDeleteForAll: hasMyOwn || _isAdminOrOwner);
    if (scope == null) return;

    final forAll = scope == 'all';
    setState(() {
      _messages.removeWhere((m) => ids.contains(m['id']?.toString()));
      for (final id in ids) _deletedForMeIds.add(id);
      _isSelectionMode = false;
      _selectedMessageIds.clear();
    });

    int okCount = 0;
    int failCount = 0;
    for (final id in ids) {
      try {
        await _supabase.rpc('delete_message', params: {
          'p_message_id': id,
          'p_for_all': forAll,
        }).timeout(const Duration(seconds: 5));
        if (myId != null) await DBService().deleteMessage(id, userId: myId);
        okCount++;
      } catch (e) {
        debugPrint('SYS//: delete_message RPC error for $id: $e');
        failCount++;
      }
    }

    if (!mounted) return;
    final msg = failCount == 0
        ? 'Удалено: $okCount'
        : 'Удалено: $okCount, ошибок: $failCount';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<String?> _showDeleteDialog(
      {required int count, required bool canDeleteForAll}) async {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;

    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: primary.withValues(alpha: 0.25)),
        ),
        title: Text(
          'Удалить $count ${_pluralMessages(count)}?',
          style: TextStyle(
              color: primary,
              fontFamily: 'monospace',
              fontSize: 15,
              fontWeight: FontWeight.w700),
        ),
        content: Text(
          '• У меня — только вы перестанете их видеть.\n'
              '• У всех — исчезнут у собеседников тоже.',
          style: TextStyle(
              color: primary.withValues(alpha: 0.7),
              fontSize: 11.5,
              height: 1.5,
              fontFamily: 'monospace'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Отмена', style: TextStyle(color: primary.withValues(alpha: 0.7)))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'me'),
              child: const Text('Удалить у меня',
                  style: TextStyle(color: Color(0xFFFFBB44), fontWeight: FontWeight.w700))),
          if (canDeleteForAll)
            TextButton(
                onPressed: () => Navigator.pop(ctx, 'all'),
                child: const Text('Удалить у всех',
                    style: TextStyle(color: Color(0xFFFF6B7A), fontWeight: FontWeight.w700))),
        ],
      ),
    );
  }

  String _pluralMessages(int n) {
    if (n % 10 == 1 && n % 100 != 11) return 'сообщение';
    if (n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 10 || n % 100 >= 20)) return 'сообщения';
    return 'сообщений';
  }

  Future<List<Map<String, dynamic>>> _loadUserChats() async {
    if (_cachedChats != null) return _cachedChats!;
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return [];

    try {
      final participants = await _supabase
          .from('chat_participants')
          .select('chat_id')
          .eq('user_id', uid)
          .timeout(const Duration(seconds: 6));
      final chatIds = (participants as List)
          .map((e) => e['chat_id']?.toString())
          .whereType<String>()
          .toList();

      if (chatIds.isEmpty) {
        _cachedChats = [];
        return [];
      }

      final chats = await _supabase
          .from('chats')
          .select('*')
          .inFilter('id', chatIds)
          .timeout(const Duration(seconds: 6));
      final list = List<Map<String, dynamic>>.from(chats as List);
      list.sort((a, b) {
        final aCur = a['id'] == widget.chatId ? 1 : 0;
        final bCur = b['id'] == widget.chatId ? 1 : 0;
        if (aCur != bCur) return aCur.compareTo(bCur);
        final at = (a['title'] ?? '').toString().toLowerCase();
        final bt = (b['title'] ?? '').toString().toLowerCase();
        return at.compareTo(bt);
      });
      _cachedChats = list;
      return list;
    } catch (e) {
      debugPrint('SYS//: loadUserChats error: $e');
      return [];
    }
  }

  Future<String?> _showForwardChatPicker() async {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;

    _forwardSearchController.clear();
    String filter = '';

    return showModalBottomSheet<String>(
      context: context,
      backgroundColor: surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return DraggableScrollableSheet(
              initialChildSize: 0.7,
              minChildSize: 0.4,
              maxChildSize: 0.95,
              expand: false,
              builder: (_, scrollCtrl) {
                return Column(
                  children: [
                    const SizedBox(height: 10),
                    Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                            color: Colors.grey.withValues(alpha: 0.3),
                            borderRadius: BorderRadius.circular(2))),
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          Icon(Icons.forward, color: primary, size: 18),
                          const SizedBox(width: 8),
                          Text('// ПЕРЕСЛАТЬ В ЧАТ',
                              style: TextStyle(
                                  color: primary,
                                  fontSize: 12,
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.2)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: TextField(
                        controller: _forwardSearchController,
                        style: TextStyle(color: primary),
                        decoration: InputDecoration(
                          hintText: 'Поиск чата...',
                          hintStyle: TextStyle(color: primary.withValues(alpha: 0.4), fontSize: 13),
                          prefixIcon: Icon(Icons.search, color: primary.withValues(alpha: 0.6), size: 20),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: primary.withValues(alpha: 0.25))),
                          enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: primary.withValues(alpha: 0.25))),
                          focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: primary)),
                        ),
                        onChanged: (v) {
                          setModalState(() => filter = v.trim().toLowerCase());
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: FutureBuilder<List<Map<String, dynamic>>>(
                        future: _loadUserChats(),
                        builder: (context, snapshot) {
                          if (snapshot.connectionState == ConnectionState.waiting) {
                            return Center(child: CircularProgressIndicator(color: primary));
                          }
                          final chats = snapshot.data ?? [];
                          final filtered = filter.isEmpty
                              ? chats
                              : chats.where((c) => (c['title'] ?? '').toString().toLowerCase().contains(filter)).toList();

                          if (filtered.isEmpty) {
                            return Center(
                                child: Text('// НЕТ ЧАТОВ',
                                    style: TextStyle(
                                        color: primary.withValues(alpha: 0.5),
                                        fontFamily: 'monospace',
                                        fontSize: 12)));
                          }

                          return ListView.builder(
                            controller: scrollCtrl,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                            itemCount: filtered.length,
                            itemBuilder: (_, i) {
                              final c = filtered[i];
                              final isCurrent = c['id'] == widget.chatId;
                              final title = (c['title'] ?? 'Без названия').toString();
                              final avatar = c['avatar_url']?.toString();
                              final type = c['type']?.toString() ?? 'direct';

                              return Opacity(
                                opacity: isCurrent ? 0.4 : 1.0,
                                child: Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: isCurrent ? null : () => Navigator.pop(ctx, c['id']),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                      child: Row(
                                        children: [
                                          CircleAvatar(
                                            radius: 20,
                                            backgroundColor: primary.withValues(alpha: 0.15),
                                            backgroundImage: (avatar != null && avatar.isNotEmpty)
                                                ? CachedNetworkImageProvider(avatar, maxWidth: 160)
                                                : null,
                                            child: (avatar == null || avatar.isEmpty)
                                                ? Text(title.isNotEmpty ? title[0].toUpperCase() : '?',
                                                style: TextStyle(color: primary, fontWeight: FontWeight.w700))
                                                : null,
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(title,
                                                    style: const TextStyle(
                                                        color: Colors.white,
                                                        fontWeight: FontWeight.w600,
                                                        fontSize: 14),
                                                    overflow: TextOverflow.ellipsis),
                                                if (isCurrent)
                                                  Text('(текущий чат)',
                                                      style: TextStyle(
                                                          color: primary.withValues(alpha: 0.5),
                                                          fontSize: 10,
                                                          fontFamily: 'monospace'))
                                                else
                                                  Text(
                                                      type == 'channel' ? 'канал' : type == 'group' ? 'группа' : 'личный чат',
                                                      style: const TextStyle(color: Colors.grey, fontSize: 11)),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  Future<void> _forwardSelectedMessages() async {
    if (_selectedMessageIds.isEmpty || _isForwarding) return;

    final sourceIds = _selectedMessageIds.toList();
    final targetChatId = await _showForwardChatPicker();
    if (targetChatId == null) return;

    setState(() => _isForwarding = true);

    try {
      final ok = await _performForward(sourceIds, targetChatId);

      if (!mounted) return;
      setState(() {
        _isForwarding = false;
        _isSelectionMode = false;
        _selectedMessageIds.clear();
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ok ? 'Переслано: ${sourceIds.length}' : 'Часть сообщений не удалось переслать')),
      );
    } catch (e) {
      debugPrint('SYS//: forward error: $e');
      if (mounted) {
        setState(() => _isForwarding = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка пересылки: $e')));
      }
    }
  }

  Future<void> _forwardOne(Map<String, dynamic> msg) async {
    if (_isForwarding) return;
    final targetChatId = await _showForwardChatPicker();
    if (targetChatId == null) return;

    setState(() => _isForwarding = true);
    try {
      final ok = await _performForward([msg['id'].toString()], targetChatId);
      if (!mounted) return;
      setState(() => _isForwarding = false);
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ok ? 'Переслано' : 'Не удалось переслать')));
    } catch (e) {
      debugPrint('SYS//: forwardOne error: $e');
      if (mounted) {
        setState(() => _isForwarding = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка пересылки: $e')));
      }
    }
  }

  Future<bool> _performForward(List<String> sourceIds, String targetChatId) async {
    if (targetChatId == widget.chatId) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Нельзя переслать в тот же чат')));
      }
      return false;
    }

    final targetKey = base64Url.encode(sha256.convert(utf8.encode(targetChatId)).bytes);
    int ok = 0;

    for (final sourceId in sourceIds) {
      final idx = _messages.indexWhere((m) => m['id'].toString() == sourceId);
      if (idx == -1) continue;

      final src = _messages[idx];
      final encryptedSrc = src['content']?.toString() ?? '';
      if (encryptedSrc.isEmpty) continue;

      String plain;
      try {
        plain = _cryptoService.decryptText(encryptedSrc, _chatKey);
      } catch (e) {
        debugPrint('SYS//: decrypt for forward failed: $e');
        continue;
      }

      final reEncrypted = _cryptoService.encryptText(plain, targetKey);
      final previewSrc = src['preview']?.toString() ?? plain;
      final preview = previewSrc.length > 120 ? '${previewSrc.substring(0, 120)}…' : previewSrc;

      try {
        await _supabase.rpc('forward_message', params: {
          'p_source_message_id': sourceId,
          'p_target_chat_id': targetChatId,
          'p_new_content': reEncrypted,
          'p_new_preview': preview,
        }).timeout(const Duration(seconds: 8));
        ok++;
      } catch (e) {
        debugPrint('SYS//: forward_message RPC error for $sourceId: $e');
      }
    }

    return ok == sourceIds.length;
  }

  Future<void> _sendMessage({
    required String text,
    String? previewOverride,
    String? localId,
  }) async {
    if (_isReadOnly) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('В этом чате могут писать только администраторы')));
      return;
    }
    if (_isAdminMuted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Вы заглушены и не можете отправлять сообщения')));
      return;
    }

    final cleanText = text.trim();
    if (cleanText.isEmpty) return;

    // SYS//: тактильный отклик на отправку.
    HapticFeedback.lightImpact();

    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return;

    _messageController.clear();
    setState(() => _mentionQuery = null);

    if (_editingMessage != null) {
      final msgId = _editingMessage!['id'];
      final encryptedText = _cryptoService.encryptText(cleanText, _chatKey);
      final previewText = previewOverride ??
          (cleanText.length > 120 ? '${cleanText.substring(0, 120)}…' : cleanText);
      final mentions = _extractMentions(cleanText);

      setState(() => _editingMessage = null);

      try {
        await _supabase
            .from('messages')
            .update({
          'content': encryptedText,
          'preview': previewText,
          'mentions': mentions.isEmpty ? null : mentions,
          'is_edited': true,
          'edited_at': DateTime.now().toUtc().toIso8601String(),
        })
            .eq('id', msgId)
            .timeout(const Duration(seconds: 5));

        final idx = _messages.indexWhere((m) => m['id'] == msgId);
        if (idx != -1) {
          final updatedMsg = Map<String, dynamic>.from(_messages[idx]);
          updatedMsg['content'] = encryptedText;
          updatedMsg['decrypted_content'] = cleanText;
          updatedMsg['is_edited'] = true;
          updatedMsg['edited_at'] = DateTime.now().toUtc().toIso8601String();

          await DBService().saveMessagesBatch([updatedMsg], userId: userId);
          if (mounted) setState(() => _messages[idx] = updatedMsg);
        }
      } catch (e) {
        debugPrint('SYS//: Edit error: $e');
      }
      return;
    }

    final encryptedText = _cryptoService.encryptText(cleanText, _chatKey);
    final replyId = _replyingToMessage?['id'];
    final ttl = _selectedTtl;
    final burnSeconds = _burnAfterReadSeconds;
    final mentions = _extractMentions(cleanText);

    setState(() {
      _replyingToMessage = null;
      _selectedTtl = null;
      _burnAfterReadSeconds = null;
    });

    final previewText = previewOverride ??
        (cleanText.length > 120 ? '${cleanText.substring(0, 120)}…' : cleanText);
    final String localMsgId = localId ?? _uuid.v4();
    final DateTime nowUtc = DateTime.now().toUtc();
    final DateTime? expiresAt = ttl != null ? nowUtc.add(ttl) : null;

    final newMessageMap = {
      'id': localMsgId,
      'chat_id': widget.chatId,
      'sender_id': userId,
      'content': encryptedText,
      'decrypted_content': cleanText,
      'reply_to': replyId,
      'created_at': nowUtc.toIso8601String(),
      'expires_at': expiresAt?.toIso8601String(),
      'burn_after_read_seconds': burnSeconds,
      'mentions': mentions,
      'isPending': true,
    };

    // SYS//: кружок/медиа уже висит в списке как «загружается» — обновляем
    // его на месте, а не вставляем второй экземпляр с тем же id.
    final existingIdx =
        _messages.indexWhere((m) => m['id']?.toString() == localMsgId);
    setState(() {
      if (existingIdx != -1) {
        _messages[existingIdx] = {
          ..._messages[existingIdx],
          ...newMessageMap,
          'localMediaPath': null,
        };
      } else {
        _messages.insert(0, newMessageMap);
      }
    });
    _scrollToBottom();

    await DBService().saveMessagesBatch([newMessageMap], userId: userId);

    try {
      await OfflineQueueService.handleOutgoingMessage(
        id: localMsgId,
        chatId: widget.chatId,
        senderId: userId,
        content: encryptedText,
        type: 'text',
        replyTo: replyId,
        preview: previewText,
        ttl: ttl,
        burnAfterReadSeconds: burnSeconds,
      );

      final state = await OfflineQueueService.localState(localMsgId, userId: userId);

      if (mounted) {
        final idx = _messages.indexWhere((m) => m['id'] == localMsgId);
        if (idx != -1) {
          setState(() {
            _messages[idx]['isPending'] = state == 'pending';
            _messages[idx]['isError'] = state == 'error';
          });
        }
        if (state == 'error') {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Отправить не удалось. Нажмите «Повторить» у сообщения.'),
              backgroundColor: Colors.redAccent,
              duration: Duration(seconds: 3),
            ),
          );
        } else if (state == 'pending') {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Сообщение в очереди — уйдёт автоматически'),
              duration: Duration(seconds: 3),
            ),
          );
        }
      }
    } catch (e) {
      debugPrint('SYS//: send error: $e');
      String state = 'pending';
      try {
        state = await OfflineQueueService.localState(localMsgId, userId: userId);
      } catch (_) {}
      if (mounted) {
        setState(() {
          final idx = _messages.indexWhere((m) => m['id'] == localMsgId);
          if (idx != -1) {
            _messages[idx]['isPending'] = state == 'pending';
            _messages[idx]['isError'] = state == 'error';
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Сообщение сохранено. Отправим, когда появится сеть.'),
            duration: Duration(seconds: 3),
          ),
        );
      }
    }
  }

  Future<void> _sendSticker(String stickerUrl) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return;

    final content = '[Стикер]: $stickerUrl';
    final previewText = '🎨 Стикер';

    await _sendMessage(text: content, previewOverride: previewText);
  }

  Future<void> _togglePinMessage(Map<String, dynamic> msg) async {
    final isAlreadyPinned = msg['is_pinned'] == true;
    try {
      await _supabase
          .from('messages')
          .update({'is_pinned': !isAlreadyPinned})
          .eq('id', msg['id'])
          .timeout(const Duration(seconds: 5));

      if (mounted) {
        setState(() {
          msg['is_pinned'] = !isAlreadyPinned;
          _pinnedMessage = !isAlreadyPinned ? msg : null;
        });
      }
    } catch (e) {
      debugPrint('SYS//: Pin message error: $e');
    }
  }

  Future<void> _uploadAndSendFile(File file, String kind, {String? localMsgId}) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return;

    final msgId = localMsgId ?? _uuid.v4();
    // SYS//: оптимистичное появление кружка — вставляем плейсхолдер сразу
    // после записи, ещё до загрузки на сервер. Плеер читает локальный файл.
    final optimisticCircle = kind == 'video_note';
    if (optimisticCircle) {
      setState(() {
        _messages.removeWhere((m) => m['id']?.toString() == msgId);
        _messages.insert(0, {
          'id': msgId,
          'chat_id': widget.chatId,
          'sender_id': userId,
          'content': '',
          'decrypted_content': '[Кружок]: local:${file.path}',
          'created_at': DateTime.now().toUtc().toIso8601String(),
          'isPending': true,
          'isUploading': true,
          'localMediaPath': file.path,
        });
      });
      _scrollToBottom();
    }

    setState(() {
      _uploadProgress[msgId] = 0;
      _isUploading = true;
    });

    try {
      final result = await _mediaService.uploadMedia(
        file: file,
        chatId: widget.chatId,
        kind: kind,
        onProgress: (p) {
          if (mounted) setState(() => _uploadProgress[msgId] = p);
        },
      );

      if (result.error != null || result.publicUrl == null) {
        if (mounted) {
          setState(() {
            _uploadProgress.remove(msgId);
            if (optimisticCircle) {
              _messages.removeWhere((m) => m['id']?.toString() == msgId);
            }
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text('Ошибка загрузки: ${result.error ?? "неизвестно"}'),
                backgroundColor: AtherColors.error),
          );
        }
        return;
      }

      final url = result.publicUrl!;
      final thumb = result.thumbnailUrl;
      final w = result.width;
      final h = result.height;

      String content;
      String preview;

      switch (kind) {
        case 'image':
        case 'album_item':
          content = '[Фотография]: $url' +
              (thumb != null ? '|thumb:$thumb' : '') +
              (w != null && h != null ? '|size:$w x$h' : '');
          preview = '📷 Фотография';
          break;
        case 'voice':
          content = '[Голосовое сообщение]: $url';
          preview = '🎤 Голосовое сообщение';
          break;
        case 'video_note':
          // SYS//: кружок — видео-заметка с формой и кольцом прогресса.
          final shapeKey = CustomShapeStore.messageShapeKey;
          content = '[Кружок]: $url' +
              (shapeKey != null ? '|shape:$shapeKey' : '');
          preview = '⭕ Кружок';
          break;
        default:
          content = '[Файл]: $url';
          preview = '📎 Файл';
      }

      await _sendMessage(text: content, previewOverride: preview, localId: msgId);
    } catch (e) {
      debugPrint('SYS//: upload error: $e');
      if (mounted) {
        setState(() {
          if (optimisticCircle) {
            _messages.removeWhere((m) => m['id']?.toString() == msgId);
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Ошибка: $e'), backgroundColor: AtherColors.error));
      }
    } finally {
      if (mounted) {
        setState(() => _isUploading = false);
        Future.delayed(const Duration(milliseconds: 500), () {
          if (mounted) setState(() => _uploadProgress.remove(msgId));
        });
      }
    }
  }

  Future<void> _pickAndSendImageCamera() async {
    final XFile? x = await _picker.pickImage(source: ImageSource.camera, imageQuality: 92);
    if (x == null) return;

    if (!mounted) return;
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final edited = await Navigator.push<File?>(
      context,
      MaterialPageRoute(
        builder: (_) => PhotoEditorScreen(
          source: File(x.path),
          primary: theme.primaryColor,
          surface: theme.surfaceColor,
        ),
      ),
    );
    if (edited != null) {
      await _uploadAndSendFile(edited, 'image');
    }
  }

  Future<void> _pickAndSendAlbum() async {
    if (!mounted) return;
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final files = await Navigator.push<List<File>?>(
      context,
      MaterialPageRoute(
        builder: (_) => AlbumPickerScreen(
          primary: theme.primaryColor,
          surface: theme.surfaceColor,
          bg: theme.backgroundColor,
        ),
      ),
    );
    if (files == null || files.isEmpty) return;

    for (final f in files) {
      await _uploadAndSendFile(f, 'album_item');
    }
  }

  Future<void> _loadPremiumLimits() async {
    try {
      final limits = await PremiumService().getUserLimits();
      if (mounted) setState(() => _premiumLimits = limits);
    } catch (e) {
      debugPrint('SYS// PREMIUM: limits load error: $e');
    }
  }

  Future<bool> _requirePremium(String feature) async {
    if (_isPremiumUser) return true;

    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final primary = theme.primaryColor;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.surfaceColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: primary.withValues(alpha: 0.35)),
        ),
        title: Row(
          children: [
            const Icon(Icons.lock_outline, color: Color(0xFFFFC560), size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                feature.toUpperCase(),
                style: TextStyle(
                  color: primary,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          '«$feature» доступно в Ather Premium.\n'
          'Оформите подписку, чтобы снять ограничения.',
          style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ПОЗЖЕ', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: primary,
              foregroundColor: Colors.black,
            ),
            child: const Text('PREMIUM'),
          ),
        ],
      ),
    );

    if (go == true && mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const PremiumScreen()),
      );
      await _loadPremiumLimits();
    }
    return false;
  }

  Future<void> _pickAndSendDocument() async {
    final result = await FilePicker.platform.pickFiles();
    if (result == null || result.files.single.path == null) return;

    final file = File(result.files.single.path!);
    final sizeMb = (await file.length()) / (1024 * 1024);
    final maxMb = (_premiumLimits['max_file_mb'] as num?)?.toInt() ?? 20;
    if (sizeMb > maxMb && !_isPremiumUser) {
      await _requirePremium('Файлы больше $maxMb МБ');
      return;
    }

    await _uploadAndSendFile(file, 'file');
  }

  Future<void> _startVoiceRecording() async {
    if (!await _requirePremium('Голосовой ввод')) return;
    try {
      if (await _audioRecorder.hasPermission()) {
        final dir = await getTemporaryDirectory();
        _recordingPath = '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';

        await _audioRecorder.start(
            const RecordConfig(encoder: AudioEncoder.aacLc),
            path: _recordingPath!);

        if (mounted) {
          setState(() {
            _isRecordingVoice = true;
            _voiceRecordSeconds = 0;
          });
        }

        _voiceTimer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (mounted) setState(() => _voiceRecordSeconds++);
        });
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Разрешение на микрофон не получено')));
        }
      }
    } catch (e) {
      debugPrint('SYS//: Start voice recording error: $e');
    }
  }

  Future<void> _stopAndSendVoiceRecording() async {
    _voiceTimer?.cancel();
    try {
      final path = await _audioRecorder.stop();
      if (mounted) setState(() => _isRecordingVoice = false);
      if (path != null && File(path).existsSync()) {
        await _uploadAndSendFile(File(path), 'voice');
      }
    } catch (e) {
      debugPrint('SYS//: Stop voice recording error: $e');
      if (mounted) setState(() => _isRecordingVoice = false);
    }
  }

  Future<void> _cancelVoiceRecording() async {
    _voiceTimer?.cancel();
    try {
      final path = await _audioRecorder.stop();
      if (path != null) {
        final file = File(path);
        if (file.existsSync()) await file.delete();
      }
    } catch (e) {
      debugPrint('SYS//: Cancel voice recording error: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isRecordingVoice = false;
          _voiceRecordSeconds = 0;
        });
      }
    }
  }

  Future<void> _togglePlayAudio(String url) async {
    try {
      if (_currentPlayingUrl == url && _isPlayingAudio) {
        await _audioPlayer.pause();
      } else {
        await _audioPlayer.stop();
        await _audioPlayer.play(UrlSource(url));
        if (mounted) {
          setState(() {
            _currentPlayingUrl = url;
            _voicePlaybackProgress = 0;
          });
        }

        final msgIdx = _messages.indexWhere(
                (m) => (m['decrypted_content'] ?? '').toString().contains(url));
        if (msgIdx != -1) {
          final msgId = _messages[msgIdx]['id']?.toString();
          if (msgId != null && msgId.length == 36) _markSingleRead(msgId);
        }
      }
    } catch (e) {
      debugPrint('SYS//: Play audio error: $e');
    }
  }

  Future<void> _sendReaction(String msgId, String emoji) async {
    final idx = _messages.indexWhere((m) => m['id'] == msgId);
    if (idx == -1) return;

    final Map<String, dynamic> oldMsg = Map<String, dynamic>.from(_messages[idx]);
    final currentReactions = _messages[idx]['reactions'];
    List<dynamic> list = [];
    if (currentReactions is List) {
      list = List<dynamic>.from(currentReactions);
    } else if (currentReactions is String) {
      try {
        final decoded = jsonDecode(currentReactions);
        if (decoded is List) list = List<dynamic>.from(decoded);
      } catch (_) {}
    }

    final userId = _supabase.auth.currentUser?.id;
    final alreadyHas = list.any((r) => r is Map && r['user_id'] == userId && r['emoji'] == emoji);

    if (alreadyHas) {
      list.removeWhere((r) => r is Map && r['user_id'] == userId && r['emoji'] == emoji);
    } else {
      list.add({
        'user_id': userId,
        'emoji': emoji,
        'created_at': DateTime.now().toUtc().toIso8601String()
      });
    }

    if (mounted) setState(() => _messages[idx]['reactions'] = list);

    try {
      final result = await _supabase.rpc('toggle_message_reaction', params: {
        'p_message_id': msgId,
        'p_emoji': emoji
      }).timeout(const Duration(seconds: 6));

      if (mounted && result is List) {
        final newIdx = _messages.indexWhere((m) => m['id'] == msgId);
        if (newIdx != -1) setState(() => _messages[newIdx]['reactions'] = result);
      }
    } catch (e) {
      debugPrint('SYS//: reaction error: $e');
      if (mounted) {
        final newIdx = _messages.indexWhere((m) => m['id'] == msgId);
        if (newIdx != -1) setState(() => _messages[newIdx] = oldMsg);
      }
    }
  }

  void _showImageViewer(String imageUrl) {
    final myId = _supabase.auth.currentUser?.id;

    final photos = <ChatPhotoItem>[];
    for (final msg in _messages.reversed) {
      final content = (msg['decrypted_content'] ?? '').toString();
      final url = _photoUrlOf(content);
      if (url == null) continue;

      photos.add(ChatPhotoItem(
        url: url,
        messageId: msg['id']?.toString(),
        isMine: msg['sender_id']?.toString() == myId,
      ));
    }

    if (photos.isEmpty) return;

    var initialIndex = photos.indexWhere((p) => p.url == imageUrl);
    if (initialIndex < 0) {
      photos.add(ChatPhotoItem(url: imageUrl, isMine: false));
      initialIndex = photos.length - 1;
    }

    final openedMessageId = photos[initialIndex].messageId;
    if (openedMessageId != null && openedMessageId.length == 36) {
      _markSingleRead(openedMessageId);
    }

    Navigator.of(context).push(PageRouteBuilder(
      opaque: false,
      barrierColor: Colors.black,
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (_, __, ___) => PhotoViewerScreen(
        photos: photos,
        initialIndex: initialIndex,
        onDelete: _deletePhotoMessage,
      ),
      transitionsBuilder: (_, animation, __, child) =>
          FadeTransition(opacity: animation, child: child),
    ));
  }

  Future<bool> _deletePhotoMessage(ChatPhotoItem photo) async {
    final id = photo.messageId;
    if (id == null) return false;

    final idx = _messages.indexWhere((m) => m['id']?.toString() == id);
    if (idx == -1) return false;

    return _quickDeleteOne(_messages[idx], photo.isMine);
  }

  Widget _buildForwardedPlate(Map<String, dynamic> msg, ThemeProvider theme) {
    final fromUser = msg['forwarded_from_username']?.toString();
    final label = (fromUser != null && fromUser.isNotEmpty)
        ? 'Переслано от @$fromUser'
        : 'Пересланное сообщение';

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.forward, size: 11, color: theme.primaryColor),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                  color: theme.primaryColor.withValues(alpha: 0.75),
                  fontSize: 10.5,
                  fontFamily: 'monospace',
                  fontStyle: FontStyle.italic),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReplyPreview(String replyId, ThemeProvider theme) {
    final parentMsg = _messages.firstWhere(
            (m) => m['id']?.toString() == replyId,
        orElse: () => <String, dynamic>{});
    final parentContent = parentMsg.isNotEmpty
        ? (parentMsg['decrypted_content'] ?? parentMsg['content'] ?? 'Сообщение')
        : '// Сообщение';

    return GestureDetector(
      onTap: () => _scrollToMessage(replyId, highlight: true),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.black26,
          borderRadius: BorderRadius.circular(6),
          border: Border(left: BorderSide(color: theme.primaryColor, width: 3)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.reply, size: 12, color: theme.primaryColor),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                parentContent,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: theme.primaryColor,
                    fontSize: 11,
                    fontStyle: FontStyle.italic),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReactionsWidget(dynamic reactionsData, ThemeProvider theme) {
    if (reactionsData == null) return const SizedBox.shrink();

    List<dynamic> reactionsList = [];
    if (reactionsData is List) {
      reactionsList = reactionsData;
    } else if (reactionsData is String) {
      try {
        final decoded = jsonDecode(reactionsData);
        if (decoded is List) reactionsList = decoded;
      } catch (_) {}
    }

    if (reactionsList.isEmpty) return const SizedBox.shrink();

    final Map<String, int> counters = {};
    final Map<String, bool> mineByEmoji = {};
    final myId = _supabase.auth.currentUser?.id;

    for (final r in reactionsList) {
      String? emoji;
      bool mine = false;
      if (r is String) {
        emoji = r;
      } else if (r is Map) {
        emoji = r['emoji']?.toString();
        mine = r['user_id'] == myId;
      }
      if (emoji == null || emoji.isEmpty) continue;
      counters[emoji] = (counters[emoji] ?? 0) + 1;
      if (mine) mineByEmoji[emoji] = true;
    }

    if (counters.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 5,
        runSpacing: 4,
        children: counters.entries.map((e) {
          final isMine = mineByEmoji[e.key] == true;
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: isMine ? theme.primaryColor.withValues(alpha: 0.22) : Colors.black45,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: isMine ? theme.primaryColor : theme.primaryColor.withValues(alpha: 0.35),
                  width: isMine ? 1.5 : 1),
              boxShadow: isMine
                  ? [BoxShadow(color: theme.primaryColor.withValues(alpha: 0.35), blurRadius: 8, spreadRadius: 1)]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(e.key, style: const TextStyle(fontSize: 13)),
                if (e.value > 1) ...[
                  const SizedBox(width: 4),
                  Text('${e.value}',
                      style: TextStyle(color: theme.primaryColor, fontSize: 11, fontWeight: FontWeight.bold)),
                ],
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildFormattedText(String content, bool isMe, ThemeProvider theme) {
    final textColor = isMe ? theme.ownTextColor : theme.peerTextColor;
    final fontSize = theme.fontSize;
    final display = theme.applyCase(content);
    final baseStyle = TextStyle(
      color: textColor,
      fontSize: fontSize,
      fontFamily: theme.fontFamily,
      fontFamilyFallback: theme.fontFamilyFallback,
    );
    final RegExp exp = RegExp(r'(\*\*[^*]+\*\*|`[^`]+`|@[a-zA-Z0-9_]{3,20}\b)');
    final matches = exp.allMatches(display);

    if (matches.isEmpty) return Text(display, style: baseStyle);

    final spans = <TextSpan>[];
    int lastIndex = 0;

    for (final match in matches) {
      if (match.start > lastIndex) {
        spans.add(TextSpan(text: display.substring(lastIndex, match.start), style: baseStyle));
      }

      final matchedText = match.group(0)!;

      if (matchedText.startsWith('**') && matchedText.endsWith('**')) {
        spans.add(TextSpan(
            text: matchedText.substring(2, matchedText.length - 2),
            style: baseStyle.copyWith(fontWeight: FontWeight.bold)));
      } else if (matchedText.startsWith('`') && matchedText.endsWith('`')) {
        spans.add(TextSpan(
            text: matchedText.substring(1, matchedText.length - 1),
            style: baseStyle.copyWith(
                fontFamily: 'monospace',
                fontFamilyFallback: null,
                backgroundColor: Colors.black45,
                color: theme.primaryColor,
                fontSize: fontSize - 1)));
      } else if (matchedText.startsWith('@')) {
        spans.add(TextSpan(
            text: matchedText,
            style: baseStyle.copyWith(
                color: theme.primaryColor,
                fontWeight: FontWeight.w700,
                backgroundColor: theme.primaryColor.withValues(alpha: 0.12))));
      }
      lastIndex = match.end;
    }

    if (lastIndex < display.length) {
      spans.add(TextSpan(text: display.substring(lastIndex), style: baseStyle));
    }

    return RichText(text: TextSpan(children: spans));
  }

  Widget _buildMessageContent(
    String content,
    bool isMe,
    ThemeProvider theme, {
    List<String>? groupUrls,
    bool autoplayVoice = false,
  }) {
    final textColor = isMe ? theme.ownTextColor : theme.peerTextColor;
    content = _normalizeMediaContent(content);

    // SYS//: видео-кружок — плеер с формой и перемоткой свайпом.
    final circleUrl = _circleUrlOf(content);
    if (circleUrl.isNotEmpty) {
      return CircleNotePlayer(
        url: circleUrl,
        shapeKey: _circleShapeKeyOf(content),
        size: 220,
        autoplay: CircleStyleStore.style.value.autoplayMedia,
      );
    }

    final stickerUrl = _stickerUrlOf(content);
    if (stickerUrl != null) {
      // StickerBubble handles assets, network images and the broken-image
      // fallback, so a 404 never leaves an empty bubble.
      return StickerBubble(url: stickerUrl, size: 140);
    }

    final photoUrl = _photoUrlOf(content);    if (photoUrl != null) {
      // SYS//: 2+ фото подряд — сетка как в Telegram.
      if (groupUrls != null && groupUrls.length > 1) {
        return PhotoGroupBubble(
          urls: groupUrls,
          accent: theme.primaryColor,
          onTap: (i) => _showImageViewer(groupUrls[i]),
        );
      }
      return GestureDetector(
        onTap: () => _showImageViewer(photoUrl),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: CachedNetworkImage(
            imageUrl: photoUrl,
            maxHeightDiskCache: 1000,
            placeholder: (context, url) => Container(
                height: 150,
                width: double.infinity,
                color: Colors.black26,
                child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: theme.primaryColor))),
            errorWidget: (context, url, error) => Container(
                padding: const EdgeInsets.all(12),
                color: Colors.black26,
                child: const Row(children: [
                  Icon(Icons.broken_image, color: Colors.white54),
                  SizedBox(width: 8),
                  Text('Ошибка загрузки фото', style: TextStyle(color: Colors.white54, fontSize: 12))
                ])),
            fit: BoxFit.cover,
          ),
        ),
      );
    } else if (content.startsWith('[Файл]: ')) {
      final url = content.replaceFirst('[Файл]: ', '').trim();
      final rawName = Uri.tryParse(url)?.pathSegments.isNotEmpty == true
          ? Uri.parse(url).pathSegments.last
          : url.split('/').last;
      final fileName = FileDownloadService.instance.sanitizeFileName(rawName);
      final progress = _downloadProgress[url];
      final isDownloading = progress != null && progress < 1.0;

      return InkWell(
        onTap: isDownloading ? null : () => _downloadAndOpenFile(url, fileName),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(8)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 30,
                    height: 30,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Icon(Icons.insert_drive_file, color: theme.primaryColor, size: 28),
                        if (isDownloading)
                          SizedBox(
                            width: 26,
                            height: 26,
                            child: CircularProgressIndicator(value: progress, strokeWidth: 2, color: theme.primaryColor),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                      child: Text(fileName,
                          style: TextStyle(color: textColor, fontSize: 13, fontWeight: FontWeight.bold),
                          overflow: TextOverflow.ellipsis)),
                  const SizedBox(width: 6),
                  Icon(isDownloading ? Icons.downloading : Icons.download, color: Colors.white54, size: 18),
                ],
              ),
              if (isDownloading) ...[
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 3,
                    backgroundColor: Colors.white12,
                    color: theme.primaryColor,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    } else if (content.startsWith('[Голосовое сообщение]: ') ||
        content.startsWith('[🎙 Голосовое сообщение')) {
      final url = content.contains(']: ') ? content.split(']: ').last.trim() : null;
      if (url == null || url.isEmpty) {
        return Text('Голосовое сообщение',
            style: TextStyle(color: textColor, fontSize: 12));
      }

      return VoiceMessageBubble(
        url: url,
        isMe: isMe,
        accent: theme.primaryColor,
        textColor: textColor,
        autoplay: autoplayVoice,
      );
    }

    return _buildFormattedText(content, isMe, theme);
  }

  Future<void> _downloadAndOpenFile(String url, String fileName) async {
    final service = FileDownloadService.instance;

    try {
      final existing = await service.findDownloaded(fileName);
      if (existing != null) {
        final result = await service.open(existing);
        if (!mounted) return;
        if (result.type != ResultType.done) {
          _snackFile('Не удалось открыть файл: ${result.message}', true);
        }
        _markFileMessageRead(url);
        return;
      }

      if (mounted) setState(() => _downloadProgress[url] = 0);

      final file = await service.downloadFile(
        url,
        fileName,
        onProgress: (value) {
          if (!mounted) return;
          setState(() => _downloadProgress[url] = value);
        },
      );

      if (!mounted) return;
      setState(() => _downloadProgress.remove(url));

      if (file == null) {
        _snackFile('Не удалось скачать файл. Проверьте соединение.', true);
        return;
      }

      _snackFile('Сохранено в ${FileDownloadService.folderLabel}', false);

      final result = await service.open(file);
      if (!mounted) return;
      if (result.type != ResultType.done) {
        _snackFile('Файл сохранён, но открыть не удалось: ${result.message}', true);
      }
      _markFileMessageRead(url);
    } catch (e) {
      if (!mounted) return;
      setState(() => _downloadProgress.remove(url));
      _snackFile('Ошибка файла: $e', true);
    }
  }

  void _markFileMessageRead(String url) {
    final msgIdx = _messages.indexWhere((m) => (m['decrypted_content'] ?? '').toString().contains(url));
    if (msgIdx == -1) return;
    final mId = _messages[msgIdx]['id']?.toString();
    if (mId != null && mId.length == 36) _markSingleRead(mId);
  }

  void _snackFile(String text, bool isError) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: isError ? AtherColors.error : null,
      ),
    );
  }

  void _showAttachMenu(ThemeProvider theme) {
    _inputFocusNode.unfocus();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => ChatAttachMenu(
        primary: theme.primaryColor,
        surface: theme.surfaceColor,
        onGallery: _pickAndSendAlbum,
        onCamera: _pickAndSendImageCamera,
        onDocument: _pickAndSendDocument,
        onLocation: () => ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Геолокация в разработке'))),
        onStickers: () => setState(() {
          _stickerAutoImport = false;
          _showStickerPanel = true;
        }),
        onImportStickers: () => setState(() {
          _stickerAutoImport = true;
          _showStickerPanel = true;
        }),
        onPoll: () => ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Опросы в разработке'))),
      ),
    );
  }

  Future<void> _showTtlMenu() async {
    _inputFocusNode.unfocus();
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;

    final ttlSeconds = _selectedTtl?.inSeconds ?? 0;

    final result = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                      color: Colors.grey.withValues(alpha: 0.3), borderRadius: BorderRadius.circular(2))),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Icon(Icons.timer, color: primary, size: 18),
                    const SizedBox(width: 8),
                    Text('// САМОУНИЧТОЖЕНИЕ',
                        style: TextStyle(
                            color: primary,
                            fontSize: 12,
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.2)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              _ttlItem(ctx, primary, 'Без TTL', 'ttl:0', ttlSeconds == 0 && _burnAfterReadSeconds == null),
              _ttlItem(ctx, primary, '1 час', 'ttl:3600', ttlSeconds == 3600),
              _ttlItem(ctx, primary, '8 часов', 'ttl:28800', ttlSeconds == 28800),
              _ttlItem(ctx, primary, '24 часа', 'ttl:86400', ttlSeconds == 86400),
              _ttlItem(ctx, primary, '7 дней', 'ttl:604800', ttlSeconds == 604800),
              const Divider(color: Colors.white12),
              _ttlItem(ctx, primary, '💀 Чёрная дыра · 10 сек',
                  'burn:10', _burnAfterReadSeconds == 10),
              _ttlItem(ctx, primary, '💀 Чёрная дыра · 30 сек',
                  'burn:30', _burnAfterReadSeconds == 30),
              _ttlItem(ctx, primary, '💀 Чёрная дыра · 1 мин',
                  'burn:60', _burnAfterReadSeconds == 60),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );

    if (!mounted || result == null) return;
    if (result.startsWith('burn:')) {
      final sec = int.tryParse(result.substring(5)) ?? 10;
      setState(() {
        _selectedTtl = null;
        _burnAfterReadSeconds = sec;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                '💀 Чёрная дыра: сообщение удалится через $sec сек после прочтения')),
      );
    } else {
      final sec = int.tryParse(result.substring(4)) ?? 0;
      setState(() {
        _burnAfterReadSeconds = null;
        _selectedTtl = sec == 0 ? null : Duration(seconds: sec);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(sec == 0
                ? 'Таймер самоуничтожения выключен'
                : 'Таймер самоуничтожения: ${_ttlLabel(Duration(seconds: sec))}')),
      );
    }
  }

  Widget _ttlItem(
      BuildContext ctx, Color primary, String label, String value, bool selected) {
    return ListTile(
      leading: Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
          color: selected ? primary : primary.withValues(alpha: 0.4)),
      title: Text(label,
          style: TextStyle(
              color: selected ? primary : Colors.white,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
      onTap: () => Navigator.pop(ctx, value),
    );
  }

  String _authorName(Map<String, dynamic> msg) {
    final senderId = msg['sender_id']?.toString();
    final myId = _supabase.auth.currentUser?.id;
    if (senderId != null && senderId == myId) return 'Вы';

    final members = _cachedMembers;
    if (members != null) {
      for (final m in members) {
        if (m['id']?.toString() != senderId) continue;
        final full = (m['full_name'] ?? '').toString().trim();
        final username = (m['username'] ?? '').toString().trim();
        if (full.isNotEmpty) return full;
        if (username.isNotEmpty) return '@$username';
      }
    }

    if (widget.chatType == 'direct') return widget.chatTitle;
    return 'Участник';
  }

  String _quotePreview(Map<String, dynamic> msg) {
    final text = (msg['decrypted_content'] ?? '').toString();
    if (_photoUrlOf(text) != null) return '📷 Фотография';
    if (text.startsWith('[Файл]: ')) return '📎 Файл';
    if (_stickerUrlOf(text) != null) return '🎨 Стикер';
    if (text.startsWith('[Голосовое сообщение]: ') || text.startsWith('[🎙 Голосовое сообщение')) {
      return '🎙 Голосовое сообщение';
    }
    return text.isEmpty ? 'Сообщение' : text;
  }

  Future<void> _showOptionsModal(Map<String, dynamic> msg, bool isMe, ThemeProvider theme) async {
    final isPinned = msg['is_pinned'] == true;
    final isText = !(msg['decrypted_content'] ?? '').toString().startsWith('[');

    final action = await showModalBottomSheet<String>(
      context: context,
      // SYS//: glassmorphism — прозрачный лист + blur фона (как в TG).
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      isScrollControlled: true,
      builder: (ctx) => ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            decoration: BoxDecoration(
              color: theme.surfaceColor.withValues(alpha: 0.82),
              border: Border(
                top: BorderSide(color: theme.primaryColor.withValues(alpha: 0.25)),
              ),
            ),
            child: SafeArea(
              child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.3), borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: _quickEmojis.map((emoji) {
                  return GestureDetector(
                    onTap: () {
                      Navigator.pop(ctx);
                      _sendReaction(msg['id'].toString(), emoji);
                    },
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                          color: theme.primaryColor.withValues(alpha: 0.1), shape: BoxShape.circle),
                      child: Text(emoji, style: const TextStyle(fontSize: 22)),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 8),
            const Divider(color: Colors.white10),
            ListTile(
                leading: Icon(Icons.reply, color: theme.primaryColor),
                title: const Text('Ответить', style: TextStyle(color: Colors.white)),
                onTap: () => Navigator.pop(ctx, 'reply')),
            ListTile(
                leading: Icon(Icons.format_quote, color: theme.primaryColor),
                title: const Text('Цитировать', style: TextStyle(color: Colors.white)),
                onTap: () => Navigator.pop(ctx, 'quote')),
            ListTile(
                leading: Icon(Icons.forward, color: theme.primaryColor),
                title: const Text('Переслать', style: TextStyle(color: Colors.white)),
                onTap: () => Navigator.pop(ctx, 'forward')),
            if (!isMe)
              ListTile(
                  leading: const Icon(Icons.flag_outlined, color: Colors.orangeAccent),
                  title: const Text('Пожаловаться', style: TextStyle(color: Colors.orangeAccent)),
                  onTap: () => Navigator.pop(ctx, 'report')),
            if (isText)
              ListTile(
                  leading: Icon(Icons.copy, color: theme.primaryColor),
                  title: const Text('Копировать', style: TextStyle(color: Colors.white)),
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: msg['decrypted_content'] ?? ''));
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Скопировано')));
                  }),
            if (isText && !_isPremiumUser)
              ListTile(
                  leading: const Icon(Icons.lock_outline, color: Color(0xFFFFC560)),
                  title: const Text('Перевод · Premium', style: TextStyle(color: Color(0xFFFFC560))),
                  subtitle: const Text('Доступно в Ather Premium', style: TextStyle(color: Colors.grey, fontSize: 10)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _requirePremium('Переводчик');
                  }),
            if (_isAdminOrOwner || widget.chatType == 'direct' || isMe)
              ListTile(
                  leading: Icon(Icons.push_pin, color: theme.primaryColor),
                  title: Text(isPinned ? 'Открепить' : 'Закрепить', style: const TextStyle(color: Colors.white)),
                  onTap: () => Navigator.pop(ctx, 'pin')),
            if (isMe)
              ListTile(
                  leading: const Icon(Icons.edit, color: Colors.blueAccent),
                  title: const Text('Редактировать', style: TextStyle(color: Colors.white)),
                  onTap: () => Navigator.pop(ctx, 'edit')),
            if (isMe || _isAdminOrOwner)
              ListTile(
                  leading: const Icon(Icons.delete_outline, color: Color(0xFFFF6B7A)),
                  title: const Text('Удалить', style: TextStyle(color: Color(0xFFFF6B7A))),
                  onTap: () => Navigator.pop(ctx, 'delete')),
            const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (action == null) return;

    switch (action) {
      case 'reply':
      case 'quote':
        setState(() => _replyingToMessage = msg);
        _inputFocusNode.requestFocus();
        break;
      case 'forward':
        _forwardOne(msg);
        break;
      case 'pin':
        _togglePinMessage(msg);
        break;
      case 'edit':
        setState(() {
          _editingMessage = msg;
          _messageController.text = msg['decrypted_content'] ?? '';
        });
        _inputFocusNode.requestFocus();
        break;
      case 'delete':
        _quickDeleteOne(msg, isMe);
        break;
      case 'report':
        _reportMessage(msg);
        break;
    }
  }

  Future<void> _reportMessage(Map<String, dynamic> msg) async {
    final messageId = msg['id']?.toString();
    if (messageId == null || messageId.isEmpty) return;

    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;
    final commentCtrl = TextEditingController();
    var selectedReason = ReportService.reasons.first;

    final submitted = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: primary.withValues(alpha: 0.35)),
          ),
          title: Row(
            children: [
              const Icon(Icons.flag_outlined, color: Colors.orangeAccent, size: 20),
              const SizedBox(width: 8),
              Text(
                'ПОЖАЛОВАТЬСЯ',
                style: TextStyle(
                  color: primary,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  letterSpacing: 0.8,
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Причина',
                  style: TextStyle(
                    color: primary.withValues(alpha: 0.7),
                    fontSize: 10,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: ReportService.reasons.map((reason) {
                    final selected = selectedReason == reason;
                    return ChoiceChip(
                      label: Text(
                        reason,
                        style: TextStyle(
                          color: selected ? Colors.black : Colors.white70,
                          fontSize: 11,
                        ),
                      ),
                      selected: selected,
                      selectedColor: primary,
                      backgroundColor: Colors.black.withValues(alpha: 0.2),
                      side: BorderSide(
                        color: primary.withValues(alpha: selected ? 0.8 : 0.25),
                      ),
                      onSelected: (_) => setLocal(() => selectedReason = reason),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: commentCtrl,
                  maxLines: 2,
                  maxLength: 300,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Комментарий (необязательно)',
                    hintStyle: const TextStyle(color: Colors.grey, fontSize: 12),
                    counterStyle: const TextStyle(color: Colors.grey, fontSize: 9),
                    filled: true,
                    fillColor: Colors.black.withValues(alpha: 0.2),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('ОТМЕНА', style: TextStyle(color: Colors.grey)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orangeAccent,
                foregroundColor: Colors.black,
              ),
              child: const Text(
                'ОТПРАВИТЬ',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
              ),
            ),
          ],
        ),
      ),
    );

    if (submitted != true) return;

    final error = await ReportService.submitMessageReport(
      messageId: messageId,
      reason: selectedReason,
      comment: commentCtrl.text,
    );
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            error ?? 'Жалоба отправлена. Спасибо!',
            style: const TextStyle(fontSize: 12),
          ),
          backgroundColor: error == null ? const Color(0xFF3EE68A) : Colors.redAccent,
        ),
      );
  }

  Future<bool> _quickDeleteOne(Map<String, dynamic> msg, bool isMe) async {
    final canDeleteForAll = isMe || _isAdminOrOwner;
    final scope = await _showDeleteDialog(count: 1, canDeleteForAll: canDeleteForAll);
    if (scope == null) return false;

    final forAll = scope == 'all';
    final id = msg['id'].toString();
    final uid = _supabase.auth.currentUser?.id;

    setState(() {
      _messages.removeWhere((m) => m['id'] == msg['id']);
      _deletedForMeIds.add(id);
    });

    try {
      await _supabase.rpc('delete_message', params: {
        'p_message_id': id,
        'p_for_all': forAll
      }).timeout(const Duration(seconds: 5));
      if (uid != null) await DBService().deleteMessage(id, userId: uid);
    } catch (e) {
      debugPrint('SYS//: delete_message error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка удаления: $e')));
      }
    }

    return true;
  }

  Future<void> _adminMuteAuthor(String targetId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Provider.of<ThemeProvider>(context, listen: false).surfaceColor,
        title: const Text('Заглушить на 24 часа?', style: TextStyle(fontFamily: 'monospace')),
        content: const Text('Пользователь не сможет писать в этот чат.', style: TextStyle(fontSize: 13)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Заглушить', style: TextStyle(color: Color(0xFFFFBB44)))),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      final until = DateTime.now().add(const Duration(hours: 24)).toUtc().toIso8601String();
      await _supabase.rpc('mute_member', params: {
        'p_chat_id': widget.chatId,
        'p_user_id': targetId,
        'p_until': until,
        'p_reason': null
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Пользователь заглушен')));
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка: $e')));
    }
  }

  Future<void> _adminKickAuthor(String targetId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Provider.of<ThemeProvider>(context, listen: false).surfaceColor,
        title: const Text('Исключить навсегда?',
            style: TextStyle(fontFamily: 'monospace', color: Color(0xFFFF6B7A))),
        content: const Text('Пользователь будет удалён из чата.', style: TextStyle(fontSize: 13)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Исключить', style: TextStyle(color: Color(0xFFFF6B7A)))),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await _supabase.rpc('kick_user_from_chat', params: {
        'p_chat_id': widget.chatId,
        'p_user_id': targetId,
        'p_duration_sec': null,
        'p_reason': 'Исключён админом'
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Пользователь исключён')));
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка: $e')));
    }
  }

  Future<void> _showChatMenu(ThemeProvider theme) async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: theme.surfaceColor,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.3), borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 12),
            if (_isMutedNotifications)
              ListTile(
                  leading: Icon(Icons.notifications_active, color: theme.primaryColor),
                  title: const Text('Включить уведомления', style: TextStyle(color: Colors.white)),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await _setNotificationMute(null);
                  })
            else ...[
              ListTile(
                  leading: Icon(Icons.notifications_off, color: theme.primaryColor),
                  title: const Text('Мут на 1 час', style: TextStyle(color: Colors.white)),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await _setNotificationMute(const Duration(hours: 1));
                  }),
              ListTile(
                  leading: Icon(Icons.notifications_off, color: theme.primaryColor),
                  title: const Text('Мут на 8 часов', style: TextStyle(color: Colors.white)),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await _setNotificationMute(const Duration(hours: 8));
                  }),
              ListTile(
                  leading: Icon(Icons.notifications_off, color: theme.primaryColor),
                  title: const Text('Мут на 24 часа', style: TextStyle(color: Colors.white)),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await _setNotificationMute(const Duration(hours: 24));
                  }),
              ListTile(
                  leading: Icon(Icons.notifications_off, color: theme.primaryColor),
                  title: const Text('Мут на 7 дней', style: TextStyle(color: Colors.white)),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await _setNotificationMute(const Duration(days: 7));
                  }),
              ListTile(
                  leading: const Icon(Icons.notifications_off, color: Color(0xFFFF6B7A)),
                  title: const Text('Мут навсегда', style: TextStyle(color: Color(0xFFFF6B7A))),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await _setNotificationMute(Duration.zero);
                  }),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _setNotificationMute(Duration? d) async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return;

    try {
      if (d == null) {
        await _supabase
            .from('chat_participants')
            .update({'is_muted': false, 'mute_until': null})
            .eq('chat_id', widget.chatId)
            .eq('user_id', uid);
        if (mounted) setState(() => _isMutedNotifications = false);
      } else if (d == Duration.zero) {
        await _supabase
            .from('chat_participants')
            .update({'is_muted': true, 'mute_until': null})
            .eq('chat_id', widget.chatId)
            .eq('user_id', uid);
        if (mounted) setState(() => _isMutedNotifications = true);
      } else {
        final until = DateTime.now().add(d).toUtc();
        await _supabase
            .from('chat_participants')
            .update({'is_muted': true, 'mute_until': until.toIso8601String()})
            .eq('chat_id', widget.chatId)
            .eq('user_id', uid);
        if (mounted) setState(() => _isMutedNotifications = true);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(d == null
                ? 'Уведомления включены'
                : (d == Duration.zero ? 'Мут навсегда' : 'Чат замьючен'))));
      }
    } catch (e) {
      debugPrint('SYS//: mute err: $e');
    }
  }

  PreferredSizeWidget _buildAppBar(ThemeProvider theme) {
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;

    if (_isSelectionMode) {
      final count = _selectedMessageIds.length;
      return AppBar(
        backgroundColor: surface,
        elevation: 1,
        leading: IconButton(icon: Icon(Icons.close, color: primary), onPressed: _exitSelectionMode),
        title: Text('Выбрано: $count',
            style: TextStyle(
                color: primary,
                fontFamily: 'monospace',
                fontSize: 14,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5)),
        actions: [
          IconButton(
              tooltip: 'Выбрать все',
              icon: Icon(Icons.select_all, color: primary),
              onPressed: _selectAllVisible),
          if (count == 1)
            IconButton(
              tooltip: 'Ещё',
              icon: Icon(Icons.more_vert, color: primary),
              onPressed: () {
                final id = _selectedMessageIds.first;
                final idx = _messages.indexWhere((m) => m['id'].toString() == id);
                if (idx == -1) return;
                final msg = _messages[idx];
                final isMe = msg['sender_id'] == _supabase.auth.currentUser?.id;
                _showOptionsModal(msg, isMe, theme);
              },
            ),
          if (_isForwarding)
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Center(
                    child: SizedBox(
                        width: 18, height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: primary))))
          else ...[
            IconButton(
                tooltip: 'Переслать',
                icon: Icon(Icons.forward, color: primary),
                onPressed: count == 0 ? null : _forwardSelectedMessages),
            IconButton(
                tooltip: 'Удалить',
                icon: const Icon(Icons.delete_outline, color: Color(0xFFFF6B7A)),
                onPressed: count == 0 ? null : _deleteSelectedMessages),
          ],
        ],
        iconTheme: IconThemeData(color: primary),
      );
    }

    return AppBar(
      backgroundColor: surface,
      elevation: 1,
      title: _isSearching
          ? TextField(
        controller: _searchController,
        autofocus: true,
        style: TextStyle(color: primary),
        decoration: const InputDecoration(
            hintText: 'Поиск по сообщениям...',
            hintStyle: TextStyle(color: Colors.white38),
            border: InputBorder.none),
        onChanged: (val) => setState(() => _searchQuery = val),
      )
          : GestureDetector(
        onTap: () {
          if (widget.chatType == 'direct') {
            Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => UserProfileScreen(
                        chatId: widget.chatId,
                        recipientId: widget.recipientId,
                        chatTitle: widget.chatTitle,
                        avatarUrl: widget.chatAvatarUrl)));
          } else {
            Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => CommunityInfoScreen(chatId: widget.chatId)));
          }
        },
        child: Row(
          children: [
            // SYS//: «Избранное» — закладка вместо аватара.
            if (widget.chatId == _supabase.auth.currentUser?.id)
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: primary.withValues(alpha: 0.15),
                  border: Border.all(color: primary.withValues(alpha: 0.4)),
                ),
                child: Icon(Icons.bookmark, color: primary, size: 17),
              )
            else
              UserAvatarWithStatus(
                userId: widget.chatType == 'direct' ? (widget.recipientId ?? '') : '',
                avatarUrl: widget.chatAvatarUrl,
                radius: 16,
                backgroundColor: surface,
                child: Text(
                    widget.chatTitle.isNotEmpty ? widget.chatTitle[0].toUpperCase() : '?',
                    style: TextStyle(color: primary, fontSize: 13, fontWeight: FontWeight.bold)),
              ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.chatTitle,
                      style: TextStyle(color: primary, fontWeight: FontWeight.bold, fontSize: 15),
                      overflow: TextOverflow.ellipsis),
                  if (widget.chatId == _supabase.auth.currentUser?.id)
                    Text(
                      '// ЛИЧНЫЕ ЗАМЕТКИ',
                      style: TextStyle(
                        color: primary.withValues(alpha: 0.55),
                        fontSize: 9.5,
                        fontFamily: 'monospace',
                        letterSpacing: 1.1,
                      ),
                    ),
                  if (widget.chatType == 'direct' && widget.recipientId != null)
                    ValueListenableBuilder<Set<String>>(
                      valueListenable: PresenceService().onlineUsers,
                      builder: (context, onlineIds, _) {
                        final isOnline = onlineIds.contains(widget.recipientId);
                        String statusText = 'нажмите для профиля';
                        Color statusColor = AtherColors.textSecondary;

                        if (_isOtherUserTyping) {
                          statusText = 'печатает...';
                          statusColor = primary;
                        } else if (isOnline) {
                          statusText = 'в сети';
                          statusColor = primary;
                        } else if (_otherUserLastSeen != null) {
                          statusText = 'был(а) ${TimeFormatter.format(_otherUserLastSeen!.toUtc().toIso8601String())}';
                        }

                        return Text(statusText,
                            style: TextStyle(
                                color: statusColor,
                                fontSize: 10,
                                fontFamily: 'monospace',
                                fontWeight: (isOnline || _isOtherUserTyping) ? FontWeight.bold : FontWeight.normal));
                      },
                    )
                  else
                    _TypingGlitchText(
                        isTyping: _isOtherUserTyping,
                        isMuted: _isMutedNotifications,
                        primary: primary,
                        idleText: 'нажмите для инфо'),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        if (_isMutedNotifications)
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Icon(Icons.notifications_off, color: primary.withValues(alpha: 0.7), size: 18)),
        IconButton(
          icon: Icon(_isSearching ? Icons.close : Icons.search, color: primary),
          onPressed: () {
            setState(() {
              _isSearching = !_isSearching;
              _searchQuery = '';
              _searchController.clear();
            });
          },
        ),
        IconButton(
            icon: Icon(Icons.more_vert, color: primary),
            onPressed: () => _showChatMenu(theme)),
      ],
      iconTheme: IconThemeData(color: primary),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;
    final bg = theme.backgroundColor;
    final currentUserId = _supabase.auth.currentUser?.id;
    final animationStyle = theme.messageAnimationStyle;
    final animationSpeed = theme.animationSpeed;
    final animationsEnabled = theme.messageAnimationsEnabled;

    final filteredMessages = _searchQuery.isEmpty
        ? _messages
        : _messages.where((m) {
      final content = (m['decrypted_content'] ?? m['content'] ?? '').toString();
      return content.toLowerCase().contains(_searchQuery.toLowerCase());
    }).toList();

    return PopScope(
      canPop: !_isSelectionMode,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _isSelectionMode) _exitSelectionMode();
      },
      child: Scaffold(
        backgroundColor: bg,
        appBar: _buildAppBar(theme),
        body: Stack(
          children: [
            const WallpaperRenderer(),
            Column(
              children: [
                if (_pinnedMessage != null && !_isSelectionMode)
                  GestureDetector(
                    onTap: () => _scrollToMessage(_pinnedMessage!['id'].toString(), highlight: true),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      color: Colors.black45,
                      child: Row(
                        children: [
                          Icon(Icons.push_pin, color: primary, size: 16),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Закрепленное сообщение',
                                    style: TextStyle(color: primary, fontSize: 10, fontWeight: FontWeight.bold)),
                                Text(
                                    _pinnedMessage!['decrypted_content'] ?? _pinnedMessage!['content'] ?? '',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.white70, fontSize: 12)),
                              ],
                            ),
                          ),
                          IconButton(
                              icon: const Icon(Icons.close, color: Colors.white38, size: 16),
                              onPressed: () => _togglePinMessage(_pinnedMessage!)),
                        ],
                      ),
                    ),
                  ),
                if (_isUploading)
                  LinearProgressIndicator(color: primary, backgroundColor: surface),
                Expanded(
                  child: _isLoading
                      ? Center(child: CircularProgressIndicator(color: primary))
                      : filteredMessages.isEmpty
                      ? const EmptyState(
                          icon: Icons.forum_outlined,
                          title: '// ИСТОРИЯ ПУСТА',
                          subtitle: 'Напишите первым — сообщение появится здесь.',
                        )
                      : ListView.builder(
                    reverse: true,
                    controller: _scrollController,
                    // SYS//: держим в памяти ~полтора экрана — скролл без подгрузок.
                    cacheExtent: 600,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
                    itemCount: filteredMessages.length,
                    itemBuilder: (context, index) {
                      final msg = filteredMessages[index];
                      final isMe = msg['sender_id'] == currentUserId;
                      final content = msg['decrypted_content'] ?? msg['content'] ?? '';
                      final isEdited = msg['is_edited'] == true;
                      final editedAtRaw = msg['edited_at'];
                      final isPending = msg['isPending'] == true;
                      final isError = msg['isError'] == true;
                      final isForwarded = msg['is_forwarded'] == true;
                      final replyId = msg['reply_to']?.toString();
                      final reactionsData = msg['reactions'];
                      final expiresAtRaw = msg['expires_at'];
                      final msgId = msg['id'].toString();

                      // SYS//: 2+ фото подряд → один бабл-сетка.
                      if (_isPhotoContinuation(filteredMessages, index)) {
                        return const SizedBox.shrink();
                      }

                      final isSelected = _selectedMessageIds.contains(msgId);
                      final isHighlighted = _highlightedMessageId == msgId;
                      final shouldAnimate = animationsEnabled &&
                          !_animatedMessageIds.contains(msgId) &&
                          !_isSelectionMode;
                      final showHeart = _showHeartMap[msgId] == true;

                      final timeStr = TimeFormatter.format(msg['created_at']?.toString());
                      final editedStr = TimeFormatter.format(editedAtRaw?.toString());

                      bool hasTtl = false;
                      if (expiresAtRaw != null) {
                        final dt = DateTime.tryParse(expiresAtRaw.toString());
                        if (dt != null && dt.isAfter(DateTime.now())) hasTtl = true;
                      }

                      final isReadBySomeone = _readMessageIds.contains(msgId);
                      final views = _viewsCounts[msgId] ?? 0;
                      final isChannel = widget.chatType == 'channel';

                      // SYS//: кружки и ГС — без пузыря и рамки, чтобы видео
                      // и форма смотрелись органично (как в Telegram).
                      final isMediaOnly = _stickerUrlOf(content) != null ||
                          _afterTag(content, '[Кружок]') != null ||
                          content.startsWith('[Голосовое сообщение]') ||
                          content.startsWith('[🎙 Голосовое сообщение');

                      final bubbleShape = isMediaOnly
                          ? const BoxDecoration()
                          : BoxDecoration(
                              color: isMe
                                  ? theme.ownBubbleColor.withValues(alpha: theme.bubbleOpacity)
                                  : theme.peerBubbleColor,
                              border: Border.all(
                                color: isHighlighted
                                    ? primary
                                    : (isSelected
                                    ? primary
                                    : (isMe
                                    ? theme.ownBubbleColor
                                    : theme.peerBubbleColor.withValues(alpha: 0.6))),
                                width: isHighlighted || isSelected ? 2 : 1,
                              ),
                              borderRadius: BorderRadius.circular(theme.bubbleRadius),
                              boxShadow: isHighlighted
                                  ? [BoxShadow(color: primary.withValues(alpha: 0.7), blurRadius: 20, spreadRadius: 3)]
                                  : (isSelected
                                  ? [BoxShadow(color: primary.withValues(alpha: 0.4), blurRadius: 14, spreadRadius: 1)]
                                  : null),
                            );

                      final bubble = RepaintBoundary(
                        // SYS//: изолируем бабл от перерисовки списка (60 FPS).
                        child: GestureDetector(
                        onTap: () {
                          if (_isSelectionMode) {
                            _toggleSelection(msgId);
                          } else {
                            _showOptionsModal(msg, isMe, theme);
                          }
                        },
                        onDoubleTap: () {
                          final quickEmoji = Provider.of<ThemeProvider>(context, listen: false).quickReaction;
                          _sendReaction(msgId, quickEmoji);
                          setState(() => _showHeartMap[msgId] = true);
                          Future.delayed(const Duration(milliseconds: 1000), () {
                            if (mounted) setState(() => _showHeartMap[msgId] = false);
                          });
                        },
                        onLongPress: () {
                          HapticFeedback.mediumImpact();
                          if (_isSelectionMode) {
                            _toggleSelection(msgId);
                          } else {
                            _showOptionsModal(msg, isMe, theme);
                          }
                        },
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Align(
                              alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 250),
                                margin: const EdgeInsets.symmetric(vertical: 4),
                                padding: isMediaOnly
                                    ? EdgeInsets.zero
                                    : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                constraints: BoxConstraints(
                                    maxWidth: MediaQuery.of(context).size.width * 0.75),
                                decoration: bubbleShape,
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_isSelectionMode)
                                      Padding(
                                          padding: const EdgeInsets.only(right: 8, top: 2),
                                          child: Icon(
                                              isSelected
                                                  ? Icons.check_circle_outline
                                                  : Icons.radio_button_unchecked,
                                              color: isSelected ? primary : Colors.white38,
                                              size: 20)),
                                    Flexible(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          if (isForwarded) _buildForwardedPlate(msg, theme),
                                          if (replyId != null && replyId.isNotEmpty)
                                            _buildReplyPreview(replyId, theme),
                                          Stack(
                                            children: [
                                              _buildMessageContent(
                                                content,
                                                isMe,
                                                theme,
                                                groupUrls: _photoGroupUrls(
                                                  filteredMessages,
                                                  index,
                                                ),
                                                // SYS//: авто-ГС — только для
                                                // последнего голосового.
                                                autoplayVoice:
                                                    CircleStyleStore
                                                            .style.value.autoplayMedia &&
                                                        index == 0,
                                              ),
                                              if (_uploadProgress.containsKey(msgId) &&
                                                  (_uploadProgress[msgId] ?? 0) < 100)
                                                Positioned.fill(
                                                    child: Container(
                                                        decoration: BoxDecoration(
                                                            color: Colors.black.withValues(alpha: 0.4),
                                                            borderRadius:
                                                            BorderRadius.circular(theme.bubbleRadius)),
                                                        child: Center(
                                                            child: MediaUploadProgress(
                                                                progress: _uploadProgress[msgId] ?? 0,
                                                                primary: theme.primaryColor)))),
                                            ],
                                          ),
                                          _buildReactionsWidget(reactionsData, theme),
                                          const SizedBox(height: 4),
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            mainAxisAlignment:
                                            isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
                                            children: [
                                              if (hasTtl) ...[
                                                Icon(Icons.timer,
                                                    size: 10, color: primary.withValues(alpha: 0.7)),
                                                const SizedBox(width: 3)
                                              ],
                                              if (msg['burn_after_read_seconds'] != null) ...[
                                                const Icon(Icons.local_fire_department,
                                                    size: 10, color: Color(0xFFFF6B7A)),
                                                const SizedBox(width: 3)
                                              ],
                                              if (isEdited)
                                                GestureDetector(
                                                  onTap: () => ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                                      content: Text('Изменено в $editedStr',
                                                          style: const TextStyle(fontFamily: 'monospace')),
                                                      duration: const Duration(seconds: 2))),
                                                  child: Text(
                                                      editedStr.isNotEmpty ? 'изм. $editedStr ' : 'изменено ',
                                                      style: TextStyle(
                                                          color: primary.withValues(alpha: 0.55),
                                                          fontSize: 10)),
                                                ),
                                              Text(timeStr,
                                                  style: const TextStyle(color: Colors.white38, fontSize: 10)),
                                              if (isMe) ...[
                                                const SizedBox(width: 4),
                                                if (isChannel)
                                                  Row(children: [
                                                    const Icon(Icons.visibility,
                                                        size: 12, color: Colors.white38),
                                                    const SizedBox(width: 2),
                                                    Text('$views',
                                                        style: const TextStyle(
                                                            color: Colors.white38, fontSize: 10))
                                                  ])
                                                else if (isError)
                                                  GestureDetector(
                                                    onTap: () => _retryMessage(msgId),
                                                    child: const Row(
                                                      mainAxisSize: MainAxisSize.min,
                                                      children: [
                                                        Icon(Icons.error_outline,
                                                            size: 12, color: Colors.redAccent),
                                                        SizedBox(width: 3),
                                                        Text(
                                                          'Повторить',
                                                          style: TextStyle(
                                                            color: Colors.redAccent,
                                                            fontSize: 10,
                                                            decoration: TextDecoration.underline,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  )
                                                else if (isPending)
                                                    Row(
                                                      mainAxisSize: MainAxisSize.min,
                                                      children: [
                                                        const Icon(Icons.access_time,
                                                            size: 12, color: Colors.amber),
                                                        if (!BackendHealth
                                                            .instance
                                                            .isPrimaryAvailable) ...[
                                                          const SizedBox(width: 3),
                                                          Text(
                                                            'LOCAL',
                                                            style: TextStyle(
                                                              color: Colors.amber.withValues(alpha: 0.9),
                                                              fontSize: 8,
                                                              fontFamily: 'monospace',
                                                              fontWeight: FontWeight.w700,
                                                              letterSpacing: 0.5,
                                                            ),
                                                          ),
                                                        ],
                                                      ],
                                                    )
                                                  else if (theme.hideReadStatus)
                                                      const SizedBox.shrink()
                                                  else if (isReadBySomeone)
                                                      const Icon(Icons.done_all,
                                                          size: 12, color: Color(0xFF3EE68A))
                                                    else
                                                      const Icon(Icons.done_all,
                                                          size: 12, color: Colors.white38),
                                              ],
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (showHeart)
                              Positioned(
                                right: isMe ? 20 : null,
                                left: isMe ? null : 20,
                                top: -10,
                                child: TweenAnimationBuilder<double>(
                                  tween: Tween(begin: 0.0, end: 1.0),
                                  duration: const Duration(milliseconds: 800),
                                  curve: Curves.easeOutCubic,
                                  builder: (context, value, child) {
                                    return Transform.translate(
                                      offset: Offset(0, -50 * value),
                                      child: Opacity(
                                        opacity: 1.0 - value,
                                        child: Transform.scale(
                                          scale: 1.0 + (value * 0.5),
                                          child: child,
                                        ),
                                      ),
                                    );
                                  },
                                  child: const Text('❤️', style: TextStyle(fontSize: 32)),
                                ),
                              ),
                          ],
                        ),
                      ));

                      if (_isSelectionMode) {
                        return _AnimatedMessageBubble(
                          key: ValueKey('anim_$msgId'),
                          shouldAnimate: false,
                          style: animationStyle,
                          speed: animationSpeed,
                          glowColor: isMe ? theme.ownBubbleColor : theme.primaryColor,
                          onAnimationComplete: () {},
                          child: bubble,
                        );
                      }

                      // SYS//: свайп вправо по сообщению = ответ (как в TG).
                      return SwipeToReply(
                        key: ValueKey('swipe_$msgId'),
                        accent: theme.primaryColor,
                        onReply: () {
                          setState(() => _replyingToMessage = msg);
                          _inputFocusNode.requestFocus();
                        },
                        child: _AnimatedMessageBubble(
                          key: ValueKey('anim_$msgId'),
                          shouldAnimate: shouldAnimate,
                          style: animationStyle,
                          speed: animationSpeed,
                          glowColor: isMe ? theme.ownBubbleColor : theme.primaryColor,
                          onAnimationComplete: () {
                            if (mounted) _animatedMessageIds.add(msgId);
                          },
                          child: bubble,
                        ),
                      );
                    },
                  ),
                ),
                if (_isSelectionMode)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    color: surface,
                    child: Row(
                      children: [
                        Icon(Icons.info_outline, color: primary.withValues(alpha: 0.6), size: 16),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Text('Режим выбора — тапните сообщения, чтобы отметить',
                                style: TextStyle(
                                    color: primary.withValues(alpha: 0.6),
                                    fontSize: 11,
                                    fontFamily: 'monospace'))),
                      ],
                    ),
                  )
                else ...[
                  if (_replyingToMessage != null || _editingMessage != null)
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                      color: surface,
                      child: Row(
                        children: [
                          Container(
                            width: 3,
                            height: 34,
                            decoration: BoxDecoration(
                              color: primary,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(_editingMessage != null ? Icons.edit : Icons.format_quote,
                              color: primary, size: 16),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _editingMessage != null ? 'Редактирование' : _authorName(_replyingToMessage!),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: primary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _editingMessage != null
                                      ? (_editingMessage!['decrypted_content'] ?? '').toString()
                                      : _quotePreview(_replyingToMessage!),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Отменить',
                            icon: const Icon(Icons.close, color: Colors.white54, size: 18),
                            onPressed: () {
                              setState(() {
                                _replyingToMessage = null;
                                _editingMessage = null;
                                _messageController.clear();
                                _mentionQuery = null;
                              });
                            },
                          ),
                        ],
                      ),
                    ),
                  if (_mentionQuery != null)
                    _MentionsSuggestionBar(
                        query: _mentionQuery!,
                        members: _cachedMembers ?? const [],
                        primary: primary,
                        surface: surface,
                        onPick: _insertMention),
                  if (_showStickerPanel)
                    StickerPicker(
                        service: _stickerService,
                        openImportOnStart: _stickerAutoImport,
                        onStickerSelected: (url) {
                          setState(() {
                            _showStickerPanel = false;
                            _stickerAutoImport = false;
                          });
                          _sendSticker(url);
                        },
                        onClose: () => setState(() {
                          _showStickerPanel = false;
                          _stickerAutoImport = false;
                        })),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    color: surface,
                    child: _buildInputArea(theme, primary),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInputArea(ThemeProvider theme, Color primary) {
    if (_isAdminMuted) {
      final untilStr = _adminMuteUntil != null
          ? 'до ${_adminMuteUntil!.day.toString().padLeft(2, '0')}.${_adminMuteUntil!.month.toString().padLeft(2, '0')} ${_adminMuteUntil!.hour.toString().padLeft(2, '0')}:${_adminMuteUntil!.minute.toString().padLeft(2, '0')}'
          : 'навсегда';
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: const Color(0xFFFF6B7A).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFFF6B7A).withValues(alpha: 0.5))),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.volume_off, color: Color(0xFFFF6B7A), size: 18),
            const SizedBox(width: 8),
            Text('🔇 Вы заглушены $untilStr',
                style: const TextStyle(color: Color(0xFFFF6B7A), fontWeight: FontWeight.bold, fontSize: 12)),
          ],
        ),
      );
    }

    if (_isReadOnly) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white24)),
        child: TextButton.icon(
          onPressed: () {
            ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Комментарии откроются в привязанной группе')));
          },
          icon: const Icon(Icons.comment, color: Colors.white54, size: 18),
          label: const Text('Оставить комментарий',
              style: TextStyle(color: Colors.white54, fontWeight: FontWeight.bold, fontSize: 12)),
        ),
      );
    }

    // SYS//: запись не подменяет поле ввода — над ним появляется статус-бар,
    // поэтому удержание/отпускание кнопки записи работает без сбоев жеста.
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_isRecordingVoice) _recordingBar(primary),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            GestureDetector(
              onLongPress: _showTtlMenu,
              child: IconButton(
                icon: Icon(Icons.add, color: primary),
                tooltip: 'Прикрепить (долгое нажатие — TTL)',
                onPressed: () => _showAttachMenu(theme),
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  TextField(
                    controller: _messageController,
                    focusNode: _inputFocusNode,
                    style: TextStyle(color: primary),
                    minLines: 1,
                    maxLines: 6,
                    keyboardType: TextInputType.multiline,
                    decoration: InputDecoration(
                      hintText: _editingMessage != null
                          ? 'Измените сообщение...'
                          : 'Введите сообщение...',
                      hintStyle: TextStyle(
                        color: AtherColors.textSecondary.withValues(alpha: 0.5),
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(
                          color: primary.withValues(alpha: 0.3),
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(
                          color: primary.withValues(alpha: 0.3),
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: primary),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                    ),
                    onChanged: _onTextChanged,
                    onSubmitted: (val) => _sendMessage(text: val),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (_isReadOnly || _isAdminMuted)
              const SizedBox(width: 48)
            else
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                transitionBuilder: (Widget child, Animation<double> animation) {
                  return ScaleTransition(scale: animation, child: child);
                },
                child: _editingMessage != null
                    ? IconButton(
                        key: const ValueKey('check'),
                        icon: Icon(Icons.check, color: primary),
                        onPressed: () =>
                            _sendMessage(text: _messageController.text),
                      )
                    : _messageController.text.trim().isEmpty
                        ? RecordButton(
                            key: const ValueKey('record'),
                            primary: primary,
                            mode: _recordMode,
                            recording: _isRecordingVoice,
                            onToggle: () => setState(() {
                              _recordMode = _recordMode == RecordMode.voice
                                  ? RecordMode.circle
                                  : RecordMode.voice;
                            }),
                            onHoldStart: _onHoldRecordStart,
                            onHoldEnd: _onHoldRecordEnd,
                            onCancelRecording: _cancelVoiceRecording,
                          )
                        : IconButton(
                            key: const ValueKey('send'),
                            icon: Icon(Icons.send, color: primary),
                            onPressed: () =>
                                _sendMessage(text: _messageController.text),
                          ),
              ),
          ],
        ),
      ],
    );
  }

  /// SYS//: старт записи по удержанию кнопки.
  void _onHoldRecordStart() {
    if (_recordMode == RecordMode.voice) {
      _startVoiceRecording();
    } else {
      _recordCircleNote();
    }
  }

  /// SYS//: отпускание кнопки — отправляем ГС. Кружок отправляется
  /// на своём экране, поэтому здесь ничего не делаем.
  void _onHoldRecordEnd() {
    if (_recordMode == RecordMode.voice && _isRecordingVoice) {
      _stopAndSendVoiceRecording();
    }
  }

  /// SYS//: статус-бар записи над полем ввода.
  Widget _recordingBar(Color primary) {
    final mm = _voiceRecordSeconds ~/ 60;
    final ss = (_voiceRecordSeconds % 60).toString().padLeft(2, '0');

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.redAccent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.redAccent.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const _BlinkingRecordDot(),
          const SizedBox(width: 8),
          Text(
            'ЗАПИСЬ ГС  $mm:$ss',
            style: TextStyle(
              color: primary,
              fontFamily: 'monospace',
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
          const Spacer(),
          GestureDetector(
            onTap: _cancelVoiceRecording,
            child: const Icon(Icons.close, color: Colors.white54, size: 16),
          ),
          const SizedBox(width: 14),
          Text(
            'отпустите — отправить',
            style: TextStyle(
              color: primary.withValues(alpha: 0.5),
              fontFamily: 'monospace',
              fontSize: 9.5,
            ),
          ),
        ],
      ),
    );
  }

  /// SYS//: доступно ли голосовое без Premium (флаг + лимит).
  bool get _voiceIsPremium {
    if (!FeatureFlagsService.isEnabled('voice_messages')) return false;
    final limits = _premiumLimits;
    return limits['can_voice_input'] == false && !_isPremiumUser;
  }

  /// SYS//: запись и отправка видео-кружка.
  Future<void> _recordCircleNote() async {
    if (_voiceIsPremium) {
      final go = await _requirePremium('Кружки');
      if (!go) return;
    }

    final file = await Navigator.push<File>(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const CircleNoteRecorder(),
      ),
    );
    if (file == null || !mounted) return;

    await _uploadAndSendFile(file, 'video_note');
  }

  String _ttlLabel(Duration d) {
    if (d.inDays >= 1) return '${d.inDays}д';
    if (d.inHours >= 1) return '${d.inHours}ч';
    return '${d.inMinutes}м';
  }
}

// ═══════════════════════════════════════════════════════════════════════
// Вспомогательные виджеты
// ═══════════════════════════════════════════════════════════════════════

/// SYS//: мигающая красная точка «идёт запись».
class _BlinkingRecordDot extends StatefulWidget {
  const _BlinkingRecordDot();

  @override
  State<_BlinkingRecordDot> createState() => _BlinkingRecordDotState();
}

class _BlinkingRecordDotState extends State<_BlinkingRecordDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.3, end: 1).animate(_c),
      child: Container(
        width: 8,
        height: 8,
        decoration: const BoxDecoration(
          color: Colors.redAccent,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

class _MentionsSuggestionBar extends StatelessWidget {
  final String query;
  final List<Map<String, dynamic>> members;
  final Color primary;
  final Color surface;
  final void Function(String username) onPick;

  const _MentionsSuggestionBar({
    required this.query,
    required this.members,
    required this.primary,
    required this.surface,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final q = query.toLowerCase();

    final filtered = members
        .where((m) {
      final uname = (m['username'] ?? '').toString().toLowerCase();
      final fname = (m['full_name'] ?? '').toString().toLowerCase();
      if (q.isEmpty) return true;
      return uname.contains(q) || fname.contains(q);
    })
        .take(15)
        .toList();

    if (filtered.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        color: surface,
        child: Text(
            query.isEmpty ? '// Нет участников' : '// @$query не найден',
            style: TextStyle(color: primary.withValues(alpha: 0.5), fontSize: 11, fontFamily: 'monospace')),
      );
    }

    return Container(
      height: 72,
      color: surface,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        itemCount: filtered.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (_, i) {
          final m = filtered[i];
          final username = (m['username'] ?? '').toString();
          final fullName = (m['full_name'] ?? '').toString();
          final avatar = (m['avatar_url'] ?? '').toString();

          return InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => onPick(username),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: primary.withValues(alpha: 0.3))),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 14,
                    backgroundColor: primary.withValues(alpha: 0.15),
                    backgroundImage: avatar.isNotEmpty ? CachedNetworkImageProvider(avatar, maxWidth: 160) : null,
                    child: avatar.isEmpty
                        ? Text(username.isNotEmpty ? username[0].toUpperCase() : '?',
                        style: TextStyle(color: primary, fontSize: 11, fontWeight: FontWeight.w700))
                        : null,
                  ),
                  const SizedBox(width: 8),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('@$username',
                          style: TextStyle(
                              color: primary,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              fontFamily: 'monospace')),
                      if (fullName.isNotEmpty)
                        Text(fullName,
                            style: const TextStyle(color: Colors.white54, fontSize: 10),
                            overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _TypingGlitchText extends StatefulWidget {
  final bool isTyping;
  final bool isMuted;
  final Color primary;
  final String idleText;

  const _TypingGlitchText({
    required this.isTyping,
    required this.isMuted,
    required this.primary,
    required this.idleText,
  });

  @override
  State<_TypingGlitchText> createState() => _TypingGlitchTextState();
}

class _TypingGlitchTextState extends State<_TypingGlitchText> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 200))..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isTyping) {
      return AnimatedBuilder(
        animation: _ctrl,
        builder: (_, __) {
          final t = _ctrl.value;
          final shift = t < 0.5 ? 1.2 : -1.2;
          return Transform.translate(
            offset: Offset(shift, 0),
            child: Text(
              'печатает...',
              style: TextStyle(
                  color: widget.primary,
                  fontSize: 10,
                  fontStyle: FontStyle.italic,
                  fontFamily: 'monospace',
                  shadows: [Shadow(color: widget.primary.withValues(alpha: 0.8), blurRadius: 8)]),
            ),
          );
        },
      );
    }
    return Row(
      children: [
        if (widget.isMuted)
          Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Icon(Icons.notifications_off, size: 10, color: AtherColors.textSecondary)),
        Text(widget.idleText, style: TextStyle(color: AtherColors.textSecondary, fontSize: 10)),
      ],
    );
  }
}

class _AnimatedMessageBubble extends StatefulWidget {
  final Widget child;
  final bool shouldAnimate;
  final String style;
  final double speed;
  final Color glowColor;
  final VoidCallback? onAnimationComplete;

  const _AnimatedMessageBubble({
    super.key,
    required this.child,
    required this.shouldAnimate,
    required this.style,
    required this.speed,
    required this.glowColor,
    this.onAnimationComplete,
  });

  @override
  State<_AnimatedMessageBubble> createState() => _AnimatedMessageBubbleState();
}

class _AnimatedMessageBubbleState extends State<_AnimatedMessageBubble> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _fade;
  late Animation<Offset> _slide;
  late Animation<double> _scale;
  late Animation<double> _glow;

  @override
  void initState() {
    super.initState();

    final speed = widget.speed <= 0 ? 1.0 : widget.speed;
    final durationMs = (700 / speed).round();

    _ctrl = AnimationController(vsync: this, duration: Duration(milliseconds: durationMs));

    _fade = CurvedAnimation(parent: _ctrl, curve: const Interval(0.0, 0.5, curve: Curves.easeOut));

    _slide = Tween<Offset>(begin: const Offset(0, 0.35), end: Offset.zero)
        .animate(CurvedAnimation(parent: _ctrl, curve: const Interval(0.0, 0.6, curve: Curves.easeOutCubic)));

    _scale = Tween<double>(begin: 0.92, end: 1.0)
        .animate(CurvedAnimation(parent: _ctrl, curve: const Interval(0.0, 0.7, curve: Curves.easeOutBack)));

    _glow = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 30),
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.0), weight: 20),
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 50),
    ]).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));

    if (!widget.shouldAnimate || widget.style == 'none') {
      _ctrl.value = 1.0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        widget.onAnimationComplete?.call();
      });
    } else {
      _ctrl.forward().whenComplete(() {
        widget.onAnimationComplete?.call();
      });
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  double _glitchShift() {
    if (widget.style != 'neon_glitch') return 0.0;
    final t = _ctrl.value;
    if (t > 0.30) return 0.0;
    final phase = (t / 0.05).floor();
    const shifts = [3.0, -3.0, 2.0, -1.0, 0.0, 1.0];
    return shifts[phase % shifts.length];
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.shouldAnimate || widget.style == 'none') {
      return widget.child;
    }

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        final glowStrength = _glow.value;
        final gx = _glitchShift();

        return Opacity(
          opacity: _fade.value.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(_slide.value.dx * MediaQuery.of(context).size.width, _slide.value.dy * 60),
            child: Transform.translate(
              offset: Offset(gx, 0),
              child: Transform.scale(
                scale: _scale.value,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: widget.style == 'neon_glitch' && glowStrength > 0
                        ? [
                      BoxShadow(
                          color: widget.glowColor.withValues(alpha: 0.65 * glowStrength),
                          blurRadius: 22 * glowStrength,
                          spreadRadius: 2 * glowStrength),
                      BoxShadow(
                          color: widget.glowColor.withValues(alpha: 0.35 * glowStrength),
                          blurRadius: 44 * glowStrength,
                          spreadRadius: 4 * glowStrength),
                    ]
                        : null,
                  ),
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}