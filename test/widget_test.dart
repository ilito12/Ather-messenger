// SYS//: базовые смоук-тесты UI-примитивов (без Supabase и сети).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ather_messenger/services/ghost_mode.dart';
import 'package:ather_messenger/widgets/empty_state.dart';

void main() {
  testWidgets('EmptyState renders title, subtitle and action', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EmptyState(
            icon: Icons.forum_outlined,
            title: '// ИСТОРИЯ ПУСТА',
            subtitle: 'Напишите первым.',
            actionLabel: 'Написать',
            onAction: () => tapped = true,
          ),
        ),
      ),
    );

    expect(find.text('// ИСТОРИЯ ПУСТА'), findsOneWidget);
    expect(find.text('Напишите первым.'), findsOneWidget);

    await tester.tap(find.text('Написать'));
    expect(tapped, isTrue);
  });

  test('GhostMode labels are localized', () {
    expect(GhostMode.soundLabel(NotificationSound.standard), 'Стандартный');
    expect(GhostMode.soundLabel(NotificationSound.atherPing), 'Ather Ping');
    expect(GhostMode.soundLabel(NotificationSound.matrix), 'Matrix');
    expect(GhostMode.soundLabel(NotificationSound.silent), 'Тихий');
  });

  test('GhostMode defaults to off and standard sound', () {
    expect(GhostMode.enabled.value, isFalse);
    expect(GhostMode.sound.value, NotificationSound.standard);
  });
}
