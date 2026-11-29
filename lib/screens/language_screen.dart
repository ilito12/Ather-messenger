import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

class LanguageScreen extends StatelessWidget {
  const LanguageScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    return Scaffold(
      backgroundColor: theme.backgroundColor,
      appBar: AppBar(title: Text('// ЯЗЫК / LANGUAGE', style: TextStyle(color: theme.primaryColor))),
      body: ListView(
        children: const [
          ListTile(title: Text('Русский', style: TextStyle(color: Colors.white)), trailing: Icon(Icons.check, color: Colors.green)),
          ListTile(title: Text('English', style: TextStyle(color: Colors.white))),
        ],
      ),
    );
  }
}