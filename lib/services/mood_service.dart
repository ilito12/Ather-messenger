import 'dart:async';
import 'package:flutter/material.dart';

enum DayMood { morning, day, evening, night }

class MoodService {
  static final StreamController<DayMood> _moodController = StreamController<DayMood>.broadcast();
  static Timer? _timer;

  static Stream<DayMood> get stream => _moodController.stream;

  static DayMood get currentMood {
    final hour = DateTime.now().hour;
    if (hour >= 6 && hour < 12) return DayMood.morning;
    if (hour >= 12 && hour < 18) return DayMood.day;
    if (hour >= 18 && hour < 23) return DayMood.evening;
    return DayMood.night;
  }

  static void init() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 15), (_) {
      _moodController.add(currentMood);
    });
  }

  static List<Color> getColorsForMood(DayMood mood) {
    switch (mood) {
      case DayMood.morning:
        return [const Color(0xFF00FFCC), const Color(0xFF003322)];
      case DayMood.day:
        return [const Color(0xFF00FF66), const Color(0xFF0B140B)];
      case DayMood.evening:
        return [const Color(0xFFFF6600), const Color(0xFF220A00)];
      case DayMood.night:
        return [const Color(0xFF0088FF), const Color(0xFF020814)];
    }
  }

  static void dispose() {
    _timer?.cancel();
    _moodController.close();
  }
}