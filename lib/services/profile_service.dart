import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:image_picker/image_picker.dart';

class ProfileService {
  final SupabaseClient _supabase;
  ProfileService({SupabaseClient? client})
      : _supabase = client ?? Supabase.instance.client;

  // ═══════════════════════════════════════════════════════════════════
  // ПОЛУЧИТЬ ПОЛНЫЙ ПРОФИЛЬ
  // ═══════════════════════════════════════════════════════════════════
  Future<Map<String, dynamic>?> getProfileFull(String userId) async {
    try {
      final res = await _supabase.rpc('get_profile_full', params: {
        'p_user_id': userId,
      }).timeout(const Duration(seconds: 6));
      if (res is List && res.isNotEmpty) {
        return Map<String, dynamic>.from(res.first);
      }
      return null;
    } catch (e) {
      debugPrint('SYS// PROF: getProfileFull error: $e');
      return null;
    }
  }

  // ═══════════════════════════════════════════════════════════════════
  // ОБНОВИТЬ ПРОФИЛЬ
  // ═══════════════════════════════════════════════════════════════════
  Future<bool> updateProfile({
    String? username,
    String? fullName,
    String? bio,
    String? website,
    String? avatarUrl,
  }) async {
    try {
      await _supabase.rpc('update_profile_extended', params: {
        'p_username': username,
        'p_full_name': fullName,
        'p_bio': bio,
        'p_website': website,
        'p_avatar_url': avatarUrl,
      }).timeout(const Duration(seconds: 8));
      return true;
    } on PostgrestException catch (e) {
      final msg = '${e.message} ${e.details ?? ''}'.toLowerCase();
      if (msg.contains('username_taken')) {
        throw Exception('Этот @username уже занят');
      }
      if (msg.contains('invalid_username_length')) {
        throw Exception('Username — от 3 до 20 символов');
      }
      if (msg.contains('invalid_username_format')) {
        throw Exception('Username: только латиница, цифры и _');
      }
      throw Exception(e.message);
    } catch (e) {
      debugPrint('SYS// PROF: updateProfile error: $e');
      throw Exception('Ошибка обновления: $e');
    }
  }

  // ═══════════════════════════════════════════════════════════════════
  // АВАТАРКА
  // ═══════════════════════════════════════════════════════════════════
  Future<String?> uploadAvatar(File file) async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return null;
    try {
      final ext = file.path.split('.').last;
      final path = '$uid/avatar_${DateTime.now().millisecondsSinceEpoch}.$ext';
      await _supabase.storage.from('avatars').upload(
            path,
            file,
            fileOptions: const FileOptions(cacheControl: '3600', upsert: true),
          );
      return _supabase.storage.from('avatars').getPublicUrl(path);
    } catch (e) {
      debugPrint('SYS// PROF: uploadAvatar error: $e');
      return null;
    }
  }

  Future<XFile?> pickAvatar() async {
    final picker = ImagePicker();
    return picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
      maxWidth: 800,
      maxHeight: 800,
    );
  }

  // ═══════════════════════════════════════════════════════════════════
  // PINNED USERNAME
  // ═══════════════════════════════════════════════════════════════════
  Future<bool> setPinnedUsername(bool pinned) async {
    try {
      await _supabase.rpc('set_pinned_username', params: {
        'p_pinned': pinned,
      }).timeout(const Duration(seconds: 6));
      return true;
    } on PostgrestException catch (e) {
      final msg = '${e.message} ${e.details ?? ''}'.toLowerCase();
      if (msg.contains('pinned_cooldown')) {
        throw Exception('Можно менять раз в 30 дней');
      }
      throw Exception(e.message);
    }
  }
}