import 'dart:async';

import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:provider/provider.dart';

import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/services/feed_service.dart';
import 'package:ather_messenger/utils/time_formatter.dart';

class PostDetailScreen extends StatefulWidget {
  final String postId;
  const PostDetailScreen({super.key, required this.postId});

  @override
  State<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends State<PostDetailScreen> {
  final _service = FeedService();
  final _commentController = TextEditingController();

  Map<String, dynamic>? _post;
  List<Map<String, dynamic>> _comments = [];
  final Map<String, int> _myVotes = {};

  bool _loading = true;
  bool _submitting = false;
  bool _isAdmin = false;
  String? _uid;
  String? _replyToId;
  String? _replyToName;
  Timer? _viewTimer;

  bool get _isAuthor => _post != null && _post!['author_id']?.toString() == _uid;
  bool get _canDelete => _isAuthor || _isAdmin;

  @override
  void initState() {
    super.initState();
    _uid = _service.currentUserId;
    _load();
    _viewTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) _service.markView(widget.postId);
    });
  }

  @override
  void dispose() {
    _viewTimer?.cancel();
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait<Object?>([
        _service.loadPost(widget.postId),
        _service.loadComments(widget.postId),
        _service.isAdmin(),
      ]);

      final post = results[0] as Map<String, dynamic>?;
      final comments = results[1] as List<Map<String, dynamic>>;
      _isAdmin = results[2] == true;

      final votes = await _service.loadMyVotes(
        targetType: 'post',
        targetIds: [widget.postId],
      );
      final commentVotes = await _service.loadMyVotes(
        targetType: 'comment',
        targetIds: comments.map((c) => c['id'].toString()).toList(),
      );

      if (!mounted) return;
      setState(() {
        _post = post;
        _comments = comments;
        _myVotes
          ..clear()
          ..addAll(votes)
          ..addAll(commentVotes);
        _loading = false;
      });
    } catch (e) {
      debugPrint('SYS// FEED: detail load error: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _vote(String type, String id, int value, {String? key}) async {
    final voteKey = key ?? id;
    final current = _myVotes[voteKey] ?? 0;

    setState(() {
      if (current == value) {
        _myVotes.remove(voteKey);
      } else {
        _myVotes[voteKey] = value;
      }
    });

    final rating = await _service.vote(type, id, value);
    if (!mounted) return;

    setState(() {
      if (type == 'post' && _post != null && rating != null) {
        _post!['likes_count'] = rating;
      } else if (type == 'comment' && rating != null) {
        final index = _comments.indexWhere((c) => c['id'].toString() == id);
        if (index != -1) _comments[index]['rating'] = rating;
      }
    });
  }

  Future<void> _submitComment() async {
    final text = _commentController.text.trim();
    if (text.isEmpty) return;

    setState(() => _submitting = true);
    final error = await _service.createComment(
      postId: widget.postId,
      content: text,
      parentId: _replyToId,
    );
    if (!mounted) return;

    setState(() => _submitting = false);
    if (error == null) {
      _commentController.clear();
      setState(() {
        _replyToId = null;
        _replyToName = null;
      });
      await _load();
    } else {
      _snack(error, Colors.redAccent);
    }
  }

  Future<void> _editPost() async {
    final post = _post;
    if (post == null || !_isAuthor) return;

    final titleCtrl = TextEditingController(text: post['title']?.toString() ?? '');
    final contentCtrl = TextEditingController(text: post['content']?.toString() ?? '');
    final theme = Provider.of<ThemeProvider>(context, listen: false);

    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.surfaceColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: theme.primaryColor.withValues(alpha: 0.35)),
        ),
        title: Text(
          '// РЕДАКТИРОВАТЬ ПОСТ',
          style: TextStyle(
            color: theme.primaryColor,
            fontFamily: 'monospace',
            fontSize: 13,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                maxLength: 120,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Заголовок',
                  labelStyle: TextStyle(color: Colors.grey),
                ),
              ),
              TextField(
                controller: contentCtrl,
                maxLines: 6,
                maxLength: 5000,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Текст',
                  labelStyle: TextStyle(color: Colors.grey),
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
              backgroundColor: theme.primaryColor,
              foregroundColor: Colors.black,
            ),
            child: const Text('СОХРАНИТЬ'),
          ),
        ],
      ),
    );

    if (save != true) return;
    if (titleCtrl.text.trim().isEmpty) {
      _snack('Заголовок не может быть пустым', Colors.redAccent);
      return;
    }

    final ok = await _service.updatePost(
      widget.postId,
      title: titleCtrl.text,
      content: contentCtrl.text,
    );
    if (!mounted) return;
    _snack(ok ? 'Пост обновлён' : 'Не удалось сохранить', ok ? Colors.green : Colors.redAccent);
    if (ok) await _load();
  }

  Future<void> _deletePost() async {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.surfaceColor,
        title: const Text(
          'Удалить пост?',
          style: TextStyle(color: Color(0xFFFF6B7A), fontFamily: 'monospace'),
        ),
        content: const Text(
          'Пост и его комментарии будут скрыты из ленты.',
          style: TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ОТМЕНА'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('УДАЛИТЬ', style: TextStyle(color: Color(0xFFFF6B7A))),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final error = await _service.deletePost(widget.postId);
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context, true);
    } else {
      _snack(error, Colors.redAccent);
    }
  }

  Future<void> _deleteComment(Map<String, dynamic> comment) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить комментарий?'),
        content: const Text('Комментарий будет скрыт.', style: TextStyle(fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ОТМЕНА'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('УДАЛИТЬ', style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final ok = await _service.deleteComment(comment['id'].toString());
    if (!mounted) return;
    if (ok) await _load();
  }

  void _replyTo(Map<String, dynamic> comment) {
    final author = comment['profiles'] as Map<String, dynamic>?;
    final name = author?['username']?.toString() ??
        author?['full_name']?.toString() ??
        'комментарий';
    setState(() {
      _replyToId = comment['id'].toString();
      _replyToName = name;
    });
  }

  void _snack(String text, Color color) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text, style: const TextStyle(fontSize: 12)),
        backgroundColor: color,
      ));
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
          '// ПОСТ',
          style: TextStyle(
            color: primary,
            fontFamily: 'monospace',
            fontWeight: FontWeight.bold,
            fontSize: 14,
          ),
        ),
        actions: [
          if (_post != null && _isAuthor)
            IconButton(
              tooltip: 'Редактировать',
              icon: Icon(Icons.edit_outlined, color: primary),
              onPressed: _editPost,
            ),
          if (_post != null && _canDelete)
            IconButton(
              tooltip: 'Удалить',
              icon: const Icon(Icons.delete_outline, color: Color(0xFFFF6B7A)),
              onPressed: _deletePost,
            ),
        ],
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: primary))
          : _post == null
              ? Center(
                  child: Text(
                    'Пост удалён или недоступен',
                    style: TextStyle(color: primary.withValues(alpha: 0.6)),
                  ),
                )
              : Column(
                  children: [
                    Expanded(
                      child: RefreshIndicator(
                        color: primary,
                        onRefresh: _load,
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
                          children: [
                            _postHeader(_post!, primary, surface),
                            const SizedBox(height: 16),
                            _commentsBlock(primary, surface),
                          ],
                        ),
                      ),
                    ),
                    _commentInput(primary, surface),
                  ],
                ),
    );
  }

  Widget _postHeader(Map<String, dynamic> post, Color primary, Color surface) {
    final author = post['profiles'] as Map<String, dynamic>?;
    final authorName = author?['username']?.toString() ??
        author?['full_name']?.toString() ??
        'Аноним';
    final avatar = author?['avatar_url']?.toString();
    final media = (post['media_urls'] as List?)?.cast<String>() ?? const [];
    final rating = (post['likes_count'] as num?)?.toInt() ?? 0;
    final myVote = _myVotes[widget.postId] ?? 0;
    final comments = (post['comments_count'] as num?)?.toInt() ?? _comments.length;
    final views = (post['views_count'] as num?)?.toInt() ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          post['title']?.toString() ?? '',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 21,
            fontWeight: FontWeight.w900,
            height: 1.25,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            CircleAvatar(
              radius: 13,
              backgroundColor: primary.withValues(alpha: 0.12),
              backgroundImage:
                  (avatar != null && avatar.isNotEmpty) ? CachedNetworkImageProvider(avatar) : null,
              child: (avatar == null || avatar.isEmpty)
                  ? Text(
                      authorName.isNotEmpty ? authorName[0].toUpperCase() : '?',
                      style: TextStyle(color: primary, fontSize: 10),
                    )
                  : null,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '@$authorName',
                style: TextStyle(color: primary, fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ),
            Text(
              TimeFormatter.format(post['created_at']?.toString()),
              style: const TextStyle(color: Colors.grey, fontSize: 10),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if ((post['content']?.toString() ?? '').trim().isNotEmpty)
          Text(
            post['content'].toString(),
            style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.55),
          ),
        if (media.isNotEmpty) ...[
          const SizedBox(height: 12),
          ...media.map(
            (url) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: CachedNetworkImage(
                  imageUrl: url,
                  fit: BoxFit.cover,
                  placeholder: (_, __) => Container(
                    height: 200,
                    color: Colors.black26,
                    child: Center(
                      child: CircularProgressIndicator(color: primary, strokeWidth: 2),
                    ),
                  ),
                  errorWidget: (_, __, ___) => Container(
                    height: 200,
                    color: Colors.black26,
                    child: const Icon(Icons.broken_image, color: Colors.white38),
                  ),
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            _voteButton(
              icon: Icons.arrow_upward_rounded,
              active: myVote == 1,
              activeColor: primary,
              onTap: () => _vote('post', widget.postId, 1),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                '$rating',
                style: TextStyle(
                  color: rating > 0
                      ? primary
                      : rating < 0
                          ? Colors.redAccent
                          : Colors.white70,
                  fontWeight: FontWeight.w900,
                  fontFamily: 'monospace',
                ),
              ),
            ),
            _voteButton(
              icon: Icons.arrow_downward_rounded,
              active: myVote == -1,
              activeColor: Colors.redAccent,
              onTap: () => _vote('post', widget.postId, -1),
            ),
            const SizedBox(width: 16),
            Icon(Icons.comment_outlined, color: Colors.grey, size: 16),
            const SizedBox(width: 4),
            Text('$comments', style: const TextStyle(color: Colors.grey, fontSize: 11)),
            const SizedBox(width: 12),
            Icon(Icons.visibility_outlined, color: Colors.grey, size: 16),
            const SizedBox(width: 4),
            Text('$views', style: const TextStyle(color: Colors.grey, fontSize: 11)),
          ],
        ),
        Divider(color: primary.withValues(alpha: 0.15)),
        Text(
          '// КОММЕНТАРИИ (${_comments.length})',
          style: TextStyle(
            color: primary.withValues(alpha: 0.75),
            fontFamily: 'monospace',
            fontSize: 11,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.0,
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _voteButton({
    required IconData icon,
    required bool active,
    required Color activeColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: active ? activeColor.withValues(alpha: 0.14) : Colors.transparent,
        ),
        child: Icon(icon, size: 20, color: active ? activeColor : Colors.white38),
      ),
    );
  }

  Widget _commentsBlock(Color primary, Color surface) {
    final roots = _comments.where((c) => c['parent_id'] == null).toList();
    if (roots.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: Text(
            '// Пока нет комментариев',
            style: TextStyle(color: primary.withValues(alpha: 0.45), fontSize: 12),
          ),
        ),
      );
    }

    return Column(
      children: roots
          .map((c) => _commentNode(c, primary, surface, 0, <String>{}))
          .toList(),
    );
  }

  Widget _commentNode(
    Map<String, dynamic> comment,
    Color primary,
    Color surface,
    int depth,
    Set<String> visited,
  ) {
    final id = comment['id'].toString();
    if (visited.contains(id) || depth > 5) return const SizedBox.shrink();
    visited.add(id);

    final author = comment['profiles'] as Map<String, dynamic>?;
    final name = author?['username']?.toString() ??
        author?['full_name']?.toString() ??
        'Аноним';
    final rating = (comment['rating'] as num?)?.toInt() ?? 0;
    final myVote = _myVotes[id] ?? 0;
    final isMine = comment['author_id']?.toString() == _uid;
    final replies = _comments.where((c) => c['parent_id']?.toString() == id).toList();

    return Padding(
      padding: EdgeInsets.only(left: depth * 14.0, bottom: 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: primary.withValues(alpha: 0.12)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '@$name',
                  style: TextStyle(
                    color: primary.withValues(alpha: 0.9),
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  TimeFormatter.format(comment['created_at']?.toString()),
                  style: const TextStyle(color: Colors.grey, fontSize: 9),
                ),
                const Spacer(),
                if (isMine || _isAdmin)
                  InkWell(
                    onTap: () => _deleteComment(comment),
                    child: const Padding(
                      padding: EdgeInsets.all(3),
                      child: Icon(Icons.close, size: 14, color: Colors.white38),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              comment['content']?.toString() ?? '',
              style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.4),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                InkWell(
                  onTap: () => _vote('comment', id, 1),
                  child: Icon(
                    Icons.arrow_upward_rounded,
                    size: 16,
                    color: myVote == 1 ? primary : Colors.white38,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Text(
                    '$rating',
                    style: TextStyle(
                      color: rating > 0
                          ? primary
                          : rating < 0
                              ? Colors.redAccent
                              : Colors.white54,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                InkWell(
                  onTap: () => _vote('comment', id, -1),
                  child: Icon(
                    Icons.arrow_downward_rounded,
                    size: 16,
                    color: myVote == -1 ? Colors.redAccent : Colors.white38,
                  ),
                ),
                const SizedBox(width: 14),
                InkWell(
                  onTap: () => _replyTo(comment),
                  child: Text(
                    'ответить',
                    style: TextStyle(color: primary.withValues(alpha: 0.8), fontSize: 10),
                  ),
                ),
              ],
            ),
            if (replies.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(
                  children: replies
                      .map((r) => _commentNode(r, primary, surface, depth + 1, visited))
                      .toList(),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _commentInput(Color primary, Color surface) {
    return Container(
      padding: EdgeInsets.only(
        left: 12,
        right: 12,
        top: 8,
        bottom: MediaQuery.of(context).viewInsets.bottom + 8,
      ),
      decoration: BoxDecoration(
        color: surface,
        border: Border(top: BorderSide(color: primary.withValues(alpha: 0.15))),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_replyToId != null)
            Row(
              children: [
                Icon(Icons.reply, color: primary, size: 14),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    'Ответ @${_replyToName ?? ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: primary, fontSize: 11),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 16),
                  onPressed: () => setState(() {
                    _replyToId = null;
                    _replyToName = null;
                  }),
                ),
              ],
            ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _commentController,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  maxLines: 4,
                  minLines: 1,
                  maxLength: 2000,
                  decoration: InputDecoration(
                    hintText: _replyToId == null ? 'Комментарий…' : 'Ответ…',
                    hintStyle: const TextStyle(color: Colors.grey, fontSize: 12),
                    counterText: '',
                    filled: true,
                    fillColor: Colors.black.withValues(alpha: 0.18),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 42,
                height: 42,
                child: ElevatedButton(
                  onPressed: _submitting ? null : _submitComment,
                  style: ElevatedButton.styleFrom(
                    padding: EdgeInsets.zero,
                    backgroundColor: primary,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: _submitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                        )
                      : const Icon(Icons.send, size: 18),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
