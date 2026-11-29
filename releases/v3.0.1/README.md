# Ather Messenger Beta 3.0.1 — бинарные сборки

Артефакты этой версии приложены к GitHub Release:
**[v3.0.1-beta](https://github.com/ilito12/Aether-messenger/releases/tag/v3.0.1-beta)**

| Файл | Размер | SHA-256 |
|------|--------|---------|
| `ather_v3.0.1_arm64.apk` | 38 419 948 B | `98c6c3e2ac61bb52dfe6f50e3c72f7c78f4e274b4ee96ff9f05337203d059626` |
| `ather_v3.0.1_armeabi.apk` | 35 010 656 B | `b2eaf156e1ef0f64f81c9e020d46dfabde6400efc950ec790686363da9707a0e` |
| `ather_v3.0.1_x86_64.apk` | 41 188 836 B | `e572fe936adb828d3ee9334d22c1effe5f42e070233a958e91a28fd18073aa83` |
| `ather_v3.0.1_windows.zip` | 20 435 995 B | `86af26484d08bfdc129bfec5f86b92adbe72056cbbbcf15b28364c6f8fcbfa97` |

Прямые ссылки на GitHub Release:

- https://github.com/ilito12/Aether-messenger/releases/download/v3.0.1-beta/ather_v3.0.1_arm64.apk
- https://github.com/ilito12/Aether-messenger/releases/download/v3.0.1-beta/ather_v3.0.1_armeabi.apk
- https://github.com/ilito12/Aether-messenger/releases/download/v3.0.1-beta/ather_v3.0.1_x86_64.apk
- https://github.com/ilito12/Aether-messenger/releases/download/v3.0.1-beta/ather_v3.0.1_windows.zip

Зеркало APK (Supabase Storage):

- https://xafgeschfbsowypcchjv.supabase.co/storage/v1/object/public/apk/ather_v3.0.1_arm64.apk
- https://xafgeschfbsowypcchjv.supabase.co/storage/v1/object/public/apk/ather_v3.0.1_armeabi.apk
- https://xafgeschfbsowypcchjv.supabase.co/storage/v1/object/public/apk/ather_v3.0.1_x86_64.apk

Сборка:

```bash
flutter build apk --release --split-per-abi
flutter build windows --release
```

Windows: распаковать архив и запустить `ather_messenger.exe`.
