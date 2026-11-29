import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:ather_messenger/widgets/waveform.dart';

/// Универсальный виджет-превью медиа внутри bubble сообщения.
/// Понимает форматы:
///   [Фотография]: <url>
///   [Файл]: <url>
///   [Голосовое сообщение]: <url>
///   [Видео]: <url>          — задел на будущее
class MediaBubble extends StatelessWidget {
  final String content;
  final bool isMe;
  final Color primary;
  final Color textColor;
  final Color ownBubbleColor;
  final Color ownTextColor;
  final List<double>? waveform;
  final int? durationMs;
  final double? uploadProgress; // 0.0 … 1.0, null = не загружается
  final void Function(String url)? onOpenImage;
  final void Function(String url)? onPlayAudio;
  final String? currentPlayingUrl;
  final bool isPlaying;

  const MediaBubble({
    super.key,
    required this.content,
    required this.isMe,
    required this.primary,
    required this.textColor,
    required this.ownBubbleColor,
    required this.ownTextColor,
    this.waveform,
    this.durationMs,
    this.uploadProgress,
    this.onOpenImage,
    this.onPlayAudio,
    this.currentPlayingUrl,
    this.isPlaying = false,
  });

  @override
  Widget build(BuildContext context) {
    final lower = content;

    if (lower.startsWith('[Фотография]: ')) {
      return _image(content.replaceFirst('[Фотография]: ', '').trim());
    }
    if (lower.startsWith('[Видео]: ')) {
      return _video(content.replaceFirst('[Видео]: ', '').trim());
    }
    if (lower.startsWith('[Файл]: ')) {
      return _file(content.replaceFirst('[Файл]: ', '').trim());
    }
    if (lower.startsWith('[Голосовое сообщение]: ') ||
        lower.startsWith('[🎙 Голосовое сообщение')) {
      final url =
      lower.contains(']: ') ? content.split(']: ').last.trim() : null;
      return _voice(url);
    }

    // Не медиа — fallback (вызывающий должен обработать текст сам)
    return const SizedBox.shrink();
  }

  // ═══════════════════════════════════════════════════════════════════
  // Изображение
  // ═══════════════════════════════════════════════════════════════════
  Widget _image(String url) {
    Widget child = ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: CachedNetworkImage(
        imageUrl: url,
        maxHeightDiskCache: 1200,
        placeholder: (_, __) => Container(
          height: 180,
          width: double.infinity,
          color: Colors.black26,
          child: Center(
            child: CircularProgressIndicator(strokeWidth: 2, color: primary),
          ),
        ),
        errorWidget: (_, __, ___) => Container(
          padding: const EdgeInsets.all(12),
          color: Colors.black26,
          child: const Row(
            children: [
              Icon(Icons.broken_image, color: Colors.white54),
              SizedBox(width: 8),
              Text('Ошибка загрузки фото',
                  style: TextStyle(color: Colors.white54, fontSize: 12)),
            ],
          ),
        ),
        fit: BoxFit.cover,
      ),
    );

    if (uploadProgress != null && uploadProgress! < 1.0) {
      child = Stack(
        alignment: Alignment.center,
        children: [
          Opacity(opacity: 0.4, child: child),
          _uploadBadge(uploadProgress!),
        ],
      );
    }

    return GestureDetector(
      onTap: onOpenImage == null ? null : () => onOpenImage!(url),
      child: child,
    );
  }

  // ═══════════════════════════════════════════════════════════════════
  // Видео (пока только иконка + открыть внешне)
  // ═══════════════════════════════════════════════════════════════════
  Widget _video(String url) {
    return InkWell(
      onTap: () async {
        final uri = Uri.parse(url);
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      },
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.black26,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.play_circle_outline, color: primary, size: 32),
            const SizedBox(width: 8),
            const Text('Видео',
                style: TextStyle(color: Colors.white, fontSize: 13)),
          ],
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════
  // Файл
  // ═══════════════════════════════════════════════════════════════════
  Widget _file(String url) {
    final fileName = url.split('/').last;
    final sizeLabel = _prettyName(fileName);

    return InkWell(
      onTap: () async {
        final uri = Uri.parse(url);
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      },
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.black26,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.insert_drive_file, color: primary, size: 28),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                sizeLabel,
                style: TextStyle(
                    color: textColor,
                    fontSize: 13,
                    fontWeight: FontWeight.bold),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 6),
            const Icon(Icons.download, color: Colors.white54, size: 18),
          ],
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════
  // Голосовое
  // ═══════════════════════════════════════════════════════════════════
  Widget _voice(String? url) {
    final isThis = (url != null && currentPlayingUrl == url && isPlaying);
    final dur = durationMs != null ? _fmtDur(durationMs!) : null;
    final bars = waveform ?? _fakeWaveform(url);

    return GestureDetector(
      onTap:
      url != null && onPlayAudio != null ? () => onPlayAudio!(url) : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor:
              isMe ? ownBubbleColor.withValues(alpha: 0.35) : Colors.white12,
              child: Icon(
                isThis ? Icons.pause : Icons.play_arrow,
                color: isMe ? ownTextColor : primary,
                size: 22,
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 140,
              height: 26,
              child: WaveformWidget(
                bars: bars,
                color: isMe ? ownBubbleColor : primary,
                progress: isThis ? 0.6 : 0.0,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              dur ?? '—',
              style: TextStyle(
                color: textColor.withValues(alpha: 0.75),
                fontSize: 11,
                fontFamily: 'monospace',
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════
  // Вспомогательные
  // ═══════════════════════════════════════════════════════════════════
  Widget _uploadBadge(double progress) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: primary.withValues(alpha: 0.5)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: primary,
              value: progress,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${(progress * 100).toInt()}%',
            style: TextStyle(
              color: primary,
              fontFamily: 'monospace',
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  String _prettyName(String fileName) {
    // Убираем timestamp_ и _rand_
    final parts = fileName.split('_');
    if (parts.length >= 3) {
      return parts.sublist(2).join('_');
    }
    return fileName;
  }

  String _fmtDur(int ms) {
    final sec = ms ~/ 1000;
    final m = sec ~/ 60;
    final s = sec % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  List<double> _fakeWaveform(String? url) {
    final seed = (url ?? 'x').hashCode.abs();
    final rnd = seed % 1000;
    return List.generate(28, (i) {
      final v = ((rnd * (i + 3)) % 100) / 100.0;
      return 0.2 + v * 0.8;
    });
  }
}