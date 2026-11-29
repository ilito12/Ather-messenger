# Ather / Ilito bots — aiogram 3.32 · Bot API 10.x

| Файл | Роль |
| --- | --- |
| `botlib.py` | env, Supabase (REST/Storage), форматирование, ephemeral, кэш APK, shell |
| `ui.py` | Premium-эмодзи (`<tg-emoji>`), иконки кнопок, стикеры |
| `release_widget.py` | виджет релиза (`sendWidget` + `widget_query` → APK) |
| `version_widget.py` | виджет «проверить версию» для пользовательского бота |
| `server_bot.py` | `@servv1211_bot` — `/release`, `/backup`, `/status`, `/apk`, `/support` |
| `user_bot.py` | `@athermess_bot` — `/start`, `/get_apk`, `/updates`, `/support` |

## Bot API 10.x: что реально используется

**Виджеты.** `bot.send_widget(html=..., chat_data=..., allow_queries=True)`.
Виджет — песочница без сети, поэтому кнопка шлёт `TelegramWidget.request('download')`,
приходит `widget_query`, бот отвечает `answer_widget_query` и отправляет APK
обычным документом. Состояние (версия/размер/счётчик) живёт в `chat_data`
(≤ 1024 байт) и обновляется через `edit_message_widget_data`.

**Ephemeral.** Не отдельный метод: `send_message(..., receiver_user_id=...)`
(+ `callback_query_id`). В приватном чате параметр запрещён (`BOT_NOT_ADMIN`),
поэтому `send_ephemeral` применяет его только в группах и падает обратно в DM.

**Цитаты с форматированием.** `ReplyParameters(quote="<текст>",
quote_entities=[...])` — `quote` строка, а не bool.

### ⚠️ widgetgram не используется
`widgetgram` 0.1.1 **падает** на aiogram 3.32:
`AttributeError: property 'widget_query' of 'Dispatcher' object has no setter`
— библиотека перезаписывает нативное поле. Поэтому виджеты сделаны на
нативном API aiogram, без прослойки.

### ⚠️ sendWidget в production
Сейчас сервер отвечает `INPUT_MEDIA_WIDGET_NOT_ALLOWED` (фича ещё не включена
для аккаунта). Код это ловит и отдаёт обычную HTML-карточку — бот не падает.

## Установка (systemd)

```bash
cd ~/ather_bot
python3 -m venv venv && ./venv/bin/pip install -r aiogram/requirements.txt
cp aiogram/.env.example .env && chmod 600 .env      # вписать токены
sudo install -m 644 aiogram/ather_bot.service /etc/systemd/system/
sudo systemctl daemon-reload && sudo systemctl restart ather_bot
journalctl -u ather_bot -n 30 --no-pager
```

Юзер-бот — то же в `~/ather_user_bot` с `aiogram/ather_user_bot.service`.

## Docker

```bash
cd ~/ather_bot
cp aiogram/.env.example .env
cp aiogram/.env.example .env.user
docker compose -f aiogram/docker-compose.yml up -d --build
docker compose -f aiogram/docker-compose.yml logs -f server_bot
```

> Не держите одновременно контейнеры и systemd-юниты: Telegram вернёт
> `409 Conflict: terminated by other getUpdates request`.

## Поддержка (обращения → владельцу)

`/support` в пользовательском боте: текст → опциональное вложение → запись в
`public.support_tickets` → дублирование владельцу через серверного бота
(текст + фото/файл). Серверный бот: `/support [status]` показывает очередь,
кнопка «Закрыть» ставит `status='closed'`.

## Проверки

* `py_compile` — все 6 модулей.
* Смоук: **44/44** (эмодзи, виджеты, бэкап 12/12 таблиц, аудит, кэш APK).
* Виджеты: **12/12** (HTML 2.4 КБ / 1.1 КБ zlib, `chat_data` 364 Б, роутеры).
* Support-flow: insert → read → patch → уведомление владельцу (msg=435).
