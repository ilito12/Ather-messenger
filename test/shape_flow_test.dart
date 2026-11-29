// SYS//: сквозной тест формы кружка: сохранение → ключ → клип.
//
// Именно этот путь ломался на устройстве: сохранённая форма не проходила
// валидацию, messageShapeKey отдавал пресет, и в чате рисовался круг.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ather_messenger/models/circle_style.dart';
import 'package:ather_messenger/screens/custom_shape_drawer.dart';
import 'package:ather_messenger/widgets/circle_note_painter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await CustomShapeStore.clear();
    await CircleStyleStore.save(const CircleStyle(useCustomShape: true));
  });

  // Быстрый «квадрат», нарисованный на глаз: 8 точек, контур не замкнут.
  final handDrawn = <Offset>[
    const Offset(0.15, 0.15),
    const Offset(0.85, 0.12),
    const Offset(0.88, 0.5),
    const Offset(0.9, 0.88),
    const Offset(0.5, 0.86),
    const Offset(0.12, 0.9),
    const Offset(0.1, 0.5),
    const Offset(0.14, 0.2),
  ];

  test('save → messageShapeKey → clip uses the drawn contour', () async {
    final saved = await CustomShapeStore.save(handDrawn);
    expect(saved, isTrue, reason: 'быстрый контур должен сохраняться');

    final key = CustomShapeStore.messageShapeKey;
    expect(key, isNotNull);
    expect(key!.startsWith('custom:'), isTrue,
        reason: 'ключ должен быть custom, а не пресетом');

    final decoded = CustomShapeStore.decodeKey(key);
    expect(decoded, isNotNull);

    // Клип по ключу из сообщения: это уже не круг — границы вписаны внутрь.
    final clip = CircleClip(CircleShape.circle, shapeKey: key);
    final path = clip.getClip(const Size(100, 100));
    expect(path.contains(const Offset(50, 50)), isTrue);
    expect(path.getBounds().left, greaterThan(1),
        reason: 'пользовательская форма не должна совпадать с кругом');

    // Пресет «круг» (явный ключ) занимает весь бокс.
    final circle =
        CircleClip(CircleShape.circle, shapeKey: 'circle').getClip(const Size(100, 100));
    expect(circle.getBounds().left, closeTo(0, 0.5));
  });

  test('saving re-enables useCustomShape', () async {
    await CircleStyleStore.save(const CircleStyle(useCustomShape: false));
    expect(await CustomShapeStore.save(handDrawn), isTrue);
    expect(CircleStyleStore.style.value.useCustomShape, isTrue);
  });

  test('tiny contour is rejected instead of silently becoming a circle',
      () async {
    final tiny = <Offset>[
      const Offset(0.50, 0.50),
      const Offset(0.52, 0.50),
      const Offset(0.52, 0.52),
      const Offset(0.50, 0.52),
      const Offset(0.50, 0.50),
      const Offset(0.51, 0.51),
    ];
    expect(await CustomShapeStore.save(tiny), isFalse);
  });
}