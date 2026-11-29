import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ather_messenger/services/ghost_mode.dart';

class PresenceService {
  static final PresenceService _instance = PresenceService._();
  factory PresenceService() => _instance;
  PresenceService._();

  final _supabase = Supabase.instance.client;
  RealtimeChannel? _globalChannel;

  /// Список ID пользователей, которые сейчас онлайн
  final ValueNotifier<Set<String>> onlineUsers = ValueNotifier({});

  /// Инициализация (вызывать при старте приложения и после логина)
  void init() {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return;
    if (_globalChannel != null) return; // Уже подключены

    _globalChannel = _supabase.channel('global_presence');

    _globalChannel!
        .onPresenceSync((_) {
      final state = _globalChannel!.presenceState();
      final Set<String> ids = {};

      // ИСПРАВЛЕНО ЗДЕСЬ: Проходимся по List<SinglePresenceState>
      for (final singleState in state) {
        for (final presence in singleState.presences) {
          final userId = presence.payload['user_id']; // В новой версии данные в payload
          if (userId is String) ids.add(userId);
        }
      }

      onlineUsers.value = ids;
    })
        .subscribe((status, error) async {
      if (status == RealtimeSubscribeStatus.subscribed) {
        // SYS//: в призрачном режиме не публикуем онлайн-статус.
        if (GhostMode.enabled.value) {
          await _globalChannel!.untrack();
          return;
        }
        await _globalChannel!.track({
          'user_id': uid,
          'status': 'online',
        });
      }
    });
  }

  /// Обновить last_seen в БД (вызывать при AppLifecycleState.paused)
  Future<void> updateLastSeen() async {
    // SYS//: призрачный режим — не публикуем «был(а)».
    if (GhostMode.enabled.value) return;

    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return;

    try {
      await _supabase.from('profiles').update({
        'last_seen': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', uid);
    } catch (e) {
      debugPrint('SYS// PRESENCE: updateLastSeen error: $e');
    }
  }

  /// Отключение (при логауте)
  void dispose() {
    _globalChannel?.unsubscribe();
    _globalChannel = null;
    onlineUsers.value = {};
  }
}