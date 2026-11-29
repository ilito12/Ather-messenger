import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'chat_screen.dart';

class FindFriendsScreen extends StatefulWidget {
  const FindFriendsScreen({super.key});

  @override
  State<FindFriendsScreen> createState() => _FindFriendsScreenState();
}

class _FindFriendsScreenState extends State<FindFriendsScreen> {
  final _searchController = TextEditingController();
  List<Map<String, dynamic>> _searchResults = [];
  bool _isSearching = false;

  Future<void> _searchUsers(String query) async {
    if (query.trim().isEmpty) return;
    setState(() => _isSearching = true);

    try {
      final supabase = Supabase.instance.client;
      final response = await supabase
          .from('profiles')
          .select('id, username')
          .ilike('username', '%$query%')
          .limit(20);

      setState(() {
        _searchResults = List<Map<String, dynamic>>.from(response);
      });
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Ошибка поиска: $e')),
      );
    } finally {
      setState(() => _isSearching = false);
    }
  }

  Future<void> _startChatWithUser(String targetUserId, String targetUsername) async {
    final supabase = Supabase.instance.client;
    final currentUserId = supabase.auth.currentUser!.id;

    try {
      // 1. Проверяем, существует ли уже личный чат между этими пользователями
      final existingMemberships = await supabase
          .from('chat_members')
          .select('chat_id, chats!inner(type)')
          .eq('user_id', currentUserId)
          .eq('chats.type', 'direct');

      String? existingChatId;
      for (var item in existingMemberships) {
        final chatId = item['chat_id'];
        final coworker = await supabase
            .from('chat_members')
            .select('user_id')
            .eq('chat_id', chatId)
            .eq('user_id', targetUserId)
            .maybeSingle();

        if (coworker != null) {
          existingChatId = chatId;
          break;
        }
      }

      String chatId = existingChatId ?? '';

      // 2. Если чата нет, создаем новый в таблице chats
      if (existingChatId == null) {
        final chatResponse = await supabase.from('chats').insert({
          'type': 'direct',
          'title': targetUsername,
        }).select().single();

        chatId = chatResponse['id'];

        // Добавляем участников в chat_members
        await supabase.from('chat_members').insert([
          {'chat_id': chatId, 'user_id': currentUserId},
          {'chat_id': chatId, 'user_id': targetUserId},
        ]);
      }

      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => ChatScreen(
              chatId: chatId,
              chatTitle: targetUsername,
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('Ошибка создания чата: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Ошибка создания чата: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F0C20),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('Найти друзей', style: TextStyle(color: Colors.white)),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            TextField(
              controller: _searchController,
              style: const TextStyle(color: Colors.white),
              onChanged: _searchUsers,
              decoration: InputDecoration(
                hintText: 'Введи username...',
                hintStyle: const TextStyle(color: Colors.white38),
                prefixIcon: const Icon(Icons.search, color: Colors.cyanAccent),
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.08),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 20),
            _isSearching
                ? const CircularProgressIndicator(color: Colors.cyanAccent)
                : Expanded(
              child: ListView.builder(
                itemCount: _searchResults.length,
                itemBuilder: (context, index) {
                  final user = _searchResults[index];
                  return Card(
                    color: Colors.white.withValues(alpha: 0.05),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: Colors.cyanAccent,
                        child: Text(
                          (user['username'] ?? 'U')[0].toUpperCase(),
                          style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
                        ),
                      ),
                      title: Text(
                        user['username'] ?? 'Без имени',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.send, color: Colors.cyanAccent),
                        onPressed: () => _startChatWithUser(user['id'], user['username']),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}