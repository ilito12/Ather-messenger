// Sticker service: встроенный локальный пак, кэш паков и импорт из Telegram.
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ather_messenger/utils/safe_parse.dart';

class StickerPack {
  final String id;
  final String name;
  final String title;
  final String? thumbnailUrl;
  final List<StickerItem> items;

  StickerPack({
    required this.id,
    required this.name,
    required this.title,
    this.thumbnailUrl,
    required this.items,
  });

  factory StickerPack.fromJson(
    Map<String, dynamic> json, {
    List<StickerItem>? items,
  }) {
    return StickerPack(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      thumbnailUrl: json['thumbnail_url']?.toString(),
      items: items ?? const [],
    );
  }
}

class StickerItem {
  final String id;
  final String fileUrl;
  final String? emoji;
  final int position;

  StickerItem({
    required this.id,
    required this.fileUrl,
    this.emoji,
    required this.position,
  });

  /// `assets/stickers/*.webp` живут внутри APK, их не надо тянуть по сети.
  bool get isAsset =>
      fileUrl.startsWith('assets/') && !fileUrl.startsWith('assets/http');

  factory StickerItem.fromJson(Map<String, dynamic> json) {
    return StickerItem(
      id: json['id']?.toString() ?? '',
      fileUrl: json['file_url']?.toString() ?? '',
      emoji: json['emoji']?.toString(),
      position: (json['position'] as num?)?.toInt() ?? 0,
    );
  }
}

class StickerService {
  final SupabaseClient _supabase = Supabase.instance.client;
  List<StickerPack>? _cache;
  DateTime? _cacheTime;
  static const String localPackId = 'ather_local';

  static const List<String> localStickerAssets = [
    'assets/stickers/ather_01.webp',
    'assets/stickers/ather_02.webp',
    'assets/stickers/ather_03.webp',
    'assets/stickers/ather_04.webp',
    'assets/stickers/ather_05.webp',
    'assets/stickers/ather_06.webp',
    'assets/stickers/ather_07.webp',
    'assets/stickers/ather_08.webp',
  ];

  static const List<String> _localEmojis = [
    '💬', '🚀', '⭐', '🔒', '🎨', '⚡', '❤️', '✨',
  ];

  StickerPack get localPack => StickerPack(
        id: localPackId,
        name: 'ather_basics',
        title: 'Ather Basics',
        thumbnailUrl: localStickerAssets.first,
        items: [
          for (var i = 0; i < localStickerAssets.length; i++)
            StickerItem(
              id: 'local_$i',
              fileUrl: localStickerAssets[i],
              emoji: i < _localEmojis.length ? _localEmojis[i] : null,
              position: i,
            ),
        ],
      );

  Future<List<StickerPack>> loadPacks({bool forceRefresh = false}) async {
    if (!forceRefresh &&
        _cache != null &&
        _cacheTime != null &&
        DateTime.now().difference(_cacheTime!) < const Duration(minutes: 5)) {
      return _cache!;
    }

    final local = localPack;

    try {
      final uid = _supabase.auth.currentUser?.id;
      final packsRes = await _supabase
          .from('sticker_packs')
          .select('id, name, title, thumbnail_url')
          .or('is_public.eq.true,owner_id.eq.${uid ?? '00000000-0000-0000-0000-000000000000'}')
          .order('created_at', ascending: false)
          .timeout(const Duration(seconds: 15));

      final packs = (packsRes as List)
          .map(asMap)
          .whereType<Map<String, dynamic>>()
          .toList();
      if (packs.isEmpty) {
        _cache = [local];
        _cacheTime = DateTime.now();
        return _cache!;
      }

      final packIds = packs
          .map((p) => p['id']?.toString())
          .whereType<String>()
          .toList();

      final itemsRes = await _supabase
          .from('sticker_items')
          .select('id, pack_id, file_url, emoji, position')
          .inFilter('pack_id', packIds)
          .order('position', ascending: true);

      final byPack = <String, List<StickerItem>>{};
      for (final raw in (itemsRes as List)) {
        final item = asMap(raw);
        if (item == null) continue;
        final packId = item['pack_id']?.toString();
        if (packId == null) continue;
        byPack.putIfAbsent(packId, () => []).add(StickerItem.fromJson(item));
      }

      // Пустые удалённые паки не показываем: раньше публичный «Ather Basics»
      // без items выглядел как пустая вкладка.
      final remote = <StickerPack>[];
      for (final pack in packs) {
        final id = pack['id']?.toString() ?? '';
        if (id.isEmpty) continue;
        if (pack['name']?.toString() == 'ather_basics') continue; // дубль локального
        final items = byPack[id] ?? const <StickerItem>[];
        if (items.isEmpty) continue;
        remote.add(StickerPack.fromJson(pack, items: items));
      }

      _cache = [local, ...remote];
      _cacheTime = DateTime.now();
      return _cache!;
    } catch (e) {
      debugPrint('SYS// STICKER: loadPacks error: ${errorOf(e)}');
      return _cache ?? [local];
    }
  }

  Future<StickerPack?> importFromTelegram({
    required String tgUrl,
    required String chatId,
  }) async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) throw Exception('Нужно войти в аккаунт');

    try {
      final res = await _supabase.functions.invoke(
        'import-telegram-stickers',
        body: {'tg_url': tgUrl, 'chat_id': chatId},
      );

      final data = asMap(res.data) ?? const <String, dynamic>{};
      if (data['error'] != null) {
        throw Exception(errorOf(data, fallback: 'Импорт не удался'));
      }

      final packId = data['pack_id']?.toString();
      if (packId == null || packId.isEmpty) {
        throw Exception(errorOf(data, fallback: 'Сервер не вернул pack_id'));
      }
      _cache = null;
      return await getPack(packId);
    } on FunctionException catch (e) {
      // details бывает Map, String или вообще null — индексировать нельзя.
      throw Exception(
        errorOf(e.details, fallback: 'Ошибка импорта (${e.status})'),
      );
    } catch (e) {
      rethrow;
    }
  }

  Future<StickerPack?> getPack(String packId) async {
    if (packId == localPackId) return localPack;
    try {
      final packRes = await _supabase
          .from('sticker_packs')
          .select('id, name, title, thumbnail_url')
          .eq('id', packId)
          .maybeSingle();
      final pack = asMap(packRes);
      if (pack == null) return null;

      final itemsRes = await _supabase
          .from('sticker_items')
          .select('id, file_url, emoji, position')
          .eq('pack_id', packId)
          .order('position', ascending: true);

      final items = (itemsRes as List)
          .map(asMap)
          .whereType<Map<String, dynamic>>()
          .map(StickerItem.fromJson)
          .toList();

      return StickerPack.fromJson(pack, items: items);
    } catch (e) {
      debugPrint('SYS// STICKER: getPack error: ${errorOf(e)}');
      return null;
    }
  }

  Future<void> deletePack(String packId) async {
    if (packId == localPackId) return;
    try {
      await _supabase.from('sticker_packs').delete().eq('id', packId);
      _cache = null;
    } catch (e) {
      debugPrint('SYS// STICKER: deletePack error: ${errorOf(e)}');
    }
  }
}
