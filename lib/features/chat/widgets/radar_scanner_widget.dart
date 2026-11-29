import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ather_messenger/theme/app_theme.dart';

class ReminderBottomSheet extends StatefulWidget {
  final String chatId;
  final String messageId;

  const ReminderBottomSheet({super.key, required this.chatId, required this.messageId});

  static void show(BuildContext context, {required String chatId, required String messageId}) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AtherColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (_) => ReminderBottomSheet(chatId: chatId, messageId: messageId),
    );
  }

  @override
  State<ReminderBottomSheet> createState() => _ReminderBottomSheetState();
}

class _ReminderBottomSheetState extends State<ReminderBottomSheet> {
  final TextEditingController _noteController = TextEditingController();
  int _selectedHours = 1;

  Future<void> _createReminder() async {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) return;

    final remindAt = DateTime.now().add(Duration(hours: _selectedHours));

    try {
      await Supabase.instance.client.from('reminders').insert({
        'user_id': user.id,
        'chat_id': widget.chatId,
        'message_id': widget.messageId,
        'remind_at': remindAt.toIso8601String(),
        'note': _noteController.text.trim(),
      });

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Напоминание успешно установлено! :)')),
        );
      }
    } catch (e) {
      debugPrint('SYS//: Ошибка создания напоминания: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('// СОЗДАТЬ НАПОМИНАНИЕ', style: TextStyle(color: AtherColors.primary, fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [1, 3, 12, 24].map((h) {
              final isSel = _selectedHours == h;
              return ChoiceChip(
                label: Text('Через $h ч'),
                selected: isSel,
                selectedColor: AtherColors.primary,
                labelStyle: TextStyle(color: isSel ? Colors.black : Colors.white, fontWeight: FontWeight.bold),
                onSelected: (_) => setState(() => _selectedHours = h),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _noteController,
            style: TextStyle(color: AtherColors.primary),
            decoration: const InputDecoration(
              hintText: 'Заметка к напоминанию...',
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _createReminder,
              child: const Text('СОХРАНИТЬ'),
            ),
          ),
        ],
      ),
    );
  }
}