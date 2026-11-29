// SYS//: Папки чатов (как в Telegram) + системные фильтры.
//
// Папка — пользовательская категория: имя, эмодзи и список chat_id.
// Один чат может состоять в нескольких папках. Системные папки («Все»,
// «Личные», группы, каналы, непрочитанные, боты, избранное) не хранятся в БД —
// они вычисляются на клиенте.
class ChatFolder {
  final String id;
  final String name;
  final String icon;
  final int position;
  final List<String> chatIds;

  const ChatFolder({
    required this.id,
    required this.name,
    this.icon = '📁',
    this.position = 0,
    this.chatIds = const [],
  });

  ChatFolder copyWith({
    String? name,
    String? icon,
    int? position,
    List<String>? chatIds,
  }) =>
      ChatFolder(
        id: id,
        name: name ?? this.name,
        icon: icon ?? this.icon,
        position: position ?? this.position,
        chatIds: chatIds ?? this.chatIds,
      );

  factory ChatFolder.fromRow(Map<String, dynamic> row, List<String> chatIds) {
    return ChatFolder(
      id: row['id']?.toString() ?? '',
      name: row['name']?.toString() ?? 'Папка',
      icon: row['icon']?.toString() ?? '📁',
      position: (row['position'] as num?)?.toInt() ?? 0,
      chatIds: chatIds,
    );
  }
}

/// Системная папка: ключ → подпись → предикат.
class SystemFolder {
  final String key;
  final String label;
  final String icon;

  const SystemFolder(this.key, this.label, this.icon);

  static const all = 'all';
  static const private = 'private';
  static const groups = 'groups';
  static const channels = 'channels';
  static const unread = 'unread';
  static const favorites = 'favorites';
  static const bots = 'bots';

  static const List<SystemFolder> defaults = [
    SystemFolder(all, 'Все', '💬'),
    SystemFolder(private, 'Личные', '👤'),
    SystemFolder(groups, 'Группы', '👥'),
    SystemFolder(channels, 'Каналы', '📢'),
    SystemFolder(unread, 'Непрочитанные', '🔵'),
    SystemFolder(bots, 'Боты', '🤖'),
    SystemFolder(favorites, 'Избранное', '⭐'),
  ];

  /// Совпадает ли чат с системным фильтром.
  static bool matches(
    String key,
    Map<String, dynamic> chat, {
    required String userId,
  }) {
    final type = chat['type']?.toString() ?? 'direct';
    switch (key) {
      case all:
        return true;
      case private:
        return type == 'direct';
      case groups:
        return type == 'group';
      case channels:
        return type == 'channel';
      case unread:
        return ((chat['unread_count'] as num?)?.toInt() ?? 0) > 0;
      case bots:
        return chat['is_bot'] == true;
      case favorites:
        return chat['chat_id']?.toString() == userId;
      default:
        return true;
    }
  }
}
