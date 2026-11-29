class ChangelogEntry {
  final int version;
  final String versionName;
  final String title;
  final String date;
  final List<ChangelogFeature> added;
  final List<ChangelogFeature> improved;
  final List<ChangelogFeature> fixed;

  const ChangelogEntry({
    required this.version,
    required this.versionName,
    required this.title,
    required this.date,
    required this.added,
    required this.improved,
    required this.fixed,
  });
}

class ChangelogFeature {
  final String icon;      // emoji или иконка
  final String title;     // короткое название
  final String description;

  const ChangelogFeature({
    required this.icon,
    required this.title,
    required this.description,
  });
}

class Changelog {
  static const List<ChangelogEntry> entries = [
    ChangelogEntry(
      version: 301,
      versionName: '3.0.1',
      title: 'Ather 3.0.1 — UX-обновление',
      date: '29 ноября 2026',
      added: [
        ChangelogFeature(
          icon: '🎨',
          title: 'Кружки с уникальной формой',
          description: 'Нарисуй свою форму пальцем — она применится к видео.',
        ),
        ChangelogFeature(
          icon: '👻',
          title: 'Ghost Mode',
          description: 'Скрой «был(а)», «печатает» и галочки прочтения.',
        ),
        ChangelogFeature(
          icon: '🔥',
          title: 'Black Hole',
          description: 'Сообщения, сгорающие сразу после прочтения.',
        ),
        ChangelogFeature(
          icon: '📁',
          title: 'Папки и Архив',
          description: 'Системные и свои папки, архив чатов — как в Telegram.',
        ),
        ChangelogFeature(
          icon: '👤',
          title: 'Сохранённые аккаунты',
          description: 'Не вводи пароль каждый раз: выбор профиля и тихий вход.',
        ),
        ChangelogFeature(
          icon: '🎧',
          title: 'Новые звуки',
          description: '«Ather Ping» и «Matrix» для уведомлений.',
        ),
      ],
      improved: [
        ChangelogFeature(
          icon: '⭕',
          title: 'Кружки без перезагрузки',
          description: 'Появляются сразу после записи, даже пока грузятся.',
        ),
        ChangelogFeature(
          icon: '🚀',
          title: 'Мгновенный вход',
          description: 'При запуске — экран выбора аккаунта без автовхода.',
        ),
      ],
      fixed: [
        ChangelogFeature(
          icon: '🛠️',
          title: 'is_root(uuid) и 42883',
          description: 'Архив и роли больше не падают из-за отсутствующей функции.',
        ),
        ChangelogFeature(
          icon: '🛡️',
          title: 'Impersonation в админке',
          description: '«Войти как» снова работает через admin-action.',
        ),
      ],
    ),
    ChangelogEntry(
      version: 3,
      versionName: '3.0',
      title: 'Ather 3.0 — Большое обновление',
      date: '9 октября 2026',
      added: [
        ChangelogFeature(
          icon: '🔔',
          title: 'Push-уведомления',
          description: 'Работают даже когда приложение закрыто. '
              'Группировка по чатам, превью сообщения.',
        ),
        ChangelogFeature(
          icon: '💬',
          title: 'Ответ из уведомления',
          description: 'Отвечай на сообщения прямо из шторки — '
              'без открытия приложения.',
        ),
        ChangelogFeature(
          icon: '🔥',
          title: 'Быстрая реакция',
          description: 'Ставь реакции на сообщения одним тапом '
              'из уведомления.',
        ),
        ChangelogFeature(
          icon: '💎',
          title: 'Ather Premium',
          description: 'Подписка с расширенными функциями. '
              'Оплата через DonateX.',
        ),
        ChangelogFeature(
          icon: '🎨',
          title: 'Кастомизация',
          description: 'Свои бабблы, радиус, прозрачность, цвета. '
              'Всё под твой стиль.',
        ),
        ChangelogFeature(
          icon: '🖼️',
          title: 'Живые обои',
          description: 'Матрица, частицы, градиент или своё фото — '
              'анимированный фон в чатах.',
        ),
        ChangelogFeature(
          icon: '⚡',
          title: 'Анимации сообщений',
          description: 'Neon Glitch, плавные слайды и пульсация. '
              'Настраивается под тебя.',
        ),
        ChangelogFeature(
          icon: '🌈',
          title: '3 темы',
          description: 'Matrix, Nothing, Google — переключай '
              'под настроение.',
        ),
        ChangelogFeature(
          icon: '🌍',
          title: 'RU / EN локализация',
          description: 'Полный перевод интерфейса на два языка.',
        ),
        ChangelogFeature(
          icon: '📡',
          title: 'Nearby Mesh',
          description: 'Находи людей рядом через Bluetooth и WiFi. '
              'Работает без интернета.',
        ),
      ],
      improved: [
        ChangelogFeature(
          icon: '🚀',
          title: 'Ускорение запуска',
          description: 'Приложение открывается на 40% быстрее.',
        ),
        ChangelogFeature(
          icon: '📥',
          title: 'Кэширование',
          description: 'Профиль и чаты грузятся мгновенно из '
              'локальной базы SQLite.',
        ),
        ChangelogFeature(
          icon: '🔒',
          title: 'E2EE шифрование',
          description: 'AES-256 для всех сообщений. Ключи только '
              'у тебя на устройстве.',
        ),
        ChangelogFeature(
          icon: '🎯',
          title: 'Группы и каналы',
          description: 'Полностью переработана логика создания '
              'и управления.',
        ),
        ChangelogFeature(
          icon: '👤',
          title: 'Профили',
          description: 'Красивые карточки, аватары, статусы '
              'и qr-коды.',
        ),
      ],
      fixed: [
        ChangelogFeature(
          icon: '🐞',
          title: 'Direct Chat',
          description: 'Теперь показывается имя собеседника, '
              'а не "Direct Chat".',
        ),
        ChangelogFeature(
          icon: '🐞',
          title: 'Каналы',
          description: 'Создаются корректно с правами автора.',
        ),
        ChangelogFeature(
          icon: '🐞',
          title: 'Тип чата',
          description: 'Правильно определяется: личный, группа, канал.',
        ),
        ChangelogFeature(
          icon: '🐞',
          title: 'Настройки',
          description: 'Применяются на всех экранах одинаково.',
        ),
        ChangelogFeature(
          icon: '🐞',
          title: 'Уведомления',
          description: 'Приходят даже при закрытом приложении, '
              'без дублей.',
        ),
        ChangelogFeature(
          icon: '🐞',
          title: 'Офлайн-очередь',
          description: 'Сообщения отправляются при возврате связи, '
              'без потерь.',
        ),
      ],
    ),
  ];

  static ChangelogEntry get latest => entries.first;

  /// SYS//: запись под строковую версию (`3.0.1`) — для экрана «Что нового».
  static ChangelogEntry? forVersionName(String name) {
    final clean = name.trim();
    for (final e in entries) {
      if (e.versionName == clean) return e;
    }
    return null;
  }

  static ChangelogEntry? byVersion(int v) {
    for (final e in entries) {
      if (e.version == v) return e;
    }
    return null;
  }
}