import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Ather Feed: посты, комментарии (дерево), голоса и мягкое удаление.
///
/// Голоса хранятся в `feed_votes(target_type, target_id, value)`, поэтому
/// старые колонки `vote`/`post_id` больше не используются.
class FeedService {
  final SupabaseClient _supabase = Supabase.instance.client;

  String? get currentUserId => _supabase.auth.currentUser?.id;

  static const String _postSelect =
      '*, profiles!feed_posts_author_id_fkey(id, username, full_name, avatar_url)';
  static const String _commentSelect =
      '*, profiles!feed_comments_author_id_fkey(id, username, full_name, avatar_url)';

  Future<bool> isAdmin() async {
    try {
      final res = await _supabase.rpc('is_admin');
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> getFeed({
    int limit = 20,
    int offset = 0,
    String sort = 'hot',
  }) async {
    final base = _supabase
        .from('feed_posts')
        .select(_postSelect)
        .eq('is_deleted', false);

    final ordered = sort == 'new'
        ? base.order('created_at', ascending: false)
        : base
            .order('hot_score', ascending: false)
            .order('created_at', ascending: false);

    final res = await ordered
        .range(offset, offset + limit - 1)
        .timeout(const Duration(seconds: 12));

    final posts = List<Map<String, dynamic>>.from(res as List);
    for (final post in posts) {
      post['hot_score'] = (post['hot_score'] as num?)?.toDouble() ?? 0.0;
      post['likes_count'] = (post['likes_count'] as num?)?.toInt() ?? 0;
      post['comments_count'] = (post['comments_count'] as num?)?.toInt() ?? 0;
      post['views_count'] = (post['views_count'] as num?)?.toInt() ?? 0;
    }
    return posts;
  }

  Future<Map<String, dynamic>?> loadPost(String postId) async {
    try {
      final res = await _supabase
          .from('feed_posts')
          .select(_postSelect)
          .eq('id', postId)
          .eq('is_deleted', false)
          .maybeSingle();
      return res;
    } catch (e) {
      debugPrint('SYS// FEED: loadPost error: $e');
      return null;
    }
  }

  Future<String?> createPost({
    required String title,
    String? content,
    List<String> mediaUrls = const [],
  }) async {
    try {
      await _refreshSession();
      final uid = currentUserId;
      if (uid == null) return null;

      final res = await _supabase
          .from('feed_posts')
          .insert({
            'author_id': uid,
            'title': title.trim(),
            'content': (content ?? '').trim(),
            'media_urls': mediaUrls.isEmpty ? null : mediaUrls,
          })
          .select('id')
          .single();

      return res['id']?.toString();
    } on PostgrestException catch (e) {
      debugPrint('SYS// FEED: createPost ${e.code} ${e.message}');
      return null;
    } catch (e) {
      debugPrint('SYS// FEED: createPost error: $e');
      return null;
    }
  }

  Future<bool> updatePost(
    String postId, {
    required String title,
    required String content,
  }) async {
    try {
      await _refreshSession();
      await _supabase
          .from('feed_posts')
          .update({
            'title': title.trim(),
            'content': content.trim(),
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', postId)
          .timeout(const Duration(seconds: 10));
      return true;
    } catch (e) {
      debugPrint('SYS// FEED: updatePost error: $e');
      return false;
    }
  }

  /// Мягкое удаление поста и его комментариев (RPC проверяет автора/админа).
  Future<String?> deletePost(String postId) async {
    try {
      await _refreshSession();
      final res = await _supabase.rpc(
        'feed_soft_delete_post',
        params: {'p_post_id': postId},
      );
      if (res is Map && res['ok'] == false) {
        return _errorText(res['error']?.toString());
      }
      return null;
    } on PostgrestException catch (e) {
      return _errorText(e.message);
    } catch (e) {
      debugPrint('SYS// FEED: deletePost error: $e');
      return 'Не удалось удалить пост.';
    }
  }

  /// Голос за пост/комментарий: +1, -1 или повторный клик (отмена).
  Future<int?> vote(String targetType, String targetId, int value) async {
    try {
      await _refreshSession();
      final res = await _supabase.rpc(
        'feed_vote',
        params: {
          'p_target_type': targetType,
          'p_target_id': targetId,
          'p_value': value,
        },
      );
      return (res as num?)?.toInt();
    } on PostgrestException catch (e) {
      debugPrint('SYS// FEED: vote ${e.code} ${e.message}');
      return null;
    } catch (e) {
      debugPrint('SYS// FEED: vote error: $e');
      return null;
    }
  }

  Future<Map<String, int>> loadMyVotes({
    required String targetType,
    required List<String> targetIds,
  }) async {
    if (targetIds.isEmpty) return {};
    final uid = currentUserId;
    if (uid == null) return {};

    try {
      final res = await _supabase
          .from('feed_votes')
          .select('target_id, value')
          .eq('user_id', uid)
          .eq('target_type', targetType)
          .inFilter('target_id', targetIds);

      final out = <String, int>{};
      for (final row in res as List) {
        out[row['target_id'].toString()] = (row['value'] as num).toInt();
      }
      return out;
    } catch (e) {
      debugPrint('SYS// FEED: loadMyVotes error: $e');
      return {};
    }
  }

  Future<List<Map<String, dynamic>>> loadComments(String postId) async {
    try {
      final res = await _supabase
          .from('feed_comments')
          .select(_commentSelect)
          .eq('post_id', postId)
          .eq('is_deleted', false)
          .order('created_at', ascending: true);
      return List<Map<String, dynamic>>.from(res as List);
    } catch (e) {
      debugPrint('SYS// FEED: loadComments error: $e');
      return [];
    }
  }

  Future<String?> createComment({
    required String postId,
    required String content,
    String? parentId,
  }) async {
    try {
      await _refreshSession();
      final uid = currentUserId;
      if (uid == null) return 'Сессия истекла. Войдите заново.';

      await _supabase.from('feed_comments').insert({
        'post_id': postId,
        'author_id': uid,
        'content': content.trim(),
        'parent_id': parentId,
      });
      return null;
    } on PostgrestException catch (e) {
      debugPrint('SYS// FEED: createComment ${e.code} ${e.message}');
      return e.message;
    } catch (e) {
      debugPrint('SYS// FEED: createComment error: $e');
      return 'Не удалось отправить комментарий.';
    }
  }

  Future<bool> deleteComment(String commentId) async {
    try {
      final uid = currentUserId;
      if (uid == null) return false;
      await _supabase.from('feed_comments').update({
        'is_deleted': true,
        'deleted_at': DateTime.now().toUtc().toIso8601String(),
        'deleted_by': uid,
      }).eq('id', commentId);
      return true;
    } catch (e) {
      debugPrint('SYS// FEED: deleteComment error: $e');
      return false;
    }
  }

  Future<void> markView(String postId) async {
    try {
      await _supabase.rpc('feed_mark_view', params: {'p_post_id': postId});
    } catch (e) {
      debugPrint('SYS// FEED: markView error: $e');
    }
  }

  Future<void> _refreshSession() async {
    try {
      final session = _supabase.auth.currentSession;
      if (session == null) return;
      if (session.isExpired) {
        await _supabase.auth.refreshSession();
      }
    } catch (e) {
      debugPrint('SYS// FEED: refreshSession failed: $e');
    }
  }

  static String _errorText(String? code) {
    switch (code) {
      case 'post_not_found':
        return 'Пост уже удалён.';
      case 'forbidden':
        return 'Нет прав на это действие.';
      case 'not_authenticated':
        return 'Сессия истекла. Войдите заново.';
      default:
        return code == null || code.isEmpty ? 'Ошибка операции.' : code;
    }
  }
}
