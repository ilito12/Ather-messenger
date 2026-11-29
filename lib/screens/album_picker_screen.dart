import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// Мультивыбор фото + превью + отправка альбомом.
/// Возвращает List<File> (или null).
class AlbumPickerScreen extends StatefulWidget {
  final Color primary;
  final Color surface;
  final Color bg;
  final int maxItems;

  const AlbumPickerScreen({
    super.key,
    required this.primary,
    required this.surface,
    required this.bg,
    this.maxItems = 10,
  });

  @override
  State<AlbumPickerScreen> createState() => _AlbumPickerScreenState();
}

class _AlbumPickerScreenState extends State<AlbumPickerScreen> {
  final _picker = ImagePicker();
  final List<File> _picked = [];
  bool _picking = false;

  Future<void> _pick() async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      final list = await _picker.pickMultiImage(imageQuality: 90);
      if (list.isEmpty) return;
      final files = list.map((x) => File(x.path)).toList();
      setState(() {
        for (final f in files) {
          if (_picked.length >= widget.maxItems) break;
          _picked.add(f);
        }
      });
    } catch (e) {
      debugPrint('SYS//: multi pick error: $e');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _removeAt(int i) {
    setState(() => _picked.removeAt(i));
  }

  @override
  Widget build(BuildContext context) {
    final primary = widget.primary;
    final surface = widget.surface;
    final bg = widget.bg;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: surface,
        iconTheme: IconThemeData(color: primary),
        title: Text(
          '// АЛЬБОМ ${_picked.length}/${widget.maxItems}',
          style: TextStyle(
            color: primary,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
            fontSize: 14,
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.add_photo_alternate_outlined, color: primary),
            onPressed: _picking ? null : _pick,
          ),
        ],
      ),
      body: _picked.isEmpty
          ? _empty(primary)
          : Column(
        children: [
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(12),
              gridDelegate:
              const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
              ),
              itemCount: _picked.length,
              itemBuilder: (_, i) {
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.file(
                        _picked[i],
                        fit: BoxFit.cover,
                      ),
                    ),
                    Positioned(
                      top: 4,
                      right: 4,
                      child: GestureDetector(
                        onTap: () => _removeAt(i),
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.6),
                            shape: BoxShape.circle,
                          ),
                          padding: const EdgeInsets.all(4),
                          child: const Icon(Icons.close,
                              color: Colors.white, size: 14),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            color: surface,
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: primary,
                      side: BorderSide(
                          color: primary.withValues(alpha: 0.4)),
                      padding:
                      const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Ещё',
                        style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontFamily: 'monospace')),
                    onPressed: _picking ? null : _pick,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primary,
                      foregroundColor: Colors.black,
                      padding:
                      const EdgeInsets.symmetric(vertical: 12),
                      elevation: 0,
                    ),
                    icon: const Icon(Icons.send, size: 18),
                    label: Text(
                      'ОТПРАВИТЬ (${_picked.length})',
                      style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontFamily: 'monospace',
                          fontSize: 12),
                    ),
                    onPressed: () =>
                        Navigator.pop(context, List<File>.from(_picked)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: _picked.isEmpty
          ? FloatingActionButton.extended(
        backgroundColor: surface,
        foregroundColor: primary,
        onPressed: _picking ? null : _pick,
        icon: const Icon(Icons.photo_library, size: 18),
        label: const Text('ВЫБРАТЬ ФОТО',
            style: TextStyle(
              fontFamily: 'monospace',
              fontWeight: FontWeight.w700,
              fontSize: 12,
            )),
      )
          : null,
    );
  }

  Widget _empty(Color primary) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.collections_outlined,
              color: primary.withValues(alpha: 0.5), size: 60),
          const SizedBox(height: 12),
          Text(
            '// АЛЬБОМ ПУСТ',
            style: TextStyle(
              color: primary.withValues(alpha: 0.65),
              fontFamily: 'monospace',
              fontSize: 12,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Выберите до ${10} фотографий',
            style: TextStyle(color: Colors.white54, fontSize: 11),
          ),
        ],
      ),
    );
  }
}