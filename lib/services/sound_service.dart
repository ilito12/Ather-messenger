// SYS//: воспроизведение локальных звуков уведомлений.
//
// Никакой сетевой загрузки: три коротких WAV лежат в assets/sounds.
// Плеер переиспользуется, чтобы не создавать AudioPlayer на каждое сообщение.
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import 'package:ather_messenger/services/ghost_mode.dart';

class SoundService {
  SoundService._();

  static final AudioPlayer _player = AudioPlayer(playerId: 'ather_notify');
  static bool _busy = false;

  static String? _assetFor(NotificationSound sound) => switch (sound) {
        NotificationSound.standard => 'sounds/standard.wav',
        NotificationSound.atherPing => 'sounds/ather_ping.wav',
        NotificationSound.matrix => 'sounds/matrix.wav',
        NotificationSound.silent => null,
      };

  /// Проиграть выбранный звук (например, для превью в настройках).
  static Future<void> playSelected() async {
    final asset = _assetFor(GhostMode.sound.value);
    if (asset == null) return;
    await _play(asset);
  }

  /// Звук при входящем сообщении. Не чаще раза в 1.5 с, чтобы не «трещал»
  /// при пачке сообщений.
  static DateTime _lastPlayed = DateTime.fromMillisecondsSinceEpoch(0);

  static Future<void> playIncoming() async {
    final now = DateTime.now();
    if (now.difference(_lastPlayed).inMilliseconds < 1500) return;
    _lastPlayed = now;
    await playSelected();
  }

  static Future<void> _play(String asset) async {
    if (_busy) return;
    _busy = true;
    try {
      await _player.stop();
      await _player.play(AssetSource(asset));
    } catch (e) {
      debugPrint('SYS// SOUND: play error: $e');
    } finally {
      _busy = false;
    }
  }

  static Future<void> dispose() async {
    try {
      await _player.dispose();
    } catch (_) {}
  }
}
