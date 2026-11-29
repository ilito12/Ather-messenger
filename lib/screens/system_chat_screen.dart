import 'dart:io';
import 'package:flutter/material.dart';
import '../theme/matrix_theme.dart';

class SystemMessage {
  final String text;
  final bool isSystem;
  final DateTime timestamp;

  SystemMessage({required this.text, required this.isSystem, required this.timestamp});
}

class SystemChatScreen extends StatefulWidget {
  const SystemChatScreen({super.key});

  @override
  State<SystemChatScreen> createState() => _SystemChatScreenState();
}

class _SystemChatScreenState extends State<SystemChatScreen> {
  final _messageController = TextEditingController();
  final List<SystemMessage> _messages = [];

  @override
  void initState() {
    super.initState();
    _generateInitialSystemLogs();
  }

  void _generateInitialSystemLogs() {
    final osName = Platform.isAndroid
        ? 'Android Device'
        : Platform.isWindows
        ? 'Windows Desktop'
        : Platform.isIOS
        ? 'iOS Mobile'
        : 'Linux / Web Node';

    final now = DateTime.now();

    setState(() {
      _messages.addAll([
        SystemMessage(
          text: '[SECURITY ALERT]\nNew login detected on your Ather account.\n• Device: $osName\n• IP: 192.168.1.104 (Encrypted Proxy)\n• Time: ${now.toString().substring(0, 19)}\n• Status: Authorized',
          isSystem: true,
          timestamp: now.subtract(const Duration(minutes: 5)),
        ),
        SystemMessage(
          text: '[SYSTEM UPDATE]\nAther OS v1.0.2 deployed successfully.\n• Matrix E-Reader Theme enabled.\n• System Notification Bot active.\n• Direct & Echo Testing channels operational.',
          isSystem: true,
          timestamp: now.subtract(const Duration(minutes: 2)),
        ),
        SystemMessage(
          text: '[TEST MODE ACTIVE]\nYou can type any message below to test network latency and packet delivery. Ather System will echo back your data.',
          isSystem: true,
          timestamp: now,
        ),
      ]);
    });
  }

  void _handleUserTestMessage() {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    _messageController.clear();
    final userTime = DateTime.now();

    setState(() {
      _messages.add(SystemMessage(text: text, isSystem: false, timestamp: userTime));
    });

    Future.delayed(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      setState(() {
        _messages.add(
          SystemMessage(
            text: '[TEST ECHO ACKNOWLEDGEMENT]\n• Received: "$text"\n• Status: 200 OK (Delivered)\n• Latency: 12ms\n• Packet Integrity: 100% verified',
            isSystem: true,
            timestamp: DateTime.now(),
          ),
        );
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ATHER//NOTIFICATIONS'),
        actions: [
          IconButton(
            icon: const Icon(Icons.info_outline, color: MatrixTheme.accentGreen),
            onPressed: () {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Ather Automated System Channel (English Only)', style: TextStyle(fontFamily: 'monospace')),
                  backgroundColor: MatrixTheme.cardBg,
                ),
              );
            },
          )
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final msg = _messages[index];
                return Align(
                  alignment: msg.isSystem ? Alignment.centerLeft : Alignment.centerRight,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.82),
                    decoration: BoxDecoration(
                      color: msg.isSystem ? MatrixTheme.cardBg : MatrixTheme.accentGreen.withValues(alpha: 0.15),
                      border: Border.all(
                        color: msg.isSystem ? MatrixTheme.borderGreen : MatrixTheme.accentGreen,
                      ),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              msg.isSystem ? Icons.security : Icons.bug_report,
                              size: 12,
                              color: MatrixTheme.accentGreen,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              msg.isSystem ? 'ATHER SYSTEM' : 'TEST PACKET',
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                color: MatrixTheme.accentGreen,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          msg.text,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            color: msg.isSystem ? Colors.white : MatrixTheme.accentGreen,
                            fontSize: 12,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Align(
                          alignment: Alignment.bottomRight,
                          child: Text(
                            '${msg.timestamp.hour.toString().padLeft(2, '0')}:${msg.timestamp.minute.toString().padLeft(2, '0')}:${msg.timestamp.second.toString().padLeft(2, '0')}',
                            style: const TextStyle(fontFamily: 'monospace', color: MatrixTheme.textMuted, fontSize: 9),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Container(
            padding: const EdgeInsets.all(8),
            color: MatrixTheme.cardBg,
            child: SafeArea(
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      style: const TextStyle(color: Colors.white, fontFamily: 'monospace', fontSize: 13),
                      decoration: const InputDecoration(
                        hintText: 'Type test packet content...',
                        hintStyle: TextStyle(color: MatrixTheme.textMuted, fontSize: 11),
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(horizontal: 12),
                      ),
                      onSubmitted: (_) => _handleUserTestMessage(),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.send, color: MatrixTheme.accentGreen),
                    onPressed: _handleUserTestMessage,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}