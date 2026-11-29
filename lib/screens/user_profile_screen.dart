import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/services/profile_service.dart';
import 'package:ather_messenger/widgets/premium_badge.dart';
import 'package:ather_messenger/screens/qr_profile_screen.dart';

class UserProfileScreen extends StatefulWidget {
  final String chatId;
  final String? recipientId;
  final String chatTitle;
  final String? avatarUrl;

  const UserProfileScreen({
    super.key,
    required this.chatId,
    this.recipientId,
    required this.chatTitle,
    this.avatarUrl,
  });

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  final _service = ProfileService();
  bool _loading = true;
  Map<String, dynamic>? _profile;
  String? _resolvedRecipientId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final me = Supabase.instance.client.auth.currentUser?.id;
    String? peerId = widget.recipientId;

    if ((peerId == null || peerId.isEmpty) && me != null) {
      try {
        final memberRes = await Supabase.instance.client
            .from('chat_members')
            .select('user_id')
            .eq('chat_id', widget.chatId)
            .neq('user_id', me)
            .limit(1)
            .maybeSingle();
        peerId = memberRes?['user_id']?.toString();
      } catch (e) {
        debugPrint('SYS// UPROF: fallback peer error: $e');
      }
    }

    _resolvedRecipientId = peerId;

    if (peerId == null || peerId.isEmpty) {
      setState(() => _loading = false);
      return;
    }

    final p = await _service.getProfileFull(peerId);
    if (!mounted) return;
    setState(() {
      _profile = p;
      _loading = false;
    });
  }

  void _openUrl(String url) async {
    var u = url.trim();
    if (!u.startsWith('http://') && !u.startsWith('https://')) {
      u = 'https://$u';
    }
    final uri = Uri.parse(u);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;
    final bg = theme.backgroundColor;

    if (_loading) {
      return Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: surface,
          iconTheme: IconThemeData(color: primary),
          title: Text('// ПРОФИЛЬ',
              style: TextStyle(
                  color: primary,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700)),
        ),
        body: Center(child: CircularProgressIndicator(color: primary)),
      );
    }

    final p = _profile ?? {};
    final username = (p['username'] ?? '').toString();
    final fullName =
    (p['full_name'] ?? widget.chatTitle).toString();
    final bio = (p['bio'] ?? '').toString();
    final website = (p['website'] ?? '').toString();
    final avatar = (p['avatar_url'] ?? widget.avatarUrl ?? '').toString();
    final userNumber = p['user_number'];
    final isPremium = p['is_premium'] == true;
    final isVerified = p['is_verified'] == true;
    final isPinned = p['pinned_username'] == true;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: surface,
        elevation: 0,
        iconTheme: IconThemeData(color: primary),
        title: Text(
          '// ПРОФИЛЬ',
          style: TextStyle(
            color: primary,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
            fontSize: 14,
          ),
        ),
        actions: [
          if (username.isNotEmpty)
            IconButton(
              tooltip: 'QR-код',
              icon: Icon(Icons.qr_code_2, color: primary),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => QrProfileScreen(
                    username: username,
                    fullName: fullName,
                    avatarUrl: avatar,
                    userId: _resolvedRecipientId ?? '',
                  ),
                ),
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isPremium
                      ? const Color(0xFFFFC560)
                      : primary.withValues(alpha: 0.5),
                  width: 2.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: (isPremium
                        ? const Color(0xFFFFC560)
                        : primary)
                        .withValues(alpha: 0.25),
                    blurRadius: 20,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: CircleAvatar(
                radius: 52,
                backgroundColor: surface,
                backgroundImage: avatar.isNotEmpty
                    ? CachedNetworkImageProvider(avatar)
                    : null,
                child: avatar.isEmpty
                    ? Icon(Icons.person, color: primary, size: 44)
                    : null,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    fullName.isNotEmpty ? fullName : '@$username',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w700),
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (isPremium) ...[
                  const SizedBox(width: 6),
                  const PremiumBadge(size: 16),
                ],
                if (isVerified) ...[
                  const SizedBox(width: 4),
                  VerifiedBadge(size: 16, color: primary),
                ],
              ],
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (username.isNotEmpty)
                    Text(
                      '@$username',
                      style: TextStyle(
                        color: primary.withValues(alpha: 0.8),
                        fontSize: 13,
                        fontFamily: 'monospace',
                      ),
                    ),
                  if (isPinned)
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Icon(Icons.push_pin,
                          size: 12, color: primary.withValues(alpha: 0.7)),
                    ),
                ],
              ),
            ),
          ),
          if (userNumber != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: primary.withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    '#$userNumber',
                    style: TextStyle(
                      color: primary,
                      fontSize: 12,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                    ),
                  ),
                ),
              ),
            ),

          const SizedBox(height: 20),

          if (bio.isNotEmpty)
            _card(
              surface: surface,
              primary: primary,
              icon: Icons.info_outline,
              title: 'О СЕБЕ',
              body: bio,
            ),
          if (website.isNotEmpty) ...[
            const SizedBox(height: 10),
            _linkCard(surface, primary, website, () => _openUrl(website)),
          ],
          if (bio.isEmpty && website.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text('// НЕТ ОПИСАНИЯ',
                    style: TextStyle(
                      color: primary.withValues(alpha: 0.4),
                      fontSize: 11,
                      fontFamily: 'monospace',
                    )),
              ),
            ),
        ],
      ),
    );
  }

  Widget _card({
    required Color surface,
    required Color primary,
    required IconData icon,
    required String title,
    required String body,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: primary.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: primary, size: 16),
              const SizedBox(width: 6),
              Text(
                '// $title',
                style: TextStyle(
                  color: primary,
                  fontSize: 11,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(body,
              style: const TextStyle(
                  color: Colors.white70, fontSize: 13, height: 1.5)),
        ],
      ),
    );
  }

  Widget _linkCard(
      Color surface, Color primary, String link, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: primary.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            Icon(Icons.link, color: primary, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                link,
                style: TextStyle(
                  color: primary.withValues(alpha: 0.9),
                  fontSize: 13,
                  fontFamily: 'monospace',
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Icon(Icons.open_in_new,
                color: primary.withValues(alpha: 0.6), size: 16),
          ],
        ),
      ),
    );
  }
}