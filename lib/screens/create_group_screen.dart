import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ather_messenger/theme/app_theme.dart';

class CreateChannelScreen extends StatefulWidget {
  const CreateChannelScreen({super.key});

  @override
  State<CreateChannelScreen> createState() => _CreateChannelScreenState();
}

class _CreateChannelScreenState extends State<CreateChannelScreen> {
  final SupabaseClient _supabase = Supabase.instance.client;

  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _descController = TextEditingController();

  String _selectedType = 'channel';
  bool _isPrivate = false;

  List<Map<String, dynamic>> _users = [];
  final List<String> _selectedUserIds = [];
  bool _isLoadingUsers = true;
  bool _isCreating = false;

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descController.dispose();
    super.dispose();
  }

  Future<void> _loadUsers() async {
    try {
      final currentUserId = _supabase.auth.currentUser?.id;
      final response = await _supabase
          .from('profiles')
          .select()
          .neq('id', currentUserId ?? '');

      if (mounted) {
        setState(() {
          _users = List<Map<String, dynamic>>.from(response);
          _isLoadingUsers = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoadingUsers = false);
    }
  }

  Future<void> _handleCreate() async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: const Text('Введите название'), backgroundColor: AtherColors.error),
      );
      return;
    }

    final currentUserId = _supabase.auth.currentUser?.id;
    if (currentUserId == null) return;

    setState(() => _isCreating = true);

    try {
      // 1. Создаем чат/канал в базе
      final chatResponse = await _supabase
          .from('chats')
          .insert({
        'type': _selectedType,
        'title': title,
        'description': _descController.text.trim(),
        'is_private': _isPrivate,
        'created_by': currentUserId,
      })
          .select()
          .single();

      final chatId = chatResponse['id'];

      // 2. Добавляем создателя в участники
      await _supabase.from('chat_members').insert({
        'chat_id': chatId,
        'user_id': currentUserId,
        'role': 'admin',
      });

      // 3. Добавляем выбранных участников, если есть
      if (_selectedUserIds.isNotEmpty) {
        final memberInserts = _selectedUserIds.map((uid) => {
          'chat_id': chatId,
          'user_id': uid,
          'role': 'member',
        }).toList();

        await _supabase.from('chat_members').insert(memberInserts);
      }

      // Открываем модалку настроек после успешного создания
      if (mounted) {
        await _showPostCreationSettingsModal(chatId, _selectedType == 'channel');
        if (mounted) {
          Navigator.pop(context, true);
        }
      }
    } catch (e) {
      debugPrint('SYS//: Error creating channel: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ошибка создания: $e'), backgroundColor: AtherColors.error),
        );
      }
    } finally {
      if (mounted) setState(() => _isCreating = false);
    }
  }

  Future<void> _showPostCreationSettingsModal(String chatId, bool isChannel) async {
    bool signMessages = false;
    bool enableComments = true;
    bool enableReactions = true;
    bool joinApproval = false;

    bool historyVisible = true;
    bool canSendMessages = true;
    bool canSendMedia = true;
    bool canPinMessages = false;
    bool canInviteUsers = true;
    int slowModeSeconds = 0;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AtherColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalContext, setModalState) {
            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(modalContext).size.height * 0.8,
              ),
              padding: const EdgeInsets.all(20),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      isChannel ? '⚙️ НАСТРОЙКА КАНАЛА' : '⚙️ НАСТРОЙКА ГРУППЫ',
                      style: TextStyle(
                        color: AtherColors.primary,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isChannel
                          ? 'Параметры публикаций и взаимодействия'
                          : 'Разрешения участников и приватность',
                      style: const TextStyle(color: Colors.white38, fontSize: 12),
                    ),
                    const Divider(color: Colors.white10, height: 24),

                    if (isChannel) ...[
                      SwitchListTile(
                        value: signMessages,
                        activeColor: AtherColors.primary,
                        title: const Text('Подписывать сообщения', style: TextStyle(color: Colors.white, fontSize: 14)),
                        subtitle: const Text('Показывать имя админа под постом', style: TextStyle(color: Colors.white38, fontSize: 11)),
                        onChanged: (val) => setModalState(() => signMessages = val),
                      ),
                      SwitchListTile(
                        value: enableComments,
                        activeColor: AtherColors.primary,
                        title: const Text('Комментарии', style: TextStyle(color: Colors.white, fontSize: 14)),
                        subtitle: const Text('Разрешить обсуждения под публикациями', style: TextStyle(color: Colors.white38, fontSize: 11)),
                        onChanged: (val) => setModalState(() => enableComments = val),
                      ),
                      SwitchListTile(
                        value: enableReactions,
                        activeColor: AtherColors.primary,
                        title: const Text('Реакции', style: TextStyle(color: Colors.white, fontSize: 14)),
                        subtitle: const Text('Быстрые эмодзи-реакции на посты', style: TextStyle(color: Colors.white38, fontSize: 11)),
                        onChanged: (val) => setModalState(() => enableReactions = val),
                      ),
                      if (_isPrivate)
                        SwitchListTile(
                          value: joinApproval,
                          activeColor: AtherColors.primary,
                          title: const Text('Заявки на вступление', style: TextStyle(color: Colors.white, fontSize: 14)),
                          subtitle: const Text('Администратор одобряет каждого подписчика', style: TextStyle(color: Colors.white38, fontSize: 11)),
                          onChanged: (val) => setModalState(() => joinApproval = val),
                        ),
                    ] else ...[
                      SwitchListTile(
                        value: historyVisible,
                        activeColor: AtherColors.primary,
                        title: const Text('История чата для новых участников', style: TextStyle(color: Colors.white, fontSize: 14)),
                        subtitle: Text(historyVisible ? 'Видна вся история' : 'Скрыта (видно только новые)', style: const TextStyle(color: Colors.white38, fontSize: 11)),
                        onChanged: (val) => setModalState(() => historyVisible = val),
                      ),
                      const SizedBox(height: 10),
                      const Text('РАЗРЕШЕНИЯ УЧАСТНИКОВ:', style: TextStyle(color: Colors.white54, fontSize: 12, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      CheckboxListTile(
                        value: canSendMessages,
                        activeColor: AtherColors.primary,
                        checkColor: Colors.black,
                        title: const Text('Отправка сообщений', style: TextStyle(color: Colors.white, fontSize: 13)),
                        onChanged: (val) => setModalState(() => canSendMessages = val ?? true),
                      ),
                      CheckboxListTile(
                        value: canSendMedia,
                        activeColor: AtherColors.primary,
                        checkColor: Colors.black,
                        title: const Text('Отправка медиафайлов и фото', style: TextStyle(color: Colors.white, fontSize: 13)),
                        onChanged: (val) => setModalState(() => canSendMedia = val ?? true),
                      ),
                      CheckboxListTile(
                        value: canPinMessages,
                        activeColor: AtherColors.primary,
                        checkColor: Colors.black,
                        title: const Text('Закрепление сообщений', style: TextStyle(color: Colors.white, fontSize: 13)),
                        onChanged: (val) => setModalState(() => canPinMessages = val ?? false),
                      ),
                      CheckboxListTile(
                        value: canInviteUsers,
                        activeColor: AtherColors.primary,
                        checkColor: Colors.black,
                        title: const Text('Добавление участников', style: TextStyle(color: Colors.white, fontSize: 13)),
                        onChanged: (val) => setModalState(() => canInviteUsers = val ?? true),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Медленный режим:', style: TextStyle(color: Colors.white, fontSize: 13)),
                          DropdownButton<int>(
                            value: slowModeSeconds,
                            dropdownColor: AtherColors.surface,
                            style: TextStyle(color: AtherColors.primary),
                            items: const [
                              DropdownMenuItem(value: 0, child: Text('Выкл')),
                              DropdownMenuItem(value: 10, child: Text('10 сек')),
                              DropdownMenuItem(value: 30, child: Text('30 сек')),
                              DropdownMenuItem(value: 60, child: Text('1 мин')),
                              DropdownMenuItem(value: 300, child: Text('5 мин')),
                            ],
                            onChanged: (val) => setModalState(() => slowModeSeconds = val ?? 0),
                          ),
                        ],
                      ),
                    ],

                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AtherColors.primary,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: () async {
                          try {
                            final settingsMap = isChannel
                                ? {
                              'sign_messages': signMessages,
                              'enable_comments': enableComments,
                              'enable_reactions': enableReactions,
                              'join_approval': joinApproval,
                            }
                                : {
                              'history_visible': historyVisible,
                              'can_send_messages': canSendMessages,
                              'can_send_media': canSendMedia,
                              'can_pin_messages': canPinMessages,
                              'can_invite_users': canInviteUsers,
                              'slow_mode_seconds': slowModeSeconds,
                            };

                            await _supabase.from('chats').update({
                              'settings': settingsMap,
                            }).eq('id', chatId);
                          } catch (e) {
                            debugPrint('SYS//: Save settings error: $e');
                          }

                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                          }
                        },
                        child: const Text('СОХРАНИТЬ И ОПУБЛИКОВАТЬ', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AtherColors.background,
      appBar: AppBar(
        backgroundColor: AtherColors.surface,
        title: Text(_selectedType == 'channel' ? 'Новый Канал' : 'Новая Группа',
            style: TextStyle(color: AtherColors.primary)),
        iconTheme: IconThemeData(color: AtherColors.primary),
        actions: [
          IconButton(
            icon: _isCreating
                ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: AtherColors.primary))
                : const Icon(Icons.check),
            onPressed: _isCreating ? null : _handleCreate,
          )
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: ChoiceChip(
                    label: const Center(child: Text('Канал')),
                    selected: _selectedType == 'channel',
                    selectedColor: AtherColors.primary,
                    backgroundColor: AtherColors.surface,
                    labelStyle: TextStyle(color: _selectedType == 'channel' ? AtherColors.background : AtherColors.textMain),
                    onSelected: (val) => setState(() => _selectedType = 'channel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ChoiceChip(
                    label: const Center(child: Text('Группа')),
                    selected: _selectedType == 'group',
                    selectedColor: AtherColors.primary,
                    backgroundColor: AtherColors.surface,
                    labelStyle: TextStyle(color: _selectedType == 'group' ? AtherColors.background : AtherColors.textMain),
                    onSelected: (val) => setState(() => _selectedType = 'group'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            TextField(
              controller: _titleController,
              style: TextStyle(color: AtherColors.primary),
              decoration: InputDecoration(
                labelText: _selectedType == 'channel' ? 'Название канала' : 'Название группы',
                labelStyle: TextStyle(color: AtherColors.textSecondary),
                enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: AtherColors.primary.withValues(alpha: 0.3))),
                focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AtherColors.primary)),
              ),
            ),
            const SizedBox(height: 12),

            TextField(
              controller: _descController,
              style: TextStyle(color: AtherColors.primary),
              maxLines: 2,
              decoration: InputDecoration(
                labelText: 'Описание (необязательно)',
                labelStyle: TextStyle(color: AtherColors.textSecondary),
                enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: AtherColors.primary.withValues(alpha: 0.3))),
                focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AtherColors.primary)),
              ),
            ),
            const SizedBox(height: 12),

            SwitchListTile(
              title: Text('Приватный доступ', style: TextStyle(color: AtherColors.textMain)),
              subtitle: Text(
                _isPrivate ? 'Вход только по инвайт-ссылке' : 'Доступен всем через общий поиск',
                style: const TextStyle(color: Colors.white38, fontSize: 12),
              ),
              value: _isPrivate,
              activeColor: AtherColors.primary,
              onChanged: (val) => setState(() => _isPrivate = val),
            ),
            const Divider(color: Colors.white10, height: 30),

            Text(
              'Пригласить участников (${_selectedUserIds.length}):',
              style: TextStyle(color: AtherColors.primary, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),

            _isLoadingUsers
                ? Center(child: CircularProgressIndicator(color: AtherColors.primary))
                : ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _users.length,
              itemBuilder: (context, idx) {
                final u = _users[idx];
                final uid = u['id'];
                final name = u['username'] ?? u['full_name'] ?? 'Пользователь';
                final isSelected = _selectedUserIds.contains(uid);

                return CheckboxListTile(
                  value: isSelected,
                  activeColor: AtherColors.primary,
                  checkColor: AtherColors.background,
                  title: Text(name, style: TextStyle(color: AtherColors.textMain)),
                  onChanged: (bool? val) {
                    setState(() {
                      if (val == true) {
                        _selectedUserIds.add(uid);
                      } else {
                        _selectedUserIds.remove(uid);
                      }
                    });
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}