import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';

import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/services/sticker_service.dart';

/// Панель стикеров: локальный Ather Pack + паки пользователя из Telegram.
class StickerPicker extends StatefulWidget {
  final StickerService service;
  final Function(String url) onStickerSelected;
  final VoidCallback onClose;

  /// Открыть диалог импорта сразу после загрузки панели
  /// (плитка «Импорт из ТГ» в меню скрепки).
  final bool openImportOnStart;

  const StickerPicker({
    super.key,
    required this.service,
    required this.onStickerSelected,
    required this.onClose,
    this.openImportOnStart = false,
  });

  @override
  State<StickerPicker> createState() => _StickerPickerState();
}

class _StickerPickerState extends State<StickerPicker> {
  List<StickerPack> _packs = [];
  StickerPack? _activePack;
  bool _isLoading = true;
  bool _isImporting = false;
  bool _importDialogOpened = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool forceRefresh = false}) async {
    if (mounted) setState(() => _isLoading = true);

    final packs = await widget.service.loadPacks(forceRefresh: forceRefresh);
    if (!mounted) return;

    final previousId = _activePack?.id;
    setState(() {
      _packs = packs;
      _activePack = packs.firstWhere(
        (p) => p.id == previousId,
        orElse: () => packs.isNotEmpty ? packs.first : widget.service.localPack,
      );
      _isLoading = false;
    });

    if (widget.openImportOnStart && !_importDialogOpened) {
      _importDialogOpened = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showImportDialog();
      });
    }
  }

  Future<void> _showImportDialog() async {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final controller = TextEditingController();
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;

    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: surface,
        title: Text(
          'Импорт из Telegram',
          style: TextStyle(
            color: primary,
            fontFamily: 'monospace',
            fontSize: 14,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Вставьте ссылку на набор. Стикеры скачает сервер, '
              'приложение не обращается к t.me напрямую.',
              style: TextStyle(color: Colors.grey, fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'https://t.me/addstickers/PackName',
                hintStyle: const TextStyle(color: Colors.grey),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'Отмена',
              style: TextStyle(color: primary.withValues(alpha: 0.7)),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: Text(
              'Импорт',
              style: TextStyle(color: primary, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (result == null || result.isEmpty) {
      controller.dispose();
      return;
    }

    setState(() => _isImporting = true);
    try {
      final imported = await widget.service.importFromTelegram(
        tgUrl: result,
        chatId: 'global',
      );
      await _load(forceRefresh: true);
      if (!mounted) return;

      setState(() {
        if (imported != null) {
          _activePack = _packs.firstWhere(
            (p) => p.id == imported.id,
            orElse: () => _activePack ?? widget.service.localPack,
          );
        }
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            imported == null
                ? 'Набор импортирован'
                : 'Набор «${imported.title}» импортирован: '
                    '${imported.items.length} стикеров',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: Colors.redAccent,
        ),
      );
    } finally {
      controller.dispose();
      if (mounted) setState(() => _isImporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;

    return Container(
      height: 330,
      decoration: BoxDecoration(
        color: surface,
        border: Border(top: BorderSide(color: primary.withValues(alpha: 0.15))),
      ),
      child: Column(
        children: [
          // Заголовок панели
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Icon(Icons.emoji_emotions, color: primary, size: 18),
                const SizedBox(width: 8),
                Text(
                  '// СТИКЕРЫ',
                  style: TextStyle(
                    color: primary,
                    fontFamily: 'monospace',
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                if (_isImporting)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.greenAccent,
                    ),
                  )
                else
                  IconButton(
                    tooltip: 'Импорт из Telegram',
                    icon: Icon(Icons.download, color: primary, size: 20),
                    onPressed: _showImportDialog,
                  ),
                IconButton(
                  tooltip: 'Закрыть',
                  icon:
                      const Icon(Icons.close, color: Colors.white54, size: 20),
                  onPressed: widget.onClose,
                ),
              ],
            ),
          ),

          if (_isLoading)
            Expanded(
              child: Center(child: CircularProgressIndicator(color: primary)),
            )
          else ...[
            // Табы паков: Ather Pack + «Мои стикеры»
            SizedBox(
              height: 54,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: _packs.length,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                itemBuilder: (_, i) {
                  final pack = _packs[i];
                  final isActive = _activePack?.id == pack.id;
                  final isLocal = pack.id == StickerService.localPackId;
                  return GestureDetector(
                    onTap: () => setState(() => _activePack = pack),
                    child: Container(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 7,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isActive ? primary : Colors.transparent,
                          width: 1.5,
                        ),
                        color: isActive
                            ? primary.withValues(alpha: 0.1)
                            : Colors.transparent,
                      ),
                      child: Row(
                        children: [
                          _PackThumb(
                            pack: pack,
                            primary: primary,
                            isLocal: isLocal,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            isLocal ? 'Ather Pack' : pack.title,
                            style: TextStyle(
                              color: isActive ? primary : Colors.white60,
                              fontSize: 10,
                              fontFamily: 'monospace',
                              fontWeight:
                                  isActive ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),

            if (_packs.length <= 1)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, color: primary, size: 13),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '// МОИ СТИКЕРЫ: импортируйте набор из Telegram',
                        style: TextStyle(
                          color: primary.withValues(alpha: 0.55),
                          fontSize: 10,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Сетка стикеров
            Expanded(
              child: _activePack == null
                  ? const SizedBox()
                  : _activePack!.items.isEmpty
                      ? Center(
                          child: Text(
                            '// В наборе нет статичных .webp',
                            style: TextStyle(
                              color: primary.withValues(alpha: 0.5),
                              fontFamily: 'monospace',
                              fontSize: 11,
                            ),
                          ),
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.all(8),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 4,
                            crossAxisSpacing: 8,
                            mainAxisSpacing: 8,
                          ),
                          itemCount: _activePack!.items.length,
                          itemBuilder: (_, i) {
                            final item = _activePack!.items[i];
                            return GestureDetector(
                              onTap: () =>
                                  widget.onStickerSelected(item.fileUrl),
                              child: Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  color: Colors.black26,
                                ),
                                padding: const EdgeInsets.all(4),
                                child: item.isAsset
                                    ? Image.asset(
                                        item.fileUrl,
                                        fit: BoxFit.contain,
                                        errorBuilder: (_, __, ___) => Icon(
                                          Icons.broken_image,
                                          color: Colors.white24,
                                        ),
                                      )
                                    : CachedNetworkImage(
                                        imageUrl: item.fileUrl,
                                        fit: BoxFit.contain,
                                        placeholder: (_, __) => Center(
                                          child: CircularProgressIndicator(
                                            strokeWidth: 1.5,
                                            color: primary,
                                          ),
                                        ),
                                        errorWidget: (_, __, ___) => const Icon(
                                          Icons.broken_image,
                                          color: Colors.white24,
                                        ),
                                      ),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PackThumb extends StatelessWidget {
  const _PackThumb({
    required this.pack,
    required this.primary,
    required this.isLocal,
  });

  final StickerPack pack;
  final Color primary;
  final bool isLocal;

  @override
  Widget build(BuildContext context) {
    if (isLocal) {
      return Icon(Icons.auto_awesome, color: primary, size: 28);
    }
    final thumb = pack.thumbnailUrl;
    if (thumb == null || thumb.isEmpty) {
      return Icon(Icons.emoji_emotions, color: primary, size: 28);
    }
    if (thumb.startsWith('assets/')) {
      return Image.asset(thumb, width: 30, height: 30, fit: BoxFit.contain);
    }
    return CachedNetworkImage(
      imageUrl: thumb,
      width: 30,
      height: 30,
      fit: BoxFit.contain,
    );
  }
}
