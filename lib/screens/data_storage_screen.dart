import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

class DataStorageScreen extends StatelessWidget {
  const DataStorageScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    return Scaffold(
      backgroundColor: theme.backgroundColor,
      appBar: AppBar(title: Text('// ДАННЫЕ И ПАМЯТЬ', style: TextStyle(color: theme.primaryColor))),
      body: ListView(
        children: [
          ListTile(
            title: const Text('Очистить кэш медиа', style: TextStyle(color: Colors.white)),
            onTap: () {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Кэш успешно очищен')));
            },
          ),
        ],
      ),
    );
  }
}