import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Одно фото в просмотрщике.
class ChatPhotoItem {
  const ChatPhotoItem({
    required this.url,
    this.messageId,
    this.isMine = false,
  });

  final String url;
  final String? messageId;
  final bool isMine;
}

/// Полноэкранный просмотр фото как в Telegram:
/// - пинч / панорамирование;
/// - свайп влево/вправо между фото чата;
/// - свайп вниз — закрыть;
/// - сохранить в галерею, поделиться, удалить своё.
class PhotoViewerScreen extends StatefulWidget {
  const PhotoViewerScreen({
    super.key,
    required this.photos,
    this.initialIndex = 0,
    this.onDelete,
  });

  final List<ChatPhotoItem> photos;
  final int initialIndex;

  /// Вызывается по кнопке «Удалить». Верните true, если фото удалено —
  /// просмотрщик уберёт его из ленты.
  final Future<bool> Function(ChatPhotoItem photo)? onDelete;

  @override
  State<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends State<PhotoViewerScreen> {
  late final PageController _pageController;
  late final List<ChatPhotoItem> _photos;
  late int _currentIndex;

  final Map<String, TransformationController> _controllers = {};

  final Set<int> _pointers = {};
  double _dragY = 0;
  bool _isVerticalDrag = false;
  bool _isZoomed = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _photos = List<ChatPhotoItem>.from(widget.photos);
    _currentIndex = widget.initialIndex.clamp(0, _photos.length - 1);
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  ChatPhotoItem get _current => _photos[_currentIndex];

  String _keyFor(int index) {
    final photo = _photos[index];
    return photo.messageId ?? '${photo.url}#$index';
  }

  TransformationController _controllerFor(int index) {
    final key = _keyFor(index);
    return _controllers.putIfAbsent(key, () {
      final controller = TransformationController();
      controller.addListener(() {
        if (!mounted) return;
        final zoomed = controller.value.getMaxScaleOnAxis() > 1.01;
        if (key == _keyFor(_currentIndex) && zoomed != _isZoomed) {
          setState(() => _isZoomed = zoomed);
        }
      });
      return controller;
    });
  }

  void _onPointerDown(PointerDownEvent event) {
    _pointers.add(event.pointer);
    if (_pointers.length == 1) {
      _isVerticalDrag = false;
      _dragY = 0;
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_pointers.length != 1 || _isZoomed) return;

    final dx = event.delta.dx;
    final dy = event.delta.dy;

    if (!_isVerticalDrag) {
      // Горизонталь отдаём PageView.
      if (dy <= 0 || dy.abs() <= dx.abs()) return;
      _isVerticalDrag = true;
    }

    setState(() {
      _dragY = (_dragY + dy).clamp(0.0, 600.0);
    });
  }

  void _onPointerEnd(PointerEvent event) {
    _pointers.remove(event.pointer);
    if (_pointers.isNotEmpty) return;

    if (_dragY > 110) {
      Navigator.of(context).pop();
      return;
    }

    if (_dragY != 0 || _isVerticalDrag) {
      setState(() {
        _dragY = 0;
        _isVerticalDrag = false;
      });
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);

    final url = _current.url;
    try {
      final resp =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 30));
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw Exception('HTTP ${resp.statusCode}');
      }

      if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
        if (!await Gal.hasAccess(toAlbum: true)) {
          await Gal.requestAccess(toAlbum: true);
        }
        await Gal.putImageBytes(resp.bodyBytes, album: 'Ather');
        _toast('Сохранено в галерею');
      } else {
        // Windows / macOS / Linux / web: сохраняем в документы.
        final dir = await getApplicationDocumentsDirectory();
        final ext = p.extension(Uri.parse(url).path);
        final file = File(p.join(
          dir.path,
          'ather_${DateTime.now().millisecondsSinceEpoch}'
          '${ext.isEmpty ? '.jpg' : ext}',
        ));
        await file.writeAsBytes(resp.bodyBytes, flush: true);
        _toast('Сохранено: ${file.path}');
      }
    } catch (e) {
      _toast('Не удалось сохранить: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() async {
    final url = _current.url;

    // Пробуем поделиться самим файлом, как в Telegram.
    try {
      final resp =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 30));
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final dir = await getTemporaryDirectory();
        final ext = p.extension(Uri.parse(url).path);
        final file = File(p.join(
          dir.path,
          'ather_share_${DateTime.now().millisecondsSinceEpoch}'
          '${ext.isEmpty ? '.jpg' : ext}',
        ));
        await file.writeAsBytes(resp.bodyBytes, flush: true);
        await Share.shareXFiles([XFile(file.path)], text: 'Фото из Ather');
        return;
      }
    } catch (_) {
      // Ниже — запасной вариант ссылкой.
    }

    try {
      await Share.share(url, subject: 'Фото из Ather');
    } catch (_) {
      try {
        final uri = Uri.parse(url);
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      } catch (e) {
        _toast('Не удалось поделиться: $e');
      }
    }
  }

  Future<void> _delete() async {
    final callback = widget.onDelete;
    if (callback == null) return;

    final photo = _current;
    final deleted = await callback(photo);
    if (!deleted || !mounted) return;

    final removedKey = _keyFor(_currentIndex);
    setState(() {
      _photos.removeAt(_currentIndex);
      _controllers.remove(removedKey)?.dispose();
    });

    if (_photos.isEmpty) {
      Navigator.of(context).pop();
      return;
    }

    _currentIndex = _currentIndex.clamp(0, _photos.length - 1);
    _isZoomed = false;
    setState(() {});

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pageController.hasClients) {
        _pageController.jumpToPage(_currentIndex);
      }
    });
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Widget _buildPhoto(int index) {
    final photo = _photos[index];
    final controller = _controllerFor(index);
    final isCurrent = index == _currentIndex;
    final dragged = isCurrent ? _dragY : 0.0;

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerEnd,
      onPointerCancel: _onPointerEnd,
      child: Transform.translate(
        offset: Offset(0, dragged),
        child: Transform.scale(
          scale: dragged > 0 ? (1 - dragged / 2500).clamp(0.82, 1.0) : 1.0,
          child: InteractiveViewer(
            transformationController: controller,
            minScale: 1,
            maxScale: 5,
            clipBehavior: Clip.none,
            child: SizedBox.expand(
              child: CachedNetworkImage(
                imageUrl: photo.url,
                fit: BoxFit.contain,
                placeholder: (context, url) => const Center(
                  child: CircularProgressIndicator(color: Colors.white54),
                ),
                errorWidget: (context, url, error) => const Center(
                  child: Icon(
                    Icons.broken_image,
                    color: Colors.white54,
                    size: 64,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_photos.isEmpty) return const SizedBox.shrink();

    final fade = (_dragY / 400).clamp(0.0, 0.75);

    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: 1 - fade),
      body: Stack(
        children: [
          PageView.builder(
            controller: _pageController,
            physics: _isZoomed
                ? const NeverScrollableScrollPhysics()
                : const PageScrollPhysics(),
            onPageChanged: (index) {
              setState(() {
                _currentIndex = index;
                _dragY = 0;
                _isVerticalDrag = false;
                _isZoomed =
                    _controllerFor(index).value.getMaxScaleOnAxis() > 1.01;
              });
            },
            itemCount: _photos.length,
            itemBuilder: (context, index) => _buildPhoto(index),
          ),

          // Верхняя панель
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.black87, Colors.transparent],
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    const Spacer(),
                    Text(
                      '${_currentIndex + 1} / ${_photos.length}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontFamily: 'monospace',
                        fontSize: 13,
                      ),
                    ),
                    const Spacer(),
                    const SizedBox(width: 48),
                  ],
                ),
              ),
            ),
          ),

          // Нижняя панель действий
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [Colors.black87, Colors.transparent],
                ),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _ViewerAction(
                        icon: _busy
                            ? Icons.hourglass_top
                            : Icons.download_outlined,
                        label: 'Сохранить',
                        onTap: _busy ? null : _save,
                      ),
                      _ViewerAction(
                        icon: Icons.ios_share,
                        label: 'Поделиться',
                        onTap: _share,
                      ),
                      if (_current.isMine && widget.onDelete != null)
                        _ViewerAction(
                          icon: Icons.delete_outline,
                          label: 'Удалить',
                          color: const Color(0xFFFF6B7A),
                          onTap: _delete,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ViewerAction extends StatelessWidget {
  const _ViewerAction({
    required this.icon,
    required this.label,
    this.onTap,
    this.color = Colors.white,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontFamily: 'monospace',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
