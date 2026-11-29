import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ather_messenger/services/db_service.dart';

class ChannelService {
  static final ChannelService _instance = ChannelService._internal();
  factory ChannelService() => _instance;
  ChannelService._internal();

  final SupabaseClient _supabase = Supabase.instance.client;

  /// Генерация уникального короткого инвайт-кода
  String _generateInviteCode() {
    const chars = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final rnd = Random.secure();
    return List.generate(8, (_) => chars[rnd.nextInt(chars.length)]).join();
  }

  /// Создание нового Канала или Группы
  Future<Map<String, dynamic>?> createChannelOrGroup({
    required String title,
    required String description,
    required String type, // 'group' или 'channel'
    required bool isPrivate,
    required List<String> initialMemberIds,
  }) async {
    try {
      final currentUserId = _supabase.auth.currentUser?.id;
      if (currentUserId == null) return null;

      final inviteCode = _generateInviteCode();

      // 1. Создаем сам чат/канал в базе
      final chatData = await _supabase.from('chats').insert({
        'name': title,
        'description': description,
        'type': type,
        'is_public': !isPrivate,
        'invite_code': inviteCode,
        'created_by': currentUserId,
      }).select().single();

      final chatId = chatData['id'];

      // 2. Формируем список участников (создатель = owner, остальные = member)
      final List<Map<String, dynamic>> participants = [
        {
          'chat_id': chatId,
          'user_id': currentUserId,
          'role': 'owner',
        }
      ];

      for (var userId in initialMemberIds) {
        participants.add({
          'chat_id': chatId,
          'user_id': userId,
          'role': 'member',
        });
      }

      await _supabase.from('chat_participants').insert(participants);
      return chatData;
    } catch (e) {
      debugPrint('SYS//: Create channel error: $e');
      rethrow;
    }
  }

  /// Вход в канал/чат по инвайт-коду (по ссылке)
  Future<bool> joinByInviteCode(String inviteCode) async {
    try {
      final currentUserId = _supabase.auth.currentUser?.id;
      if (currentUserId == null) return false;

      // Ищем чат по коду
      final chat = await _supabase
          .from('chats')
          .select('id')
          .eq('invite_code', inviteCode)
          .maybeSingle();

      if (chat == null) return false;

      final chatId = chat['id'];

      // Проверяем, не состоит ли уже пользователь
      final existing = await _supabase
          .from('chat_participants')
          .select()
          .eq('chat_id', chatId)
          .eq('user_id', currentUserId)
          .maybeSingle();

      if (existing != null) return true; // Уже в чате

      // Добавляем пользователя
      await _supabase.from('chat_participants').insert({
        'chat_id': chatId,
        'user_id': currentUserId,
        'role': 'member',
      });

      return true;
    } catch (e) {
      debugPrint('SYS//: Join code error: $e');
      return false;
    }
  }

  /// Проверка прав: может ли пользователь отправлять сообщения (для каналов)
  Future<bool> canPostInChat(String chatId) async {
    try {
      final currentUserId = _supabase.auth.currentUser?.id;
      if (currentUserId == null) return false;

      final chat = await _supabase.from('chats').select('type').eq('id', chatId).single();
      final type = chat['type'] ?? 'group';

      // В обычных группах писать могут все
      if (type == 'group' || type == 'direct') return true;

      // В каналах могут писать только owner и admin
      final participant = await _supabase
          .from('chat_participants')
          .select('role')
          .eq('chat_id', chatId)
          .eq('user_id', currentUserId)
          .single();

      final role = participant['role'];
      return role == 'owner' || role == 'admin';
    } catch (e) {
      return false;
    }
  }

  /// Полное удаление группы или канала (доступно только владельцу)
  Future<bool> deleteChannelOrGroup(String chatId) async {
    try {
      final currentUserId = _supabase.auth.currentUser?.id;
      if (currentUserId == null) return false;

      // 1. Проверяем, является ли текущий пользователь создателем чата
      final chatData = await _supabase
          .from('chats')
          .select('created_by')
          .eq('id', chatId)
          .maybeSingle();

      if (chatData == null) return false;
      final ownerId = chatData['created_by']?.toString();

      if (ownerId != currentUserId) {
        debugPrint('SYS//: Отказ в удалении: пользователь не является владельцем');
        return false;
      }

      // 2. Удаляем из Supabase (каскадное удаление сотрет участников и сообщения в БД)
      await _supabase.from('chats').delete().eq('id', chatId);

      // 3. Удаляем чат и его кэш локально через DBService
      await DBService().deleteChatLocally(chatId);

      debugPrint('SYS//: Группа/канал $chatId успешно удалена');
      return true;
    } catch (e) {
      debugPrint('SYS//: Ошибка при удалении группы/канала: $e');
      return false;
    }
  }
}