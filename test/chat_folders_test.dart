// SYS//: системные папки и модель пользовательской папки.
import 'package:flutter_test/flutter_test.dart';

import 'package:ather_messenger/models/chat_folder.dart';

void main() {
  const uid = 'user-1';

  Map<String, dynamic> chat({
    String type = 'direct',
    int unread = 0,
    bool isBot = false,
    String chatId = 'chat-1',
  }) =>
      {
        'chat_id': chatId,
        'type': type,
        'unread_count': unread,
        'is_bot': isBot,
      };

  group('SystemFolder.matches', () {
    test('all matches everything', () {
      expect(SystemFolder.matches(SystemFolder.all, chat(), userId: uid), isTrue);
    });

    test('private/group/channel filters', () {
      expect(
          SystemFolder.matches(SystemFolder.private, chat(type: 'direct'),
              userId: uid),
          isTrue);
      expect(
          SystemFolder.matches(SystemFolder.private, chat(type: 'group'),
              userId: uid),
          isFalse);
      expect(
          SystemFolder.matches(SystemFolder.groups, chat(type: 'group'),
              userId: uid),
          isTrue);
      expect(
          SystemFolder.matches(SystemFolder.channels, chat(type: 'channel'),
              userId: uid),
          isTrue);
      expect(
          SystemFolder.matches(SystemFolder.channels, chat(type: 'group'),
              userId: uid),
          isFalse);
    });

    test('unread only when counter > 0', () {
      expect(
          SystemFolder.matches(SystemFolder.unread, chat(unread: 3), userId: uid),
          isTrue);
      expect(
          SystemFolder.matches(SystemFolder.unread, chat(unread: 0), userId: uid),
          isFalse);
    });

    test('bots and favorites', () {
      expect(
          SystemFolder.matches(SystemFolder.bots, chat(isBot: true), userId: uid),
          isTrue);
      expect(
          SystemFolder.matches(SystemFolder.favorites, chat(chatId: uid),
              userId: uid),
          isTrue);
      expect(
          SystemFolder.matches(SystemFolder.favorites, chat(chatId: 'x'),
              userId: uid),
          isFalse);
    });
  });

  test('ChatFolder copyWith / fromRow', () {
    final folder = ChatFolder.fromRow(
      {'id': 'f1', 'name': 'Работа', 'icon': '💼', 'position': 2},
      const ['c1', 'c2'],
    );
    expect(folder.name, 'Работа');
    expect(folder.icon, '💼');
    expect(folder.chatIds, ['c1', 'c2']);

    final renamed = folder.copyWith(name: 'Учёба', position: 0);
    expect(renamed.id, 'f1');
    expect(renamed.name, 'Учёба');
    expect(renamed.position, 0);
    expect(renamed.chatIds, ['c1', 'c2']);
  });
}