# SYS//: VPN + офлайн P2P — инструкция по тестированию

## Что реализовано

| Файл | Роль |
| --- | --- |
| `lib/services/vpn_detector.dart` | VPN через свой method channel `ather/vpn` |
| `lib/services/network_service.dart` | VPN + **реальная** проверка интернета (Supabase `/auth/v1/health`, DNS-фолбэк) |
| `lib/services/p2p_controller.dart` | автозапуск/остановка nearby при `BackendHealth.degraded` |
| `lib/services/geo_limit.dart` | 500 м: GPS-Haversine → RSSI → «неизвестно» |
| `lib/services/location_service.dart` | геопозиция с кэшем 2 мин |
| `lib/screens/offline_p2p_screen.dart` | экран «нет сети → P2P» с радаром и списком |
| `lib/widgets/p2p_banner.dart` | плашка над списком чатов |
| `lib/services/p2p_offer.dart` | диалог «X рядом → отправить через P2P?» |
| `lib/services/nearby_mesh_service.dart` | `startDiscoveryAuto/stopAuto`, `peerDistance`, `sentViaP2p` |

## Почему не `flutter_vpn_detector`

Пакет `0.1.5` **не компилируется на Windows**: в `flutter_vpn_detector_plugin.cpp`
`<winsock2.h>` подключён после `<windows.h>`, из-за чего `ws2tcpip.h` падает с
`C2065 IP_MSFILTER`. Зависимость удалена, детекция сделана своим каналом:

* Android — `ConnectivityManager` + `NetworkCapabilities.TRANSPORT_VPN`;
* Windows/iOS — `MissingPluginException` → `false` (VPN на ПК не блокирует P2P).

## Логика

```
VpnDetector.isVpnActive()
        │
NetworkService._refresh()
        ├─ probe: GET /auth/v1/health (3 с) → DNS supabase.co (3 с)
        ├─ online  = reachable && !vpn
        ├─ vpn     = reachable && vpn
        └─ offline = !reachable (независимо от типа подключения)
                      │
                      └─ p2pBlockedByVpn = vpn && !reachable
BackendHealth (3 фейла подряд) → degraded
                      │
              P2pController.enable()
                      ├─ offline < 2 мин → advertiser (раздаём)
                      ├─ offline дольше  → browser   (ищем)
                      └─ затем вторая роль добивается фоном
```

VPN **не отключает** P2P: если интернет через VPN работает, nearby продолжает
работать, если уже был запущен. Если не работает — показывается предупреждение
«VPN может блокировать P2P».

## Как тестировать

### 1. VPN, который «съел» интернет
1. Включите VPN с нерабочим сервером (или включите «блокировать весь трафик»).
2. Приложение: в течение ~24 с (3 проверки × 8 с) `BackendHealth` → `degraded`.
3. Ожидаемо:
   * над списком чатов появляется плашка «Нет интернета · P2P активен»;
   * `logcat | Select-String "SYS// NET"` → `offline (vpn=true, reachable=false)`;
   * `SYS// P2P: активен как advertiser` (если были онлайн только что);
   * на экране P2P — предупреждение про VPN.
4. Выключите VPN → `online`, `SYS// P2P: остановлен (интернет вернулся)`.

### 2. VPN, который работает
1. Включите нормальный VPN.
2. Ожидаемо: `SYS// NET: vpn (vpn=true, reachable=true)` — приложение работает
   в облаке, P2P **не** стартует, если не был активен.

### 3. 500 метров
* **С GPS (точно).** Два устройства, у обоих выдано разрешение на локацию.
  В `hello` уходят координаты, в логах: `SYS// GEO: <id> ~<N> м (gps)`.
  В шапке офлайн-чата — «P2P · лимит 500 м», над сообщениями — предупреждение,
  если `N > 500`.
* **Без GPS (RSSI).** Платформа `nearby_connections` **не отдаёт RSSI** —
  поле `rssi` в handshake сейчас всегда `null`. Код готов: если появится
  (Android Wi-Fi Direct / нативная доработка), порог `-80 dBm` ≈ 500 м.
* **Совсем без данных.** Показывается «расстояние неизвестно», соединение
  **не блокируется** — как и требовалось, чтобы не терять связь из-за
  ложного срабатывания.

### 4. Очередь и дедупликация
1. Отправьте сообщение в обычный чат без сети → попадает в `OfflineQueueService`.
2. Если рядом есть пир, `P2pOffer.ask` предложит «Через P2P».
3. После отправки сообщение сохраняется с `sent_via_p2p = 1`
   (SQLite schema v5), и `OfflineQueueService._status` возвращает `sent`,
   поэтому при появлении сети дубля в облако не будет.
4. При возврате интернета `onRecovered` → `syncPendingMessages()` +
   `pullRelayMessages()`.

## Проверки, которые уже прошли

* `flutter analyze` — **0 ошибок** (96 info/warning по всему проекту, были и до правок).
* `flutter build apk --release --split-per-abi` — собрано (arm64 34.4 МБ).
* `flutter build windows` — собрано: `build\windows\x64\runner\Release\ather_messenger.exe`.
* Схема БД поднята до v5 с `ALTER TABLE messages ADD COLUMN sent_via_p2p`.
