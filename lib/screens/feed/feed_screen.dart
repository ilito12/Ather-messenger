import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';

import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/services/feed_service.dart';
import 'package:ather_messenger/utils/time_formatter.dart';
import 'package:ather_messenger/screens/feed/post_detail_screen.dart';
import 'package:ather_messenger/screens/feed/create_post_screen.dart';

class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key});

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  final FeedService _service = FeedService();
  final ScrollController _scroll = ScrollController();

  final List<Map<String, dynamic>> _posts = [];
  final Map<String, int> _myVotes = {};

  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;
  String _sort = 'hot';

  @override
  void initState() {
    super.initState();
    _load();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.pixels >=
            _scroll.position.maxScrollExtent - 320 &&
        !_loadingMore &&
        _hasMore) {
      _loadMore();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final posts = await _service.getFeed(sort: _sort);
      final votes = await _service.loadMyVotes(
        targetType: 'post',
        targetIds: posts.map((p) => p['id'].toString()).toList(),
      );
      if (!mounted) return;
      setState(() {
        _posts
          ..clear()
          ..addAll(posts);
        _myVotes
          ..clear()
          ..addAll(votes);
        _hasMore = posts.length >= 20;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    setState(() => _loadingMore = true);
    try {
      final posts = await _service.getFeed(
        offset: _posts.length,
        sort: _sort,
      );
      final votes = await _service.loadMyVotes(
        targetType: 'post',
        targetIds: posts.map((p) => p['id'].toString()).toList(),
      );
      if (!mounted) return;
      setState(() {
        _posts.addAll(posts);
        _myVotes.addAll(votes);
        _hasMore = posts.length >= 20;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _openCreatePost() async {
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const CreatePostScreen()),
    );
    if (created == true) _load();
  }

  Future<void> _openPost(Map<String, dynamic> post) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PostDetailScreen(postId: post['id'].toString())),
    );
    if (mounted) _load();
  }

  Future<void> _vote(Map<String, dynamic> post, int value) async {
    final id = post['id'].toString();
    final current = _myVotes[id] ?? 0;

    setState(() {
      if (current == value) {
        _myVotes.remove(id);
      } else {
        _myVotes[id] = value;
      }
    });

    final rating = await _service.vote('post', id, value);
    if (!mounted) return;

    setState(() {
      if (rating != null) {
        post['likes_count'] = rating;
      }
      if (current == value) {
        _myVotes.remove(id);
      } else {
        _myVotes[id] = value;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;
    final bg = theme.backgroundColor;

    return Scaffold(
      backgroundColor: bg,
      body: Column(
        children: [
          _header(primary, surface),
          Expanded(
            child: _loading
                ? Center(child: CircularProgressIndicator(color: primary))
                : _error != null
                ? _errorView(primary)
                : _posts.isEmpty
                ? _emptyView(primary)
                : RefreshIndicator(
                    color: primary,
                    onRefresh: _load,
                    child: ListView.builder(
                      controller: _scroll,
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(10, 4, 10, 90),
                      itemCount: _posts.length + (_loadingMore ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index >= _posts.length) {
                          return Padding(
                            padding: const EdgeInsets.all(16),
                            child: Center(
                              child: CircularProgressIndicator(
                                color: primary,
                                strokeWidth: 2,
                              ),
                            ),
                          );
                        }
                        return _postCard(_posts[index], primary, surface);
                      },
                    ),
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreatePost,
        backgroundColor: primary,
        foregroundColor: Colors.black,
        icon: const Icon(Icons.edit, size: 18),
        label: const Text(
          'ПОСТ',
          style: TextStyle(
            fontFamily: 'monospace',
            fontWeight: FontWeight.bold,
            fontSize: 11,
            letterSpacing: 0.8,
          ),
        ),
      ),
    );
  }

  Widget _header(Color primary, Color surface) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
      color: surface,
      child: Row(
        children: [
          Icon(Icons.dynamic_feed, color: primary, size: 20),
          const SizedBox(width: 8),
          Text(
            '// ATHER FEED',
            style: TextStyle(
              color: primary,
              fontFamily: 'monospace',
              fontWeight: FontWeight.w900,
              fontSize: 13,
              letterSpacing: 1.2,
            ),
          ),
          const Spacer(),
          _sortChip('Горячее', 'hot', primary, surface),
          const SizedBox(width: 6),
          _sortChip('Новое', 'new', primary, surface),
        ],
      ),
    );
  }

  Widget _sortChip(String label, String value, Color primary, Color surface) {
    final selected = _sort == value;
    return GestureDetector(
      onTap: () {
        if (_sort == value) return;
        setState(() => _sort = value);
        _load();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? primary.withValues(alpha: 0.16) : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: primary.withValues(alpha: selected ? 0.7 : 0.22),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? primary : Colors.grey,
            fontSize: 10,
            fontFamily: 'monospace',
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  Widget _postCard(Map<String, dynamic> post, Color primary, Color surface) {
    final id = post['id'].toString();
    final profile = post['profiles'] as Map<String, dynamic>?;
    final authorName =
        profile?['username']?.toString() ?? profile?['full_name']?.toString() ?? 'Аноним';
    final avatarUrl = profile?['avatar_url']?.toString();
    final rating = (post['likes_count'] as num?)?.toInt() ?? 0;
    final comments = (post['comments_count'] as num?)?.toInt() ?? 0;
    final views = (post['views_count'] as num?)?.toInt() ?? 0;
    final myVote = _myVotes[id] ?? 0;
    final media = (post['media_urls'] as List?)?.cast<String>() ?? const [];
    final preview = (post['content']?.toString() ?? '').trim();

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: primary.withValues(alpha: 0.14)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openPost(post),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _voteColumn(id, rating, myVote, primary, post),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 11,
                          backgroundColor: primary.withValues(alpha: 0.12),
                          backgroundImage: (avatarUrl != null && avatarUrl.isNotEmpty)
                              ? CachedNetworkImageProvider(avatarUrl)
                              : null,
                          child: (avatarUrl == null || avatarUrl.isEmpty)
                              ? Text(
                                  authorName.isNotEmpty ? authorName[0].toUpperCase() : '?',
                                  style: TextStyle(color: primary, fontSize: 9),
                                )
                              : null,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '@$authorName',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: primary.withValues(alpha: 0.85),
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Text(
                          TimeFormatter.format(post['created_at']?.toString()),
                          style: const TextStyle(color: Colors.grey, fontSize: 9),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      post['title']?.toString() ?? '',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        height: 1.25,
                      ),
                    ),
                    if (preview.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        preview,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ],
                    if (media.isNotEmpty) ...[
                      const SizedBox(height: 9),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: CachedNetworkImage(
                          imageUrl: media.first,
                          height: 170,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          placeholder: (_, __) => Container(
                            height: 170,
                            color: Colors.black26,
                            child: Center(
                              child: CircularProgressIndicator(
                                color: primary,
                                strokeWidth: 2,
                              ),
                            ),
                          ),
                          errorWidget: (_, __, ___) => Container(
                            height: 170,
                            color: Colors.black26,
                            child: const Icon(Icons.broken_image, color: Colors.white38),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 9),
                    Row(
                      children: [
                        _metric(Icons.comment_outlined, comments),
                        const SizedBox(width: 12),
                        _metric(Icons.visibility_outlined, views),
                        const Spacer(),
                        Icon(
                          Icons.chevron_right,
                          color: primary.withValues(alpha: 0.5),
                          size: 18,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _voteColumn(
    String id,
    int rating,
    int myVote,
    Color primary,
    Map<String, dynamic> post,
  ) {
    final color = rating > 0
        ? primary
        : rating < 0
            ? Colors.redAccent
            : Colors.white70;

    return Container(
      width: 46,
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.14),
        borderRadius: const BorderRadius.horizontal(left: Radius.circular(14)),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => _vote(post, 1),
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Icon(
                Icons.arrow_upward_rounded,
                size: 20,
                color: myVote == 1 ? primary : Colors.white38,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '$rating',
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w900,
              fontFamily: 'monospace',
            ),
          ),
          const SizedBox(height: 2),
          InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => _vote(post, -1),
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Icon(
                Icons.arrow_downward_rounded,
                size: 20,
                color: myVote == -1 ? Colors.redAccent : Colors.white38,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _metric(IconData icon, int value) {
    return Row(
      children: [
        Icon(icon, color: Colors.grey, size: 14),
        const SizedBox(width: 4),
        Text('$value', style: const TextStyle(color: Colors.grey, fontSize: 10)),
      ],
    );
  }

  Widget _emptyView(Color primary) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.dynamic_feed, size: 56, color: primary.withValues(alpha: 0.3)),
          const SizedBox(height: 14),
          Text(
            '// ЛЕНТА ПУСТА',
            style: TextStyle(
              color: primary,
              fontFamily: 'monospace',
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          const Text('Создайте первый пост!', style: TextStyle(color: Colors.grey)),
          const SizedBox(height: 18),
          ElevatedButton.icon(
            onPressed: _openCreatePost,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Написать пост'),
            style: ElevatedButton.styleFrom(
              backgroundColor: primary,
              foregroundColor: Colors.black,
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorView(Color primary) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, color: Colors.redAccent, size: 44),
            const SizedBox(height: 10),
            Text(
              'Не удалось загрузить ленту.\n$_error',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _load,
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.black,
              ),
              child: const Text('ПОВТОРИТЬ'),
            ),
          ],
        ),
      ),
    );
  }
}
