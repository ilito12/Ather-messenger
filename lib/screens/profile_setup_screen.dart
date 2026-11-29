import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/screens/dialogs_screen.dart';
import 'package:ather_messenger/screens/auth_screen.dart';

class ProfileSetupScreen extends StatefulWidget {
  const ProfileSetupScreen({super.key});

  @override
  State<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends State<ProfileSetupScreen> {
  bool _isRussian = false;
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _phoneController = TextEditingController();
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final user = Supabase.instance.client.auth.currentUser;
      if (user == null) _redirectToAuth();
    });
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  void _redirectToAuth() {
    if (!mounted) return;
    _showSnackBar(
      _isRussian
          ? 'Сессия истекла. Войдите заново'
          : 'Session expired. Please sign in again',
      isError: true,
    );
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const AuthScreen()),
          (route) => false,
    );
  }

  Future<String?> _getFcmToken() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return null;
    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(alert: true, badge: true, sound: true);
      return await messaging.getToken();
    } catch (e) {
      debugPrint('FCM Token error: $e');
      return null;
    }
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;

    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) {
      _redirectToAuth();
      return;
    }

    setState(() => _isLoading = true);

    try {
      final rawInput = _usernameController.text.trim();
      final cleanUsername = rawInput.replaceAll('@', '').toLowerCase();
      final phone = _phoneController.text.trim().replaceAll(RegExp(r'\D'), '');
      final fcmToken = await _getFcmToken();

      await client.from('profiles').upsert({
        'id': user.id,
        'username': cleanUsername,
        'phone': phone,
        'phone_number': phone,
        if (fcmToken != null) 'fcm_token': fcmToken,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).timeout(
        const Duration(seconds: 10),
        onTimeout: () => throw TimeoutException(_isRussian
            ? 'Таймаут сохранения профиля'
            : 'Profile save timeout'),
      );

      if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const DialogsScreen()),
        );
      }
    } on AuthException catch (e) {
      debugPrint('Auth error: ${e.message}');
      _redirectToAuth();
    } on PostgrestException catch (e) {
      String msg = e.message;
      if (e.code == '23505') {
        msg = _isRussian
            ? 'Этот юзернейм или номер уже занят'
            : 'This username or phone is already taken';
      } else if (e.code == '23514') {
        final d = e.details?.toString();
        msg = (d != null && d.isNotEmpty) ? '${e.message}: $d' : e.message;
      }
      _showSnackBar(msg, isError: true);
    } on TimeoutException catch (e) {
      _showSnackBar(e.message ?? 'Timeout', isError: true);
    } on SocketException {
      _showSnackBar(
          _isRussian ? 'Отсутствует подключение к сети' : 'No internet connection',
          isError: true);
    } catch (e) {
      _showSnackBar(e.toString().replaceAll('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showSnackBar(String text, {bool isError = false}) {
    if (!mounted) return;
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: isError ? Colors.redAccent : theme.primaryColor,
      ),
    );
  }

  Future<void> _signOut() async {
    try {
      await Supabase.instance.client.auth.signOut();
    } catch (e) {
      debugPrint('Sign out error: $e');
    } finally {
      _redirectToAuth();
    }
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
        title: Text(
          _isRussian ? '// НАСТРОЙКА ПРОФИЛЯ' : '// PROFILE SETUP',
          style: TextStyle(
            color: primary,
            fontSize: 16,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.2,
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(_isRussian ? Icons.language : Icons.translate,
                color: primary),
            tooltip: _isRussian ? 'Switch to English' : 'Переключить на русский',
            onPressed: () => setState(() => _isRussian = !_isRussian),
          ),
          IconButton(
            icon: const Icon(Icons.logout, color: Colors.redAccent),
            tooltip: _isRussian ? 'Выйти' : 'Sign out',
            onPressed: _signOut,
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 420),
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: primary.withValues(alpha: 0.5), width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: primary.withValues(alpha: 0.15),
                  blurRadius: 12,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _isRussian
                        ? 'Заполните обязательные данные для завершения регистрации'
                        : 'Complete required details to finish registration',
                    style: const TextStyle(
                        color: Colors.grey, fontSize: 13, height: 1.4),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 28),
                  TextFormField(
                    controller: _usernameController,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w500),
                    decoration: InputDecoration(
                      labelText: _isRussian
                          ? 'Юзернейм (обязательно с @) *'
                          : 'Username (must start with @) *',
                      labelStyle: TextStyle(
                          color: primary.withValues(alpha: 0.8), fontSize: 13),
                      hintText: '@username',
                      hintStyle: TextStyle(color: Colors.grey.withValues(alpha: 0.4)),
                      filled: true,
                      fillColor: bg,
                      enabledBorder: OutlineInputBorder(
                        borderSide: BorderSide(
                            color: primary.withValues(alpha: 0.4), width: 1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderSide: BorderSide(color: primary, width: 2),
                        borderRadius:
                        const BorderRadius.all(Radius.circular(8)),
                      ),
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return _isRussian ? 'Введите юзернейм' : 'Enter username';
                      }
                      final clean = value.trim();
                      if (!clean.startsWith('@')) {
                        return _isRussian
                            ? 'Юзернейм должен начинаться с @'
                            : 'Username must start with @';
                      }
                      final withoutAt = clean.substring(1);
                      if (withoutAt.length < 3) {
                        return _isRussian
                            ? 'Минимум 3 символа после @'
                            : 'Min 3 chars after @';
                      }
                      if (!RegExp(r'^[a-zA-Z0-9_]+$').hasMatch(withoutAt)) {
                        return _isRussian
                            ? 'Только латинские буквы, цифры и _'
                            : 'Only letters, numbers and _';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 20),
                  TextFormField(
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w500),
                    decoration: InputDecoration(
                      labelText: _isRussian
                          ? 'Номер телефона (с 7 или 8) *'
                          : 'Phone number (starts with 7 or 8) *',
                      labelStyle: TextStyle(
                          color: primary.withValues(alpha: 0.8), fontSize: 13),
                      hintText: '79991234567',
                      hintStyle: TextStyle(color: Colors.grey.withValues(alpha: 0.4)),
                      filled: true,
                      fillColor: bg,
                      enabledBorder: OutlineInputBorder(
                        borderSide: BorderSide(
                            color: primary.withValues(alpha: 0.4), width: 1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderSide: BorderSide(color: primary, width: 2),
                        borderRadius:
                        const BorderRadius.all(Radius.circular(8)),
                      ),
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return _isRussian
                            ? 'Введите номер телефона'
                            : 'Enter phone number';
                      }
                      final clean = value.trim().replaceAll(RegExp(r'\D'), '');
                      if (!clean.startsWith('7') && !clean.startsWith('8')) {
                        return _isRussian
                            ? 'Номер должен начинаться строго с 7 или 8'
                            : 'Phone must start with 7 or 8';
                      }
                      if (clean.length < 10) {
                        return _isRussian
                            ? 'Введите корректный номер телефона'
                            : 'Enter valid phone number';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 32),
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: [
                        BoxShadow(
                          color: primary.withValues(alpha: 0.4),
                          offset: const Offset(0, 4),
                          blurRadius: 0,
                        ),
                      ],
                    ),
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primary,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        elevation: 0,
                      ),
                      onPressed: _isLoading ? null : _saveProfile,
                      child: _isLoading
                          ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.black),
                      )
                          : Text(
                        _isRussian
                            ? 'СОХРАНИТЬ И ПРОДОЛЖИТЬ'
                            : 'SAVE & CONTINUE',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          letterSpacing: 1.1,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}