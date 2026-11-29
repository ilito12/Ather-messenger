import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/services/chat_service.dart';
import 'package:ather_messenger/screens/chat_screen.dart';

class CreatePublicChatScreen extends StatefulWidget {
  const CreatePublicChatScreen({super.key});

  @override
  State<CreatePublicChatScreen> createState() =>
      _CreatePublicChatScreenState();
}

class _CreatePublicChatScreenState extends State<CreatePublicChatScreen> {
  final _titleCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();

  final _service = ChatService();

  String _type = 'group';
  bool _isPublic = true;
  bool _isSaving = false;

  Timer? _usernameDebounce;
  bool _checkingUsername = false;
  bool? _usernameAvailable;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _usernameCtrl.dispose();
    _descCtrl.dispose();
    _usernameDebounce?.cancel();
    super.dispose();
  }

  void _onUsernameChanged(String v) {
    _usernameDebounce?.cancel();
    final cleaned = v.trim().toLowerCase().replaceAll('@', '');
    if (cleaned.length < 4) {
      setState(() {
        _usernameAvailable = null;
        _checkingUsername = false;
      });
      return;
    }
    setState(() {
      _checkingUsername = true;
      _usernameAvailable = null;
    });

    _usernameDebounce = Timer(const Duration(milliseconds: 500), () async {
      final available = await _service.isChatUsernameAvailable(cleaned);
      if (!mounted) return;
      setState(() {
        _checkingUsername = false;
        _usernameAvailable = available;
      });
    });
  }

  Future<void> _create() async {
    // ✅ FIX: убрали неиспользуемую theme
    final title = _titleCtrl.text.trim();
    final username = _usernameCtrl.text.trim().toLowerCase().replaceAll('@', '');
    final description = _descCtrl.text.trim();

    if (title.length < 3) {
      _snack('Название — минимум 3 символа', Colors.orangeAccent);
      return;
    }
    if (!RegExp(r'^[a-zA-Z0-9_\.]{4,32}$').hasMatch(username)) {
      _snack('Username: 4–32 символа, только a-z, 0-9, _ и .',
          Colors.orangeAccent);
      return;
    }
    if (_usernameAvailable == false) {
      _snack('Username уже занят', Colors.orangeAccent);
      return;
    }

    setState(() => _isSaving = true);

    try {
      final chatId = await _service.createPublicChat(
        type: _type,
        title: title,
        username: username,
        description: description.isEmpty ? null : description,
        isPublic: _isPublic,
      );

      if (!mounted) return;

      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            chatId: chatId,
            chatTitle: title,
            chatType: _type,
          ),
        ),
      );
    } on ChatException catch (e) {
      if (mounted) _snack(e.message, Colors.redAccent);
    } on PostgrestException catch (e) {
      if (mounted) _snack(e.message, Colors.redAccent);
    } catch (e) {
      if (mounted) _snack('Ошибка: $e', Colors.redAccent);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _snack(String text, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text, style: const TextStyle(fontFamily: 'monospace')),
        backgroundColor: color,
      ),
    );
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
        elevation: 0,
        iconTheme: IconThemeData(color: primary),
        title: Text(
          '// НОВЫЙ ЧАТ',
          style: TextStyle(
            color: primary,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
            fontSize: 14,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _sectionLabel(primary, 'ТИП'),
          Row(
            children: [
              Expanded(
                child: _typeCard(
                  primary: primary,
                  surface: surface,
                  icon: Icons.groups,
                  title: 'Группа',
                  subtitle: 'Все могут писать',
                  selected: _type == 'group',
                  onTap: () => setState(() => _type = 'group'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _typeCard(
                  primary: primary,
                  surface: surface,
                  icon: Icons.campaign,
                  title: 'Канал',
                  subtitle: 'Пишут только админы',
                  selected: _type == 'channel',
                  onTap: () => setState(() => _type = 'channel'),
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),
          _sectionLabel(primary, 'ОСНОВНОЕ'),

          _cyberField(
            controller: _titleCtrl,
            label: 'НАЗВАНИЕ',
            hint: 'Например: Ather News',
            icon: Icons.title,
            primary: primary,
            maxLength: 60,
          ),
          const SizedBox(height: 14),

          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _cyberField(
                controller: _usernameCtrl,
                label: 'USERNAME',
                hint: 'ather_news',
                icon: Icons.alternate_email,
                primary: primary,
                prefixText: '@',
                maxLength: 32,
                onChanged: _onUsernameChanged,
              ),
              const SizedBox(height: 4),
              if (_checkingUsername)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                            strokeWidth: 1.5, color: primary),
                      ),
                      const SizedBox(width: 8),
                      Text('Проверка...',
                          style: TextStyle(
                              color: primary.withValues(alpha: 0.6),
                              fontSize: 11,
                              fontFamily: 'monospace')),
                    ],
                  ),
                )
              else if (_usernameAvailable == true)
                _hintRow('✓ Свободен', const Color(0xFF3EE68A))
              else if (_usernameAvailable == false)
                  _hintRow('✗ Занят', const Color(0xFFFF6B7A)),
            ],
          ),
          const SizedBox(height: 14),

          _cyberField(
            controller: _descCtrl,
            label: 'ОПИСАНИЕ',
            hint: 'О чём этот чат?',
            icon: Icons.description_outlined,
            primary: primary,
            maxLines: 3,
            maxLength: 200,
          ),

          const SizedBox(height: 20),
          _sectionLabel(primary, 'ПРИВАТНОСТЬ'),
          Container(
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: primary.withValues(alpha: 0.16)),
            ),
            child: SwitchListTile(
              contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              activeColor: primary,
              secondary: Icon(
                _isPublic ? Icons.public : Icons.lock_outline,
                color: primary,
              ),
              title: Text(
                _isPublic ? 'Публичный' : 'Приватный',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
              subtitle: Text(
                _isPublic
                    ? 'Видно в поиске, любой может войти'
                    : 'Доступ только по ссылке',
                style: const TextStyle(color: Colors.grey, fontSize: 11.5),
              ),
              value: _isPublic,
              onChanged: (v) => setState(() => _isPublic = v),
            ),
          ),

          const SizedBox(height: 32),

          ElevatedButton(
            onPressed: _isSaving ? null : _create,
            style: ElevatedButton.styleFrom(
              backgroundColor: primary,
              foregroundColor: Colors.black,
              disabledBackgroundColor: primary.withValues(alpha: 0.3),
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              elevation: 0,
            ),
            child: _isSaving
                ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: Colors.black),
            )
                : const Text(
              '> СОЗДАТЬ',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
                fontSize: 14,
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  Widget _typeCard({
    required Color primary,
    required Color surface,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? primary : primary.withValues(alpha: 0.16),
            width: selected ? 1.5 : 1,
          ),
          boxShadow: selected
              ? [
            BoxShadow(
              color: primary.withValues(alpha: 0.25),
              blurRadius: 14,
              spreadRadius: 0.5,
            ),
          ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: selected ? primary : primary.withValues(alpha: 0.6)),
            const SizedBox(height: 8),
            Text(title,
                style: TextStyle(
                  color: selected ? primary : Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  fontFamily: 'monospace',
                )),
            const SizedBox(height: 2),
            Text(subtitle,
                style: const TextStyle(color: Colors.grey, fontSize: 11)),
          ],
        ),
      ),
    );
  }

  Widget _sectionLabel(Color primary, String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8, top: 4),
      child: Text(
        '// $text',
        style: TextStyle(
          color: primary.withValues(alpha: 0.75),
          fontWeight: FontWeight.w700,
          fontSize: 11,
          letterSpacing: 1.3,
          fontFamily: 'monospace',
        ),
      ),
    );
  }

  Widget _cyberField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    required Color primary,
    String? prefixText,
    int maxLines = 1,
    int maxLength = 100,
    ValueChanged<String>? onChanged,
  }) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      maxLength: maxLength,
      onChanged: onChanged,
      inputFormatters: maxLines == 1
          ? [LengthLimitingTextInputFormatter(maxLength)]
          : null,
      style: const TextStyle(
        color: Colors.white,
        fontFamily: 'monospace',
        fontSize: 13.5,
      ),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(
          color: primary.withValues(alpha: 0.7),
          fontFamily: 'monospace',
          fontSize: 11,
          letterSpacing: 1,
        ),
        hintText: hint,
        hintStyle: TextStyle(
            color: Colors.white.withValues(alpha: 0.2),
            fontFamily: 'monospace',
            fontSize: 12),
        prefixIcon: Icon(icon, color: primary.withValues(alpha: 0.7), size: 18),
        prefixText: prefixText,
        prefixStyle: TextStyle(
          color: primary.withValues(alpha: 0.7),
          fontFamily: 'monospace',
          fontWeight: FontWeight.w600,
        ),
        counterStyle: TextStyle(
            color: primary.withValues(alpha: 0.4),
            fontSize: 9,
            fontFamily: 'monospace'),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: primary.withValues(alpha: 0.22)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: primary, width: 1.3),
        ),
        contentPadding:
        const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
    );
  }

  Widget _hintRow(String text, Color color) {
    return Padding(
      padding: const EdgeInsets.only(left: 8, top: 2),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontFamily: 'monospace',
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}