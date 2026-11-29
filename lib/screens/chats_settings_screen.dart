import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

class ChatsSettingsScreen extends StatelessWidget {
  const ChatsSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    return Scaffold(
      backgroundColor: theme.backgroundColor,
      appBar: AppBar(title: Text('// НАСТРОЙКИ ЧАТОВ', style: TextStyle(color: theme.primaryColor))),
      body: ListView(
        children: [
          SwitchListTile(
            title: const Text('Компактный режим', style: TextStyle(color: Colors.white)),
            value: theme.compactMode,
            activeColor: theme.primaryColor,
            onChanged: (val) => theme.setCompactMode(val),
          ),
        ],
      ),
    );
  }
}