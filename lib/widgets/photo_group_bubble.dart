// SYS//: Группировка фото в один бабл (как в Telegram).
//
// Раскладка: 2 фото — рядом; 3 — одно большое + два маленьких;
// 4 — сетка 2×2; больше — 4 + счётчик «+N».
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

class PhotoGroupBubble extends StatelessWidget {
  final List<String> urls;
  final void Function(int index) onTap;
  final Color accent;

  const PhotoGroupBubble({
    super.key,
    required this.urls,
    required this.onTap,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    if (urls.isEmpty) return const SizedBox.shrink();
    if (urls.length == 1) {
      return _tile(urls.first, index: 0, width: 220, height: 220);
    }

    const gap = 3.0;
    const total = 244.0;

    if (urls.length == 2) {
      return SizedBox(
        width: total,
        height: total / 2 - gap / 2,
        child: Row(
          children: [
            Expanded(
              child: _tile(urls[0], index: 0, width: total / 2, height: total / 2),
            ),
            const SizedBox(width: gap),
            Expanded(
              child: _tile(urls[1], index: 1, width: total / 2, height: total / 2),
            ),
          ],
        ),
      );
    }

    if (urls.length == 3) {
      return SizedBox(
        width: total,
        height: total,
        child: Row(
          children: [
            Expanded(
              flex: 2,
              child: _tile(urls[0], index: 0, width: total * 0.66, height: total),
            ),
            const SizedBox(width: gap),
            Expanded(
              child: Column(
                children: [
                  Expanded(
                    child: _tile(urls[1], index: 1, width: total / 3, height: total / 2),
                  ),
                  const SizedBox(height: gap),
                  Expanded(
                    child: _tile(urls[2], index: 2, width: total / 3, height: total / 2),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    // 4+ → сетка 2×2, на последнем — счётчик.
    final shown = urls.take(4).toList();
    return SizedBox(
      width: total,
      height: total,
      child: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                Expanded(child: _tile(shown[0], index: 0, width: total / 2, height: total / 2)),
                const SizedBox(width: gap),
                Expanded(child: _tile(shown[1], index: 1, width: total / 2, height: total / 2)),
              ],
            ),
          ),
          const SizedBox(height: gap),
          Expanded(
            child: Row(
              children: [
                Expanded(child: _tile(shown[2], index: 2, width: total / 2, height: total / 2)),
                const SizedBox(width: gap),
                Expanded(
                  child: _tile(
                    shown[3],
                    index: 3,
                    width: total / 2,
                    height: total / 2,
                    overlayCount: urls.length > 4 ? urls.length - 4 : null,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(
    String url, {
    required int index,
    required double width,
    required double height,
    int? overlayCount,
  }) {
    return GestureDetector(
      onTap: () => onTap(index),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CachedNetworkImage(
              imageUrl: url,
              fit: BoxFit.cover,
              memCacheWidth: 480,
              maxHeightDiskCache: 800,
              placeholder: (_, __) => Container(
                color: Colors.black26,
                child: Center(
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.5,
                      color: accent,
                    ),
                  ),
                ),
              ),
              errorWidget: (_, __, ___) => Container(
                color: Colors.black26,
                child: const Icon(
                  Icons.broken_image,
                  color: Colors.white24,
                  size: 20,
                ),
              ),
            ),
            if (overlayCount != null)
              Container(
                color: Colors.black54,
                child: Center(
                  child: Text(
                    '+$overlayCount',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
