<div align="center">

<img src="assets/icon/app_icon.png" width="112" alt="Ather Messenger"/>

# ATHER MESSENGER&nbsp;//&nbsp;BETA&nbsp;3.0.1

**Приватный мессенджер с E2EE, кружками своей формы и полным контролем над аккаунтом.**

<p>
  <a href="https://github.com/ilito12/Aether-messenger/releases/tag/v3.0.1-beta"><img alt="version" src="https://img.shields.io/badge/BETA-3.0.1-3EE68A?style=for-the-badge&labelColor=040705&logo=github&logoColor=3EE68A"></a>
  <img alt="platform" src="https://img.shields.io/badge/platform-Android%20%7C%20Windows-3EE68A?style=for-the-badge&labelColor=040705&logo=flutter&logoColor=3EE68A">
  <img alt="license" src="https://img.shields.io/badge/license-MIT-3EE68A?style=for-the-badge&labelColor=040705&logo=opensourceinitiative&logoColor=3EE68A">
  <img alt="build" src="https://img.shields.io/badge/build-3001-3EE68A?style=for-the-badge&labelColor=040705">
  <img alt="security" src="https://img.shields.io/badge/security-AES--256%2FGCM-3EE68A?style=for-the-badge&labelColor=040705">
</p>

<p>
  <a href="https://t.me/ilitochik12"><img alt="Telegram" src="https://img.shields.io/badge/Telegram-@ilitochik12-3EE68A?style=for-the-badge&labelColor=040705&logo=telegram&logoColor=3EE68A"></a>
  <a href="https://t.me/Project12root"><img alt="Channel" src="https://img.shields.io/badge/Channel-@Project12root-3EE68A?style=for-the-badge&labelColor=040705&logo=telegram&logoColor=3EE68A"></a>
</p>

`SYS// E2EE AES-256` · `SYS// SUPABASE RLS` · `SYS// FLUTTER`

</div>

<img src="docs/demo.svg" alt="Ather Messenger Beta 3.0.1 — анимация" width="100%"/>

---

## 📥 Скачать

| Платформа | Файл | Размер |
|-----------|------|--------|
| Android · arm64 (рекомендуется) | [`ather_v3.0.1_arm64.apk`](https://github.com/ilito12/Aether-messenger/releases/download/v3.0.1-beta/ather_v3.0.1_arm64.apk) | 38.4 MB |
| Android · armeabi-v7a | [`ather_v3.0.1_armeabi.apk`](https://github.com/ilito12/Aether-messenger/releases/download/v3.0.1-beta/ather_v3.0.1_armeabi.apk) | 35.0 MB |
| Android · x86_64 (эмулятор) | [`ather_v3.0.1_x86_64.apk`](https://github.com/ilito12/Aether-messenger/releases/download/v3.0.1-beta/ather_v3.0.1_x86_64.apk) | 41.2 MB |
| Windows 10/11 x64 | [`ather_v3.0.1_windows.zip`](https://github.com/ilito12/Aether-messenger/releases/download/v3.0.1-beta/ather_v3.0.1_windows.zip) | ~20 MB |

> Зеркало APK: Supabase Storage — [`arm64`](https://xafgeschfbsowypcchjv.supabase.co/storage/v1/object/public/apk/ather_v3.0.1_arm64.apk) · [`armeabi`](https://xafgeschfbsowypcchjv.supabase.co/storage/v1/object/public/apk/ather_v3.0.1_armeabi.apk) · [`x86_64`](https://xafgeschfbsowypcchjv.supabase.co/storage/v1/object/public/apk/ather_v3.0.1_x86_64.apk)

Установка Windows: распаковать архив и запустить `ather_messenger.exe`.

---

## ✨ Changelog 3.0.1

<table>
<tr>
<td width="50%" valign="top">

### 🛡 Приватность
- **Ghost Mode** — скрывает «был(а)», «печатает» и галочки прочтения.
- **Black Hole** — сообщения сгорают после прочтения.
- **Кастомные звуки** — «Ather Ping», «Matrix» и другие, с превью.
- **TTL-сообщения** — таймер жизни прямо в чате.

### 💬 Мессенджер
- **Кружки с уникальной формой** — нарисуй контур пальцем, он применится к видео.
- **Мгновенные кружки** — появляются сразу после записи, ещё до загрузки.
- **Свайп-ответы** и реакции одним тапом.
- **Группировка фото** — сетка как в Telegram.
- **Голосовые** с волной, перемоткой и авто-проигрыванием.
- **Офлайн-очередь** — сообщения досылаются сами.

</td>
<td width="50%" valign="top">

### 👤 Аккаунты
- **Сохранённые Email/Google** — без повторного ввода пароля.
- **Тихий вход** по сохранённой сессии.
- **Мультиаккаунт** — переключение профилей, уникальность email и номера.
- **Экран выбора аккаунта** при запуске (без автовхода).
- **Изоляция кэша и Realtime** по `user_id`.

### 🗂 Навигация
- **Папки** — системные («Все», «Личные», «Группы», «Каналы», «Непрочитанные») и свои.
- **Архив чатов** — свайп вправо.
- **Поиск** по имени, `@username` и номеру телефона.

</td>
</tr>
<tr>
<td width="50%" valign="top">

### 💎 Premium
- Карточки тарифов и таблица сравнения.
- Промокоды и активация без перезапуска.
- Бейджи Premium в профиле и чатах.

### 🔐 Безопасность
- **E2EE AES-256/GCM** для сообщений.
- **RLS на всех таблицах** Supabase.
- **Anti-bruteforce** + 2FA для новых устройств.
- Исправлена SQL-функция `is_root(uuid)` (ошибка `42883`).

</td>
<td width="50%" valign="top">

### 🛠 Админка
- **Impersonation** («Войти как») через `admin-action`.
- Метрики, графики активности, heartbeat сервера.
- **Feature flags** — реально применяются на клиенте.
- Модерация: баны, варны, жалобы, аудит-лог.
- Рассылки и запрос бэкапа на домашний сервер.

### 🎨 Интерфейс
- Тёмная тема, неон `#3EE68A`, моноширинный шрифт, `SYS//`-подписи.
- Экран **«Что нового»** после обновления с кнопкой «Настроить сейчас».
- Кастомизация пузырей, обоев, анимаций и формы кружков.

</td>
</tr>
</table>

---

## 🧩 Технологии

| Слой | Стек |
|------|------|
| Клиент | Flutter 3 · Dart 3 · Provider · SQLite (sqflite) |
| Backend | Supabase (Postgres, Auth, Storage, Realtime, Edge Functions) |
| Безопасность | AES-256/GCM, RLS, JWT, device fingerprint |
| Push | Firebase Cloud Messaging + локальные уведомления |
| Боты | Python 3 · aiogram 3 · Telegram Bot API |
| Сборка | Gradle (split-per-abi) · MSVC/CMake (Windows) |

---

## 🚀 Быстрый старт (разработка)

```bash
git clone https://github.com/ilito12/Aether-messenger.git
cd Aether-messenger
flutter pub get
flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
```

Сборка релиза:

```bash
flutter build apk --release --split-per-abi
flutter build windows --release
```

Проверки:

```bash
flutter analyze   # 0 errors
flutter test      # 25/25
```

---

## 📣 Сообщество

- Личный Telegram: [@ilitochik12](https://t.me/ilitochik12)
- Проектный канал: [@Project12root](https://t.me/Project12root)
- Релизы: [github.com/ilito12/Aether-messenger/releases](https://github.com/ilito12/Aether-messenger/releases)

---

<div align="center">

`SYS// ATHER MESSENGER · BETA 3.0.1 · BUILD 3001`

MIT License · 2026

</div>
