import 'package:flutter/material.dart';

/// Круговой прогресс поверх баббла при загрузке медиа.
/// Показывается, пока [progress] < 100.
class MediaUploadProgress extends StatelessWidget {
  final int progress; // 0..100
  final Color primary;
  final double size;

  const MediaUploadProgress({
    super.key,
    required this.progress,
    required this.primary,
    this.size = 56,
  });

  @override
  Widget build(BuildContext context) {
    final value = (progress.clamp(0, 100)) / 100.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        shape: BoxShape.circle,
        border: Border.all(color: primary.withValues(alpha: 0.4), width: 1.5),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: size - 8,
            height: size - 8,
            child: CircularProgressIndicator(
              value: value == 0 ? null : value,
              strokeWidth: 3,
              color: primary,
              backgroundColor: primary.withValues(alpha: 0.15),
            ),
          ),
          Text(
            '$progress%',
            style: TextStyle(
              color: primary,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              fontFamily: 'monospace',
            ),
          ),
        ],
      ),
    );
  }
}