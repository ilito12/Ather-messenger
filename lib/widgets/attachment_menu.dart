import 'package:flutter/material.dart';

/// 7-опционное меню прикрепления (нижний лист)
class AttachmentMenu extends StatelessWidget {
  final Color primary;
  final Color surface;
  final VoidCallback onGalleryMulti;   // мультивыбор фото
  final VoidCallback onCamera;         // фото с камеры
  final VoidCallback onDocument;       // файл
  final VoidCallback onVoiceNote;      // голосовое (запись)
  final VoidCallback onStickers;       // ✅ стикеры
  final VoidCallback onLocation;       // геолокация (заглушка)
  final VoidCallback onContact;        // контакт (заглушка)

  const AttachmentMenu({
    super.key,
    required this.primary,
    required this.surface,
    required this.onGalleryMulti,
    required this.onCamera,
    required this.onDocument,
    required this.onVoiceNote,
    required this.onStickers,
    required this.onLocation,
    required this.onContact,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              '// ПРИКРЕПИТЬ',
              style: TextStyle(
                color: primary,
                fontSize: 12,
                fontFamily: 'monospace',
                fontWeight: FontWeight.w700,
                letterSpacing: 1.3,
              ),
            ),
            const SizedBox(height: 14),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 3,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.0,
              children: [
                _tile(
                  context: context,
                  icon: Icons.photo_library,
                  label: 'Галерея',
                  sub: 'Мультивыбор',
                  primary: primary,
                  onTap: () {
                    Navigator.pop(context);
                    onGalleryMulti();
                  },
                ),
                _tile(
                  context: context,
                  icon: Icons.photo_camera,
                  label: 'Камера',
                  sub: 'Фото',
                  primary: primary,
                  onTap: () {
                    Navigator.pop(context);
                    onCamera();
                  },
                ),
                _tile(
                  context: context,
                  icon: Icons.insert_drive_file,
                  label: 'Файл',
                  sub: 'Документ',
                  primary: primary,
                  onTap: () {
                    Navigator.pop(context);
                    onDocument();
                  },
                ),
                _tile(
                  context: context,
                  icon: Icons.mic,
                  label: 'Голос',
                  sub: 'Запись ГС',
                  primary: primary,
                  onTap: () {
                    Navigator.pop(context);
                    onVoiceNote();
                  },
                ),
                // ✅ Стикеры (7-я кнопка)
                _tile(
                  context: context,
                  icon: Icons.emoji_emotions_outlined,
                  label: 'Стикеры',
                  sub: 'Из Telegram',
                  primary: primary,
                  onTap: () {
                    Navigator.pop(context);
                    onStickers();
                  },
                ),
                _tile(
                  context: context,
                  icon: Icons.location_on_outlined,
                  label: 'Гео',
                  sub: 'Локация',
                  primary: primary,
                  onTap: () {
                    Navigator.pop(context);
                    onLocation();
                  },
                ),
                _tile(
                  context: context,
                  icon: Icons.person_add_alt_1,
                  label: 'Контакт',
                  sub: 'Профиль',
                  primary: primary,
                  onTap: () {
                    Navigator.pop(context);
                    onContact();
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile({
    required BuildContext context,
    required IconData icon,
    required String label,
    required String sub,
    required Color primary,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: primary.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: primary.withValues(alpha: 0.22)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: primary, size: 26),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                color: primary,
                fontWeight: FontWeight.w700,
                fontSize: 12,
                fontFamily: 'monospace',
              ),
            ),
            const SizedBox(height: 2),
            Text(
              sub,
              style: const TextStyle(color: Colors.grey, fontSize: 9.5),
            ),
          ],
        ),
      ),
    );
  }
}