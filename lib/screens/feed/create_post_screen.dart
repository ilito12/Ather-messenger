import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/services/feed_service.dart';

class CreatePostScreen extends StatefulWidget {
  const CreatePostScreen({super.key});

  @override
  State<CreatePostScreen> createState() => _CreatePostScreenState();
}

class _CreatePostScreenState extends State<CreatePostScreen> {
  final _titleController = TextEditingController();
  final _contentController = TextEditingController();
  final _service = FeedService();
  final _picker = ImagePicker();

  final List<File> _images = [];
  bool _submitting = false;
  static const _uuid = Uuid();

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  Future<void> _pickImages() async {
    final files = await _picker.pickMultiImage(imageQuality: 85);
    if (files.isEmpty) return;
    setState(() => _images.addAll(files.map((f) => File(f.path))));
  }

  Future<String?> _uploadImage(File file) async {
    try {
      final uid = Supabase.instance.client.auth.currentUser?.id;
      if (uid == null) return null;
      final ext = file.path.split('.').last;
      final path = '$uid/${_uuid.v4()}.$ext';
      await Supabase.instance.client.storage
          .from('feed_media')
          .upload(path, file);
      return Supabase.instance.client.storage
          .from('feed_media')
          .getPublicUrl(path);
    } catch (e) {
      debugPrint('SYS// uploadImage error: $e');
      return null;
    }
  }

  Future<void> _submit() async {
    final title = _titleController.text.trim();
    final content = _contentController.text.trim();
    if (title.isEmpty || content.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Заполните заголовок и текст')),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final mediaUrls = <String>[];
      for (final img in _images) {
        final url = await _uploadImage(img);
        if (url != null) mediaUrls.add(url);
      }

      final postId = await _service.createPost(
        title: title,
        content: content,
        mediaUrls: mediaUrls,
      );

      if (postId != null && mounted) {
        Navigator.pop(context, true);
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Ошибка создания поста')),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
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
        title: Text('// НОВЫЙ ПОСТ',
            style: TextStyle(
                color: primary,
                fontFamily: 'monospace',
                fontWeight: FontWeight.bold,
                fontSize: 14)),
        iconTheme: IconThemeData(color: primary),
        actions: [
          IconButton(
            icon: Icon(Icons.send, color: primary),
            onPressed: _submitting ? null : _submit,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _titleController,
            style: const TextStyle(color: Colors.white, fontSize: 16),
            decoration: InputDecoration(
              hintText: 'Заголовок',
              hintStyle: const TextStyle(color: Colors.grey),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _contentController,
            maxLines: 10,
            style: const TextStyle(color: Colors.white, height: 1.4),
            decoration: InputDecoration(
              hintText: 'О чём хотите рассказать?',
              hintStyle: const TextStyle(color: Colors.grey),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (_images.isNotEmpty)
            SizedBox(
              height: 100,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _images.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) => Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.file(_images[i],
                          width: 100, height: 100, fit: BoxFit.cover),
                    ),
                    Positioned(
                      top: 4,
                      right: 4,
                      child: GestureDetector(
                        onTap: () => setState(() => _images.removeAt(i)),
                        child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: const BoxDecoration(
                            color: Colors.black54,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.close,
                              color: Colors.white, size: 14),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _pickImages,
            icon: Icon(Icons.add_photo_alternate_outlined, color: primary),
            label: Text(
              _images.isEmpty ? 'Добавить фото' : 'Добавить ещё',
              style: TextStyle(color: primary),
            ),
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: primary.withValues(alpha: 0.4)),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
          const SizedBox(height: 30),
          ElevatedButton(
            onPressed: _submitting ? null : _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: primary,
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: _submitting
                ? const CircularProgressIndicator(color: Colors.black)
                : const Text('ОПУБЛИКОВАТЬ',
                style: TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 15)),
          ),
        ],
      ),
    );
  }
}