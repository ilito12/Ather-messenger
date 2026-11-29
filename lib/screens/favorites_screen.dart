import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';

import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/services/crypto_service.dart';

class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  SupabaseClient get _supabase => Supabase.instance.client;
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  List<Map<String, dynamic>> _messages = [];
  bool _isLoading = true;
  String? _pinnedMessage;

  late final AudioRecorder _audioRecorder;
  bool _isRecording = false;
  int _recordSeconds = 0;
  Timer? _recordTimer;

  late final AudioPlayer _audioPlayer;
  String? _currentlyPlayingUrl;
  bool _isPlayingAudio = false;

  String get _favEncryptionKey {
    final userId = _supabase.auth.currentUser?.id ?? '';
    final bytes = utf8.encode(userId);
    return base64Url.encode(sha256.convert(bytes).bytes);
  }

  @override
  void initState() {
    super.initState();
    _audioRecorder = AudioRecorder();
    _audioPlayer = AudioPlayer();
    _loadFavorites();
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    _audioRecorder.dispose();
    _audioPlayer.dispose();
    _recordTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadFavorites() async {
    final user = _supabase.auth.currentUser;
    if (user == null) return;

    try {
      final response = await _supabase
          .from('messages')
          .select()
          .eq('chat_id', user.id)
          .order('created_at', ascending: true);

      if (mounted) {
        final key = _favEncryptionKey;
        final decryptedMessages = (response as List).map((m) {
          final msg = Map<String, dynamic>.from(m);
          if (msg['type'] == 'text' && msg['content'] != null) {
            msg['content'] = CryptoService().decryptText(msg['content'], key);
          }
          return msg;
        }).toList();

        setState(() {
          _messages = decryptedMessages;
          _isLoading = false;
        });
        _scrollToBottom();
      }
    } catch (e) {
      debugPrint('Ошибка загрузки избранного: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage({String? content, String type = 'text'}) async {
    final text = content ?? _messageController.text.trim();
    if (text.isEmpty) return;

    final user = _supabase.auth.currentUser;
    if (user == null) return;

    if (content == null) {
      _messageController.clear();
    }

    try {
      await _supabase.from('chats').upsert({
        'id': user.id,
        'created_at': DateTime.now().toIso8601String(),
      });
    } catch (_) {}

    String contentToUpload = text;
    if (type == 'text') {
      contentToUpload = CryptoService().encryptText(text, _favEncryptionKey);
    }

    final tempId = 'temp_${DateTime.now().millisecondsSinceEpoch}';
    final tempMessage = {
      'id': tempId,
      'chat_id': user.id,
      'sender_id': user.id,
      'content': text,
      'type': type,
      'created_at': DateTime.now().toIso8601String(),
      'isPending': true,
      'isError': false,
    };

    setState(() {
      _messages.add(tempMessage);
    });
    _scrollToBottom();

    try {
      final response = await _supabase.from('messages').insert({
        'chat_id': user.id,
        'sender_id': user.id,
        'content': contentToUpload,
        'type': type,
      }).select().single();

      if (mounted) {
        setState(() {
          final index = _messages.indexWhere((m) => m['id'] == tempId);
          if (index != -1) {
            final savedMsg = Map<String, dynamic>.from(response);
            if (savedMsg['type'] == 'text' && savedMsg['content'] != null) {
              savedMsg['content'] = CryptoService()
                  .decryptText(savedMsg['content'], _favEncryptionKey);
            }
            _messages[index] = savedMsg;
            _messages[index]['isPending'] = false;
            _messages[index]['isError'] = false;
          }
        });
      }
    } catch (e) {
      debugPrint('Ошибка отправки в Избранное: $e');
      if (mounted) {
        setState(() {
          final index = _messages.indexWhere((m) => m['id'] == tempId);
          if (index != -1) {
            _messages[index]['isPending'] = false;
            _messages[index]['isError'] = true;
          }
        });
      }
    }
  }

  Future<void> _deleteMessage(String id) async {
    try {
      await _supabase.from('messages').delete().eq('id', id);
      setState(() {
        _messages.removeWhere((m) => m['id'] == id);
        if (_pinnedMessage != null &&
            _messages.every((m) => m['content'] != _pinnedMessage)) {
          _pinnedMessage = null;
        }
      });
    } catch (e) {
      debugPrint('Ошибка удаления: $e');
    }
  }

  void _togglePin(String content) {
    setState(() {
      if (_pinnedMessage == content) {
        _pinnedMessage = null;
      } else {
        _pinnedMessage = content;
      }
    });
  }

  Future<void> _pickAndSendImage() async {
    try {
      final picker = ImagePicker();
      final pickedFile = await picker.pickImage(source: ImageSource.gallery);
      if (pickedFile == null) return;

      final dir = await getTemporaryDirectory();
      final targetPath =
          '${dir.path}/compressed_${DateTime.now().millisecondsSinceEpoch}.jpg';

      final compressedXFile = await FlutterImageCompress.compressAndGetFile(
        pickedFile.path,
        targetPath,
        quality: 65,
        minWidth: 1024,
        minHeight: 1024,
      );

      final fileToUpload = File(compressedXFile?.path ?? pickedFile.path);
      final fileName =
          'chat_images/fav_${_supabase.auth.currentUser?.id}_${DateTime.now().millisecondsSinceEpoch}.jpg';

      await _supabase.storage.from('chat_media').upload(fileName, fileToUpload);
      final publicUrl =
      _supabase.storage.from('chat_media').getPublicUrl(fileName);

      await _sendMessage(content: publicUrl, type: 'image');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text("Не удалось отправить фото: $e"),
              backgroundColor: Colors.red.shade900),
        );
      }
    }
  }

  Future<void> _startRecording() async {
    try {
      if (await _audioRecorder.hasPermission()) {
        final dir = await getTemporaryDirectory();
        final path =
            '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
        await _audioRecorder.start(const RecordConfig(), path: path);

        setState(() {
          _isRecording = true;
          _recordSeconds = 0;
        });

        _recordTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
          setState(() => _recordSeconds++);
        });
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text("Не удалось начать запись: $e"),
            backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _stopRecording() async {
    try {
      _recordTimer?.cancel();
      final path = await _audioRecorder.stop();
      setState(() => _isRecording = false);

      if (path != null) {
        final file = File(path);
        final fileName =
            'chat_audio/fav_${_supabase.auth.currentUser?.id}_${DateTime.now().millisecondsSinceEpoch}.m4a';

        await _supabase.storage.from('chat_media').upload(fileName, file);
        final publicUrl =
        _supabase.storage.from('chat_media').getPublicUrl(fileName);

        await _sendMessage(content: publicUrl, type: 'audio');
      }
    } catch (e) {
      setState(() => _isRecording = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text("Ошибка отправки ГС: $e"),
              backgroundColor: Colors.red.shade900),
        );
      }
    }
  }

  Future<void> _playAudio(String url) async {
    try {
      if (_isPlayingAudio && _currentlyPlayingUrl == url) {
        await _audioPlayer.pause();
        setState(() => _isPlayingAudio = false);
      } else {
        await _audioPlayer.stop();
        await _audioPlayer.play(UrlSource(url));
        setState(() {
          _currentlyPlayingUrl = url;
          _isPlayingAudio = true;
        });

        _audioPlayer.onPlayerComplete.listen((_) {
          if (mounted) {
            setState(() {
              _isPlayingAudio = false;
              _currentlyPlayingUrl = null;
            });
          }
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text("Ошибка воспроизведения: $e"),
              backgroundColor: Colors.red),
        );
      }
    }
  }

  void _openImageViewer(BuildContext context, String imageUrl, Color primary) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black.withValues(alpha: 0.7),
            iconTheme: IconThemeData(color: primary),
            title: Text("// ПРОСМОТР ФОТО",
                style: TextStyle(color: primary, fontSize: 16)),
          ),
          body: Center(
            child: InteractiveViewer(
              clipBehavior: Clip.none,
              minScale: 0.5,
              maxScale: 4.0,
              child: Image.network(imageUrl, fit: BoxFit.contain),
            ),
          ),
        ),
      ),
    );
  }

  String _formatTime(String? isoString) {
    if (isoString == null) return '';
    try {
      final dateTime = DateTime.parse(isoString).toLocal();
      return '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return '';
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
        iconTheme: IconThemeData(color: primary),
        title: Text(
          '// ИЗБРАННОЕ',
          style: TextStyle(
              color: primary, fontSize: 18, fontWeight: FontWeight.bold),
        ),
      ),
      body: Column(
        children: [
          if (_pinnedMessage != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: surface.withValues(alpha: 0.8),
              child: Row(
                children: [
                  Icon(Icons.push_pin, color: primary, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _pinnedMessage!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                          fontWeight: FontWeight.w500),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white54, size: 16),
                    onPressed: () => setState(() => _pinnedMessage = null),
                  ),
                ],
              ),
            ),
          Expanded(
            child: _isLoading
                ? Center(child: CircularProgressIndicator(color: primary))
                : _messages.isEmpty
                ? Center(
              child: Text(
                '// пусто. отправьте первое сообщение',
                style: TextStyle(
                    color: primary.withValues(alpha: 0.5), fontSize: 14),
              ),
            )
                : ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(
                  horizontal: 16, vertical: 12),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final msg = _messages[index];
                final content = msg['content'] ?? '';
                final msgId = msg['id']?.toString() ?? '';
                final type = msg['type'] ?? 'text';
                final timeStr = _formatTime(msg['created_at']);
                final isPinned =
                    _pinnedMessage == content && type == 'text';
                final isPending = msg['isPending'] == true;
                final isError = msg['isError'] == true;

                return Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    constraints: BoxConstraints(
                        maxWidth:
                        MediaQuery.of(context).size.width * 0.75),
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.2),
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(16),
                        topRight: Radius.circular(16),
                        bottomLeft: Radius.circular(16),
                        bottomRight: Radius.circular(4),
                      ),
                      border: isPinned
                          ? Border.all(color: primary, width: 1.5)
                          : null,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        type == 'image'
                            ? GestureDetector(
                          onTap: () => _openImageViewer(
                              context, content, primary),
                          child: ClipRRect(
                            borderRadius:
                            BorderRadius.circular(12),
                            child: Image.network(content,
                                width: 220,
                                height: 220,
                                fit: BoxFit.cover),
                          ),
                        )
                            : type == 'audio'
                            ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: Icon(
                                (_isPlayingAudio &&
                                    _currentlyPlayingUrl ==
                                        content)
                                    ? Icons
                                    .pause_circle_filled
                                    : Icons
                                    .play_circle_filled,
                                color: primary,
                                size: 32,
                              ),
                              onPressed: () =>
                                  _playAudio(content),
                            ),
                            const Text(
                              "Голосовое сообщение",
                              style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 14),
                            ),
                          ],
                        )
                            : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Expanded(
                              child: Text(
                                content,
                                style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 14),
                              ),
                            ),
                            if (isPinned)
                              Padding(
                                padding:
                                const EdgeInsets.only(
                                    left: 6),
                                child: Icon(Icons.push_pin,
                                    size: 14,
                                    color: primary),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (type == 'text')
                              GestureDetector(
                                onTap: () => _togglePin(content),
                                child: Text(
                                  isPinned
                                      ? 'открепить'
                                      : 'закрепить',
                                  style: TextStyle(
                                      color: primary.withValues(alpha: 0.8),
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                            if (type == 'text')
                              const SizedBox(width: 12),
                            GestureDetector(
                              onTap: () => _deleteMessage(msgId),
                              child: const Text('удалить',
                                  style: TextStyle(
                                      color: Colors.redAccent,
                                      fontSize: 10)),
                            ),
                            const SizedBox(width: 12),
                            Text(timeStr,
                                style: TextStyle(
                                    color: primary.withValues(alpha: 0.5),
                                    fontSize: 10)),
                            if (isPending) ...[
                              const SizedBox(width: 4),
                              SizedBox(
                                  width: 10,
                                  height: 10,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 1.5,
                                      color:
                                      primary.withValues(alpha: 0.5))),
                            ] else if (isError) ...[
                              const SizedBox(width: 4),
                              GestureDetector(
                                onTap: () => _sendMessage(
                                    content: content, type: type),
                                child: const Icon(
                                    Icons.error_outline,
                                    size: 14,
                                    color: Colors.redAccent),
                              ),
                            ]
                          ],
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
            color: surface,
            child: SafeArea(
              child: _isRecording
                  ? Row(
                children: [
                  const SizedBox(width: 8),
                  const Icon(Icons.fiber_manual_record,
                      color: Colors.red, size: 24),
                  const SizedBox(width: 8),
                  Text(
                    "Запись ГС: ${_recordSeconds ~/ 60}:${(_recordSeconds % 60).toString().padLeft(2, '0')}",
                    style: TextStyle(
                        color: primary, fontWeight: FontWeight.bold),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.stop,
                        color: Colors.redAccent),
                    tooltip: "Остановить и отправить",
                    onPressed: _stopRecording,
                  ),
                ],
              )
                  : Container(
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: primary.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    const SizedBox(width: 4),
                    IconButton(
                      icon: Icon(Icons.image, color: primary, size: 22),
                      onPressed: _pickAndSendImage,
                    ),
                    IconButton(
                      icon: Icon(Icons.mic, color: primary, size: 22),
                      onPressed: _startRecording,
                    ),
                    Expanded(
                      child: TextField(
                        controller: _messageController,
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 14),
                        maxLines: 4,
                        minLines: 1,
                        decoration: InputDecoration(
                          hintText: "Написать в избранное...",
                          hintStyle: TextStyle(
                              color: primary.withValues(alpha: 0.5),
                              fontSize: 14),
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 10),
                        ),
                        onSubmitted: (_) => _sendMessage(),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      icon: Icon(Icons.send_rounded,
                          color: primary, size: 22),
                      onPressed: () => _sendMessage(),
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}