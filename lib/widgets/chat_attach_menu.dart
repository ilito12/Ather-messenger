import 'package:flutter/material.dart';

/// Меню вложения: сетка 3×3.
///
/// Контакт и TTL убраны из меню намеренно: контакт пока не реализован,
/// а TTL теперь не является частью «прикрепления» (и не показывается
/// бейджем в поле ввода).
class ChatAttachMenu extends StatelessWidget {
  final Color primary;
  final Color surface;
  final VoidCallback onGallery;
  final VoidCallback onCamera;
  final VoidCallback onDocument;
  final VoidCallback onLocation;
  final VoidCallback onStickers;
  final VoidCallback onImportStickers;
  final VoidCallback onPoll;

  const ChatAttachMenu({
    super.key,
    required this.primary,
    required this.surface,
    required this.onGallery,
    required this.onCamera,
    required this.onDocument,
    required this.onLocation,
    required this.onStickers,
    required this.onImportStickers,
    required this.onPoll,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(Icons.add_circle_outline, color: primary, size: 16),
                const SizedBox(width: 8),
                Text(
                  '// ПРИКРЕПИТЬ',
                  style: TextStyle(
                    color: primary,
                    fontSize: 11,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 3,
              mainAxisSpacing: 14,
              crossAxisSpacing: 14,
              childAspectRatio: 1.05,
              children: [
                _item(context, Icons.photo_library, 'Галерея', onGallery),
                _item(context, Icons.camera_alt, 'Камера', onCamera),
                _item(context, Icons.insert_drive_file, 'Файл', onDocument),
                _item(context, Icons.location_on, 'Гео', onLocation),
                _item(context, Icons.bar_chart, 'Опрос', onPoll),
                _item(context, Icons.emoji_emotions, 'Стикеры', onStickers),
                _item(
                  context,
                  Icons.download_for_offline,
                  'Импорт из ТГ',
                  onImportStickers,
                  accent: true,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _item(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback onTap, {
    bool accent = false,
  }) {
    final color = accent ? const Color(0xFF4ADE80) : primary;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        Navigator.pop(context);
        onTap();
      },
      child: Container(
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.18)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(height: 7),
            Text(
              label,
              style: TextStyle(
                color: color.withValues(alpha: 0.9),
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
