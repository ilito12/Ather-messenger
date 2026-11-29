import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SearchContactsScreen extends StatefulWidget {
  const SearchContactsScreen({super.key});

  @override
  State<SearchContactsScreen> createState() => _SearchContactsScreenState();
}

class _SearchContactsScreenState extends State<SearchContactsScreen> {
  final TextEditingController _searchController = TextEditingController();
  List<Map<String, dynamic>> _searchResults = [];
  bool _isLoading = false;

  /// Функция очистки строки от всего, кроме цифр
  String _cleanPhoneNumber(String input) {
    return input.replaceAll(RegExp(r'\D'), '');
  }

  Future<void> _searchUsers(String query) async {
    if (query.trim().isEmpty) {
      setState(() => _searchResults = []);
      return;
    }

    setState(() => _isLoading = true);

    try {
      final supabase = Supabase.instance.client;

      // Очищаем вводимый текст от скобок, дефисов и пробелов
      final cleanedQuery = _cleanPhoneNumber(query);

      // Ищем либо по username (поиск по подстроке), либо по очищенному номеру телефона
      final response = await supabase
          .from('profiles')
          .select()
          .or('username.ilike.%$query%,phone_number.ilike.%$cleanedQuery%');

      setState(() {
        _searchResults = List<Map<String, dynamic>>.from(response);
      });
    } catch (e) {
      debugPrint('Ошибка поиска: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Ошибка поиска: $e'), backgroundColor: Colors.red),
      );
    } finally {
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF050A05),
      appBar: AppBar(
        backgroundColor: const Color(0xFF050A05),
        title: const Text('Поиск контактов', style: TextStyle(color: Color(0xFF00FF66))),
        iconTheme: const IconThemeData(color: Color(0xFF00FF66)),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            TextField(
              controller: _searchController,
              onChanged: _searchUsers,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'Введите имя пользователя или номер...',
                hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.4)),
                filled: true,
                fillColor: const Color(0xFF0D1A0D),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                prefixIcon: const Icon(Icons.search, color: Color(0xFF00FF66)),
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator(color: Color(0xFF00FF66)))
                  : _searchResults.isEmpty
                  ? Center(
                child: Text(
                  '// пусто. начните ввод для поиска',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.4)),
                ),
              )
                  : ListView.builder(
                itemCount: _searchResults.length,
                itemBuilder: (context, index) {
                  final user = _searchResults[index];
                  return ListTile(
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(24), // Скругленная аватарка
                      child: Container(
                        width: 48,
                        height: 48,
                        color: const Color(0xFF0D1A0D),
                        child: user['avatar_url'] != null
                            ? Image.network(user['avatar_url'], fit: BoxFit.cover)
                            : const Icon(Icons.person, color: Color(0xFF00FF66)),
                      ),
                    ),
                    title: Text(
                      user['username'] ?? 'Без имени',
                      style: const TextStyle(color: Colors.white),
                    ),
                    subtitle: Text(
                      user['phone_number'] ?? 'Номер не указан',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.5)),
                    ),
                    onTap: () {
                      // Логика открытия чата с выбранным пользователем
                    },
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