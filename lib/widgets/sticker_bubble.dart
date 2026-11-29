import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

class StickerBubble extends StatelessWidget {
  final String url;
  final double size;

  const StickerBubble({super.key, required this.url, this.size = 120});

  @override
  Widget build(BuildContext context) {
    // Ather Pack лежит внутри APK — рисуем без сети.
    if (url.startsWith('assets/')) {
      return SizedBox(
        width: size,
        height: size,
        child: Image.asset(
          url,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => _broken(),
        ),
      );
    }

    return SizedBox(
      width: size,
      height: size,
      child: CachedNetworkImage(
        imageUrl: url,
        fit: BoxFit.contain,
        placeholder: (context, _) => Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
        errorWidget: (context, _, __) => _broken(),
      ),
    );
  }

  Widget _broken() {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Icon(Icons.broken_image, color: Colors.white54, size: 40),
    );
  }
}
