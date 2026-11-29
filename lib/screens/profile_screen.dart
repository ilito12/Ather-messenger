import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ather_messenger/services/profile_service.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/screens/qr_profile_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _supabase = Supabase.instance.client;
  final _picker = ImagePicker();

  bool _isLoading = true;
  bool _isSaving = false;

  Map<String, dynamic>? _profile;
  final _nameCtrl = TextEditingController();
  final _bioCtrl = TextEditingController();
  final _websiteCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _bioCtrl.dispose();
    _websiteCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final uid = _supabase.auth.currentUser?.id;
      if (uid == null) return;
      final res = await _supabase
          .from('profiles')
          .select()
          .eq('id', uid)
          .maybeSingle();
      if (res == null) return;
      if (!mounted) return;
      setState(() {
        _profile = Map<String, dynamic>.from(res);
        _nameCtrl.text = _profile!['full_name']?.toString() ?? '';
        _bioCtrl.text = _profile!['bio']?.toString() ?? '';
        _websiteCtrl.text = _profile!['website']?.toString() ?? '';
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('SYS// PROFILE: load error: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _changeAvatar() async {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return;

    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 90,
    );
    if (picked == null) return;

    setState(() => _isSaving = true);
    try {
      final avatarUrl = await ProfileService().uploadAvatar(File(picked.path));
      if (avatarUrl == null || avatarUrl.isEmpty) {
        throw Exception('Не удалось загрузить аватар');
      }

      await _supabase.from('profiles').update({
        'avatar_url': avatarUrl,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', uid);

      if (mounted) {
        setState(() => _profile!['avatar_url'] = avatarUrl);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Аватар обновлён :)')),
        );
      }
    } catch (e) {
      debugPrint('SYS// PROFILE: avatar error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Ошибка: $e'),
            backgroundColor: theme.primaryColor,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _save() async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return;

    setState(() => _isSaving = true);
    try {
      final patch = <String, dynamic>{
        'full_name': _nameCtrl.text.trim(),
        'bio': _bioCtrl.text.trim(),
        'website': _websiteCtrl.text.trim(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

      await _supabase.from('profiles').update(patch).eq('id', uid);

      if (mounted) {
        setState(() {
          _profile!['full_name'] = patch['full_name'];
          _profile!['bio'] = patch['bio'];
          _profile!['website'] = patch['website'];
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Профиль сохранён :)')),
        );
      }
    } catch (e) {
      debugPrint('SYS// PROFILE: save error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Ошибка: $e'),
              backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _copy(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label скопировано',
            style: const TextStyle(fontFamily: 'monospace')),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;
    final bg = theme.backgroundColor;

    if (_isLoading) {
      return Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
            backgroundColor: surface,
            iconTheme: IconThemeData(color: primary)),
        body: Center(child: CircularProgressIndicator(color: primary)),
      );
    }

    final p = _profile ?? {};
    final avatar = p['avatar_url']?.toString();
    final username = p['username']?.toString() ?? '';
    final userNumber = p['user_number'] as int?;
    final isPremium = p['is_premium'] == true;
    final isVerified = p['is_verified'] == true;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: surface,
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
          if (_isSaving)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: primary),
                ),
              ),
            )
          else
            IconButton(
              icon: Icon(Icons.check, color: primary),
              tooltip: 'Сохранить',
              onPressed: _save,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ═════════ AVATAR ═════════
          Center(
            child: Stack(
              children: [
                CircleAvatar(
                  radius: 56,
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
                        fontSize: 36,
                        fontWeight: FontWeight.w700),
                  )
                      : null,
                ),
                if (isPremium)
                  Positioned(
                    right: 0,
                    top: 0,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.black,
                        shape: BoxShape.circle,
                        border: Border.all(color: primary, width: 1.5),
                      ),
                      child: Icon(Icons.workspace_premium,
                          color: primary, size: 16),
                    ),
                  ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: GestureDetector(
                    onTap: _changeAvatar,
                    child: Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: primary,
                        shape: BoxShape.circle,
                        border: Border.all(color: bg, width: 2),
                      ),
                      child: Icon(Icons.camera_alt, size: 16, color: bg),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // ═════════ USERNAME ═════════
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  '@$username',
                  style: TextStyle(
                    color: primary,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    fontFamily: 'monospace',
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              if (isVerified) Icon(Icons.verified, color: primary, size: 20),
              const SizedBox(width: 6),
              IconButton(
                icon: Icon(Icons.copy,
                    color: primary.withValues(alpha: 0.7), size: 16),
                onPressed: () => _copy('@$username', 'Юзернейм'),
              ),
            ],
          ),

          // ═════════ USER NUMBER ═════════
          if (userNumber != null)
            Center(
              child: GestureDetector(
                onTap: () => _copy('#$userNumber', 'Номер'),
                child: Container(
                  margin: const EdgeInsets.only(top: 4),
                  padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: primary.withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    '#$userNumber',
                    style: TextStyle(
                      color: primary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ),
            ),

          const SizedBox(height: 24),

          // ═════════ ПОЛЯ ═════════
          _label('ИМЯ', primary),
          _field(
            controller: _nameCtrl,
            hint: 'Как вас называть',
            icon: Icons.badge_outlined,
            primary: primary,
            bg: bg,
          ),
          const SizedBox(height: 14),

          _label('О СЕБЕ', primary),
          _field(
            controller: _bioCtrl,
            hint: 'Пара слов о вас',
            icon: Icons.notes,
            primary: primary,
            bg: bg,
            maxLines: 3,
          ),
          const SizedBox(height: 14),

          _label('САЙТ / ССЫЛКА', primary),
          _field(
            controller: _websiteCtrl,
            hint: 'https://example.com',
            icon: Icons.link,
            primary: primary,
            bg: bg,
          ),

          const SizedBox(height: 24),

          // ═════════ ДЕЙСТВИЯ ═════════
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: primary,
              foregroundColor: Colors.black,
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            icon: const Icon(Icons.qr_code_2, size: 20),
            label: const Text(
              'QR-КОД ПРОФИЛЯ',
              style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 1),
            ),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => QrProfileScreen(
                    username: username,
                    userNumber: userNumber,
                    avatarUrl: avatar,
                    isPremium: isPremium,
                    isVerified: isVerified,
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: primary,
              side: BorderSide(color: primary.withValues(alpha: 0.4)),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            icon: const Icon(Icons.share, size: 20),
            label: const Text(
              'ПОДЕЛИТЬСЯ ПРОФИЛЕМ',
              style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 1),
            ),
            onPressed: () {
              final link =
                  'https://ilito12.github.io/ather-landing/u/$username';
              _copy(link, 'Ссылка');
            },
          ),
          const SizedBox(height: 30),
        ],
      ),
    );
  }

  Widget _label(String text, Color primary) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 6),
      child: Text(
        '// $text',
        style: TextStyle(
          color: primary.withValues(alpha: 0.75),
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
          fontFamily: 'monospace',
        ),
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    required Color primary,
    required Color bg,
    int maxLines = 1,
  }) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      style: const TextStyle(color: Colors.white, fontSize: 13.5),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle:
        TextStyle(color: Colors.white.withValues(alpha: 0.25), fontSize: 12.5),
        prefixIcon: Icon(icon, color: primary.withValues(alpha: 0.7), size: 18),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: primary.withValues(alpha: 0.22)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: primary),
        ),
        contentPadding:
        const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        filled: true,
        fillColor: bg,
      ),
    );
  }
}