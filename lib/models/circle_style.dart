// SYS//: Настройки внешнего вида кружков (video notes).
// Хранится в SharedPreferences под ключом `circle_style`.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum CircleShape { circle, squircle, droplet }

enum CircleRing { neon, gold, pulse, none }

enum CircleBackground { transparent, glass, themed }

/// Какая камера открывается по умолчанию.
enum CircleCamera { front, back }

@immutable
class CircleStyle {
  final CircleShape shape;
  final CircleRing ring;
  final CircleBackground background;

  /// SYS//: использовать нарисованную пользователем форму.
  final bool useCustomShape;

  /// SYS//: камера по умолчанию для записи кружков.
  final CircleCamera defaultCamera;

  /// SYS//: авто-проигрывание кружков и ГС при открытии чата.
  final bool autoplayMedia;

  const CircleStyle({
    this.shape = CircleShape.circle,
    this.ring = CircleRing.neon,
    this.background = CircleBackground.themed,
    this.useCustomShape = true,
    this.defaultCamera = CircleCamera.front,
    this.autoplayMedia = false,
  });

  static const String prefsKey = 'circle_style';

  /// `circle:neon:themed:1:front:0`
  String encode() => [
        shape.name,
        ring.name,
        background.name,
        useCustomShape ? '1' : '0',
        defaultCamera.name,
        autoplayMedia ? '1' : '0',
      ].join(':');

  static CircleStyle decode(String? raw) {
    if (raw == null || raw.isEmpty) return const CircleStyle();
    final parts = raw.split(':');

    T pick<T extends Enum>(List<T> values, int index, T fallback) {
      if (index >= parts.length) return fallback;
      return values.firstWhere(
        (v) => v.name == parts[index],
        orElse: () => fallback,
      );
    }

    bool flag(int index, bool fallback) {
      if (index >= parts.length) return fallback;
      return parts[index] == '1';
    }

    return CircleStyle(
      shape: pick(CircleShape.values, 0, CircleShape.circle),
      ring: pick(CircleRing.values, 1, CircleRing.neon),
      background: pick(CircleBackground.values, 2, CircleBackground.themed),
      // Старые версии не содержали этих полей — оставляем включёнными.
      useCustomShape: flag(3, true),
      defaultCamera: pick(CircleCamera.values, 4, CircleCamera.front),
      autoplayMedia: flag(5, false),
    );
  }

  CircleStyle copyWith({
    CircleShape? shape,
    CircleRing? ring,
    CircleBackground? background,
    bool? useCustomShape,
    CircleCamera? defaultCamera,
    bool? autoplayMedia,
  }) =>
      CircleStyle(
        shape: shape ?? this.shape,
        ring: ring ?? this.ring,
        background: background ?? this.background,
        useCustomShape: useCustomShape ?? this.useCustomShape,
        defaultCamera: defaultCamera ?? this.defaultCamera,
        autoplayMedia: autoplayMedia ?? this.autoplayMedia,
      );

  @override
  bool operator ==(Object other) =>
      other is CircleStyle &&
      other.shape == shape &&
      other.ring == ring &&
      other.background == background &&
      other.useCustomShape == useCustomShape &&
      other.defaultCamera == defaultCamera &&
      other.autoplayMedia == autoplayMedia;

  @override
  int get hashCode => Object.hash(
        shape,
        ring,
        background,
        useCustomShape,
        defaultCamera,
        autoplayMedia,
      );
}

/// Глобальное значение + сохранение (без провайдера — читается из виджетов).
class CircleStyleStore {
  CircleStyleStore._();

  static final ValueNotifier<CircleStyle> style =
      ValueNotifier(const CircleStyle());

  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      style.value = CircleStyle.decode(prefs.getString(CircleStyle.prefsKey));
    } catch (_) {
      // SYS//: prefs недоступны — остаётся стиль по умолчанию.
    }
  }

  static Future<void> save(CircleStyle value) async {
    style.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(CircleStyle.prefsKey, value.encode());
    } catch (_) {
      // SYS//: игнорируем ошибку записи.
    }
  }
}
