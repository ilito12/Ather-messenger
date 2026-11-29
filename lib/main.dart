import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:app_links/app_links.dart';
import 'package:win32_registry/win32_registry.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ather_messenger/constants/env.dart';
import 'package:ather_messenger/config/supabase.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/services/notification_service.dart';
import 'package:ather_messenger/services/lock_service.dart';
import 'package:ather_messenger/services/deeplink_service.dart';
import 'package:ather_messenger/services/security_service.dart';
import 'package:ather_messenger/services/feature_flags_service.dart';
import 'package:ather_messenger/services/analytics_service.dart';
import 'package:ather_messenger/services/impersonation_service.dart';
import 'package:ather_messenger/services/presence_service.dart';
import 'package:ather_messenger/services/ban_service.dart';
import 'package:ather_messenger/services/update_service.dart';
import 'package:ather_messenger/widgets/update_banner.dart';
import 'package:ather_messenger/services/share_intent_service.dart';
import 'package:ather_messenger/screens/share_target_screen.dart';
import 'package:ather_messenger/screens/auth_screen.dart';
import 'package:ather_messenger/screens/account_picker_screen.dart';
import 'package:ather_messenger/services/account_manager.dart';
import 'package:ather_messenger/screens/ban_screen.dart';
import 'package:ather_messenger/screens/dialogs_screen.dart';
import 'package:ather_messenger/screens/profile_setup_screen.dart';
import 'package:ather_messenger/screens/lock_screen.dart';
import 'package:ather_messenger/screens/whats_new_screen.dart';
import 'package:ather_messenger/screens/terms_shield_screen.dart';
import 'package:ather_messenger/screens/splash_screen.dart';
import 'package:ather_messenger/screens/onboarding_screen.dart';
import 'package:ather_messenger/widgets/offline_banner.dart';
import 'package:ather_messenger/widgets/relay_status_banner.dart';
import 'package:ather_messenger/widgets/impersonation_banner.dart';

import 'package:ather_messenger/core/globals.dart';
import 'package:ather_messenger/core/network/backend_health.dart';
import 'package:ather_messenger/services/offline_queue_service.dart';
import 'package:ather_messenger/services/ghost_mode.dart';
import 'package:ather_messenger/services/network_service.dart';
import 'package:ather_messenger/services/p2p_controller.dart';
import 'package:ather_messenger/models/circle_style.dart';
import 'package:ather_messenger/screens/custom_shape_drawer.dart';
export 'package:ather_messenger/core/globals.dart' show navigatorKey;

StreamSubscription<Uri>? _deepLinkSubscription;

const bool isBetaClosed = false;
final DateTime betaReleaseDate = DateTime(2026, 9, 11, 0, 0, 0);

const String kTgDevRedirect =
    'https://ilito12.github.io/ather-landing/go/tg-dev';
const String kTgProjectRedirect =
    'https://ilito12.github.io/ather-landing/go/tg-project';

// ✅ ОБЯЗАТЕЛЬНЫЙ ОБРАБОТЧИК ДЛЯ ФОНОВЫХ ПУШЕЙ
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  if (kDebugMode) {
    debugPrint('SYS//: BG push received: ${message.messageId}');
    debugPrint('SYS//: BG data: ${message.data}');
  }
}

// ✅ СОЗДАНИЕ КАНАЛА УВЕДОМЛЕНИЙ (Android 8+)
Future<void> _createNotificationChannel() async {
  if (kIsWeb || !Platform.isAndroid) return;

  const AndroidNotificationChannel channel = AndroidNotificationChannel(
    'ather_chat_messages', // ID должен совпадать с тем, что в send-push и манифесте
    'Сообщения Ather',
    description: 'Уведомления о новых сообщениях',
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
  );

  final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
      FlutterLocalNotificationsPlugin();

  await flutterLocalNotificationsPlugin
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(channel);
}

/// ✅ ПРЯМАЯ ЗАПИСЬ ТОКЕНА В SUPABASE (без NotificationService)
Future<void> _saveTokenToSupabase(String token, String userId) async {
  try {
    final supabase = Supabase.instance.client;
    final platform = kIsWeb
        ? 'web'
        : Platform.isAndroid
            ? 'android'
            : Platform.isIOS
                ? 'ios'
                : 'unknown';

    // Уникальный индекс — (user_id, fcm_token).
    await supabase.from('fcm_tokens').upsert({
      'user_id': userId,
      'fcm_token': token,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      'platform': platform,
    }, onConflict: 'user_id,fcm_token').timeout(const Duration(seconds: 10));
    debugPrint('SYS//: FCM token SAVED to DB for user $userId');
  } catch (e) {
    debugPrint('SYS//: ERROR saving FCM token: $e');
  }
}

void main() {
  // SYS//: всё приложение живёт внутри зоны — любое необработанное
  // исключение (в т.ч. при инициализации) показывает экран ошибки,
  // а не оставляет чёрный экран.
  runZonedGuarded(
    () {
      WidgetsFlutterBinding.ensureInitialized();

      // В release не светим отладку в logcat: там бывают токены,
      // идентификаторы чатов и расшифрованные тексты.
      if (kReleaseMode) {
        debugPrint = (String? message, {int? wrapWidth}) {};
      }

      FlutterError.onError = (details) {
        FlutterError.presentError(details);
        debugPrint('SYS// FLUTTER: ${details.exceptionAsString()}');
      };

      PlatformDispatcher.instance.onError = (error, stack) {
        debugPrint('SYS// ASYNC: $error');
        return true;
      };

      runApp(const AtherRoot());
    },
    (error, stack) {
      debugPrint('SYS// ZONE: $error');
      runApp(FatalErrorScreen(message: error.toString()));
    },
  );
}

/// SYS//: корневой виджет. Показывает анимированный сплэш, пока идёт
/// инициализация, затем приложение или экран ошибки с «Повторить».
class AtherRoot extends StatefulWidget {
  const AtherRoot({super.key});

  @override
  State<AtherRoot> createState() => _AtherRootState();
}

class _AtherRootState extends State<AtherRoot> {
  Widget? _app;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    if (!_loading) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final app = await _bootstrapApp();
      if (!mounted) return;
      setState(() {
        _app = app;
        _loading = false;
      });
    } catch (e, st) {
      debugPrint('SYS// BOOT: $e\n$st');
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const AtherSplashScreen();
    if (_error != null) {
      return StartupErrorScreen(message: _error!, onRetry: _boot);
    }
    return _app ?? const AtherSplashScreen();
  }
}

/// SYS//: вся инициализация. Возвращает готовое дерево приложения.
Future<Widget> _bootstrapApp() async {
  Env.assertConfigured();

  registerWindowsProtocol();

  // SYS//: Supabase не должен блокировать запуск. При VPN/блокировках
  // инициализация может зависнуть — ограничиваем ожидание.
  var initOk = false;
  // SYS//: две попытки с коротким таймаутом — VPN/мобильная сеть часто
  // «просыпается» со второго раза.
  for (var attempt = 1; attempt <= 2 && !initOk; attempt++) {
    try {
      await SupabaseConfig.initialize().timeout(const Duration(seconds: 8));
      initOk = true;
    } catch (e) {
      final text = e.toString().toLowerCase();
      if (text.contains('already') || text.contains('initialized')) {
        initOk = true;
      } else {
        debugPrint('SYS// INIT: supabase attempt $attempt failed: $e');
        if (attempt < 2) {
          await Future.delayed(const Duration(milliseconds: 700));
        }
      }
    }
  }

  if (!initOk) {
    throw StateError(
      'Нет связи с сервером. Проверьте интернет или VPN и нажмите «Повторить».',
    );
  }

  BackendHealth.instance.start(
    supabaseUrl: Env.supabaseUrl,
    apiKey: Env.supabaseAnonKey,
    onRecovered: () async {
      // 1. Досылаем локальную очередь в облако.
      await OfflineQueueService.syncPendingMessages();
      // 2. Подтягиваем копии, накопленные на домашнем relay.
      await OfflineQueueService.pullRelayMessages();
    },
  );

  // SYS//: реальная доступность интернета с учётом VPN. connectivity_plus
  // не гарантирует прохождение трафика, поэтому проверяем запросом.
  unawaited(NetworkService.instance.start());

  // SYS//: автопереключение в P2P, когда облако недоступно.
  P2pController.instance.start(
    userName: Supabase.instance.client.auth.currentUser?.userMetadata?['username']
            ?.toString() ??
        'Ather',
  );

  // Мгновенная реакция на появление сети (connectivity_plus):
  // BackendHealth ждёт своего пинг-цикла, а этот слушатель дергает
  // очередь сразу же, как только Wi-Fi/LTE снова доступен.
  OfflineQueueService.initNetworkListener();

  await ImpersonationService.checkRestore();

  if (!kIsWeb && !Platform.isWindows) {
    try {
      await Firebase.initializeApp();

      // 1. Создаем канал ДО регистрации обработчиков
      await _createNotificationChannel();

      // 2. Регистрируем обработчик ДО инициализации уведомлений
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

      // 3. Запрашиваем разрешение на уведомления (Android 13+)
      await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      // 4. Инициализируем сервис (для отображения локальных пушек)
      await NotificationService.initialize();

      // 5. ✅ СЛУШАЕМ ОБНОВЛЕНИЕ ТОКЕНА И СРАЗУ ПИШЕМ В БАЗУ
      FirebaseMessaging.instance.onTokenRefresh.listen((newToken) async {
        final uid = Supabase.instance.client.auth.currentUser?.id;
        if (uid != null) {
          debugPrint('SYS//: FCM token refreshed. Saving...');
          await _saveTokenToSupabase(newToken, uid);
        }
      });
    } catch (e) {
      debugPrint('SYS//: Ошибка инициализации Firebase: $e');
    }
  }

  unawaited(FeatureFlagsService.init());
  unawaited(AnalyticsService.init());
  unawaited(CircleStyleStore.load());
  unawaited(GhostMode.load());
  unawaited(CustomShapeStore.load());

  unawaited(NotificationService.processPendingReplies());
  unawaited(NotificationService.processPendingReactions());

  unawaited(initDeepLinks());

  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => ThemeProvider()),
    ],
    child: const MyApp(),
  );
}

Future<void> initDeepLinks() async {
  final appLinks = AppLinks();
  try {
    final initialUri = await appLinks.getInitialLink();
    if (initialUri != null) {
      unawaited(_handleAuthUri(initialUri));
    }
  } catch (e) {
    debugPrint('SYS//: Ошибка получения стартовой ссылки: $e');
  }

  _deepLinkSubscription?.cancel();
  _deepLinkSubscription = appLinks.uriLinkStream.listen(
    (uri) => unawaited(_handleAuthUri(uri)),
    onError: (err) => debugPrint('SYS//: Ошибка DeepLink стрима: $err'),
  );
}

Future<void> _handleAuthUri(Uri uri) async {
  final uriString = uri.toString();

  if (uriString.startsWith('io.supabase.athermessenger://login-callback') ||
      uriString.contains('access_token=') ||
      uriString.contains('code=')) {
    try {
      await Supabase.instance.client.auth.getSessionFromUrl(uri).timeout(
            const Duration(seconds: 12),
          );
    } catch (e) {
      debugPrint('SYS//: Ошибка обработки OAuth редиректа: $e');
    }
    return;
  }

  if (uri.scheme == 'ather') {
    await DeepLinkService.handle(uri);
  }
}

void registerWindowsProtocol() {
  if (kIsWeb || !Platform.isWindows) return;
  const scheme = 'io.supabase.athermessenger';
  final appPath = Platform.resolvedExecutable;

  try {
    final key = Registry.currentUser.createKey('Software\\Classes\\$scheme');
    key.createValue(RegistryValue(
        '', RegistryValueType.string, 'URL:Ather Messenger Protocol'));
    key.createValue(
        RegistryValue('URL Protocol', RegistryValueType.string, ''));
    final shellKey = Registry.currentUser
        .createKey('Software\\Classes\\$scheme\\shell\\open\\command');
    shellKey.createValue(
        RegistryValue('', RegistryValueType.string, '"$appPath" "%1"'));
  } catch (e) {
    debugPrint('SYS//: Ошибка регистрации реестра Windows: $e');
  }

  try {
    final key2 = Registry.currentUser.createKey('Software\\Classes\\ather');
    key2.createValue(
        RegistryValue('', RegistryValueType.string, 'URL:Ather Deep Link'));
    key2.createValue(
        RegistryValue('URL Protocol', RegistryValueType.string, ''));
    final shellKey2 = Registry.currentUser
        .createKey('Software\\Classes\\ather\\shell\\open\\command');
    shellKey2.createValue(
        RegistryValue('', RegistryValueType.string, '"$appPath" "%1"'));
  } catch (e) {
    debugPrint('SYS//: Ошибка регистрации ather:// : $e');
  }
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});
  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  bool _isRussian = true;
  DateTime? _lastAuthTransition;
  bool _isCheckingProfile = false;
  bool _hasNavigated = false;
  StreamSubscription<AuthState>? _authSubscription;
  Timer? _fallbackTimer;
  Timer? _sessionCheckTimer;

  /// SYS//: cold start with saved accounts — автовход запрещён,
  /// показываем AccountPickerScreen и ждём выбора пользователя.
  bool _pickerMode = false;

  /// SYS//: решение один раз за запуск: есть ли сохранённые аккаунты.
  late final Future<bool> _hasSavedAccounts = _decidePickerMode();

  Future<bool> _decidePickerMode() async {
    try {
      final manager = AccountManager();
      await manager.init();
      return manager.accounts.isNotEmpty;
    } catch (e) {
      debugPrint('SYS// BOOT: picker decision failed: $e');
      return false;
    }
  }

  bool _isLocked = false;
  bool _lockInitialized = false;

  int _bootStage = 0;

  void _toggleLanguage() {
    setState(() => _isRussian = !_isRussian);
  }

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final enabled = await LockService.isEnabled();
      if (!mounted) return;
      setState(() {
        _isLocked = enabled;
        _lockInitialized = true;
      });
    });

    _fallbackTimer = Timer(const Duration(seconds: 15), () {
      if (_bootStage != 2) return;
      if (_hasNavigated || !mounted) return;
      // SYS//: при выборе аккаунта сами не уходим в диалоги.
      if (_pickerMode) return;

      final session = Supabase.instance.client.auth.currentSession;
      if (session != null) {
        unawaited(_navigateToApp(DialogsScreen(
          isRussian: _isRussian,
          onLanguageToggle: _toggleLanguage,
        )));
      } else {
        _navigateToScreen(const TermsShieldScreen());
      }
    });

    _authSubscription =
        Supabase.instance.client.auth.onAuthStateChange.listen((data) async {
      // SYS//: при старте с сохранёнными аккаунтами сами не входим —
      // выбор делает AccountPickerScreen. Иначе initialSession увёл бы
      // сразу в DialogsScreen последнего аккаунта.
      if (data.event == AuthChangeEvent.initialSession ||
          data.event == AuthChangeEvent.signedIn) {
        if (await _hasSavedAccounts) {
          final session = data.session;
          if (session != null) {
            PresenceService().init();
            if (!kIsWeb && !Platform.isWindows) {
              try {
                final token = await FirebaseMessaging.instance.getToken();
                if (token != null) {
                  await _saveTokenToSupabase(token, session.user.id);
                }
              } catch (e) {
                debugPrint('SYS//: picker FCM token error: $e');
              }
            }
            if (!ImpersonationService.isActive) {
              unawaited(SecurityService.registerSession(
                alert: data.event == AuthChangeEvent.signedIn,
              ));
            }
          }
          return; // навигацию выполняет AccountPickerScreen
        }
      }

      // SYS//: пока открыт выбор аккаунта, локальный signOut (тихий вход)
      // не должен уводить на экран условий.
      if (_pickerMode && data.event == AuthChangeEvent.signedOut) return;

      final now = DateTime.now();
      if (_lastAuthTransition != null &&
          now.difference(_lastAuthTransition!) <
              const Duration(milliseconds: 1000)) {
        return;
      }
      _lastAuthTransition = now;

      if (data.event == AuthChangeEvent.signedIn ||
          data.event == AuthChangeEvent.signedOut) {
        _hasNavigated = false;
      }

      final session = data.session;
      if (data.event == AuthChangeEvent.signedIn ||
          data.event == AuthChangeEvent.initialSession) {
        if (session != null) {
          PresenceService().init();

          // ✅ ПРИ ВХОДЕ ПОЛУЧАЕМ ТОКЕН И ПИШЕМ В БАЗУ
          if (!kIsWeb && !Platform.isWindows) {
            try {
              final token = await FirebaseMessaging.instance.getToken();
              if (token != null) {
                debugPrint('SYS//: Got fresh FCM token on login');
                await _saveTokenToSupabase(token, session.user.id);
              }
            } catch (e) {
              debugPrint('SYS//: Error getting FCM token: $e');
            }
          }

          if (!ImpersonationService.isActive) {
            unawaited(SecurityService.registerSession(
              alert: data.event == AuthChangeEvent.signedIn,
            ));
          }
          await _checkAccessAndNavigate(session);
        } else if (data.event == AuthChangeEvent.initialSession) {
          _navigateToScreen(const TermsShieldScreen());
        }
      } else if (data.event == AuthChangeEvent.signedOut) {
        PresenceService().dispose();
        _navigateToScreen(const TermsShieldScreen());
      } else if (data.event == AuthChangeEvent.tokenRefreshed) {
        debugPrint('SYS//: Token refreshed successfully');
      }
    });

    _sessionCheckTimer = Timer.periodic(const Duration(minutes: 3), (_) {
      _validateSession(silent: true);
      // SYS//: бан, выданный во время сессии, применяем без перезапуска.
      final uid = Supabase.instance.client.auth.currentUser?.id;
      if (uid != null) unawaited(_guardBan(uid, force: true));
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      LockService.isEnabled().then((e) {
        if (e && mounted && !_isLocked) {
          setState(() => _isLocked = true);
        }
      });
      PresenceService().updateLastSeen();
    }
    if (state == AppLifecycleState.resumed) {
      PresenceService().init();
      NotificationService.processPendingReplies();
      NotificationService.processPendingReactions();
      unawaited(SecurityService.heartbeat());
      unawaited(AnalyticsService.flush());
      unawaited(FeatureFlagsService.refresh());
      _validateSession(silent: true);
      final resumeUid = Supabase.instance.client.auth.currentUser?.id;
      if (resumeUid != null) unawaited(_guardBan(resumeUid, force: true));

      // ✅ Если приложение вернулось из фона - обновляем токен на всякий случай
      if (!kIsWeb && !Platform.isWindows) {
        FirebaseMessaging.instance.getToken().then((token) {
          final uid = Supabase.instance.client.auth.currentUser?.id;
          if (token != null && uid != null) {
            _saveTokenToSupabase(token, uid);
          }
        });
      }
    }
  }

  Future<void> _afterSplash() async {
    final needOnboarding = await OnboardingScreen.shouldShow();
    if (!mounted) return;
    if (needOnboarding) {
      setState(() => _bootStage = 1);
    } else {
      setState(() => _bootStage = 2);
      await _checkInitialSession();
      _scheduleUpdateCheck();
      _initShareIntent();
    }
  }

  Future<void> _afterOnboarding() async {
    if (!mounted) return;
    setState(() => _bootStage = 2);
    await _checkInitialSession();
    _scheduleUpdateCheck();
    _initShareIntent();
  }

  /// Показывает BottomSheet обновления после первой отрисовки основного UI.
  void _scheduleUpdateCheck() {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final ctx = navigatorKey.currentContext;
      if (ctx == null) return;

      // Новый сервис версий (app_versions + last_seen_app_version).
      // SYS//: единственный источник правды — UpdateService.
      // UpdateChecker (legacy) больше не вызывается: он мог показать окно
      // поверх только что установленного APK.
      final info = await UpdateService.check();
      if (info == null) return;
      if (!mounted) return;
      await UpdateBanner.show(ctx, info, blocking: info.isMandatory);
    });
  }

  bool _shareInit = false;

  void _initShareIntent() {
    if (_shareInit) return;
    _shareInit = true;

    ShareIntentService.init();
    ShareIntentService.stream.listen(_openSharedContent);

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final initial = await ShareIntentService.getInitial();
      if (initial != null) _openSharedContent(initial);
    });
  }

  void _openSharedContent(SharedContent content) {
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    nav.push(
      MaterialPageRoute(
        builder: (_) => ShareTargetScreen(content: content),
      ),
    );
  }

  Future<void> _checkInitialSession() async {
    try {
      await Future.delayed(const Duration(milliseconds: 200));
      if (!mounted) return;

      // SYS//: холодный старт — если есть сохранённые аккаунты, никогда
      // не входим сами. Завершаем текущую сессию локально и показываем
      // экран выбора аккаунта.
      final manager = AccountManager();
      await manager.init();
      if (!mounted) return;

      if (manager.accounts.isNotEmpty) {
        _pickerMode = true;
        if (!mounted) return;
        _hasNavigated = false;
        _navigateToScreen(const AccountPickerScreen());
        _scheduleUpdateCheck();
        _initShareIntent();
        return;
      }

      final isValid = await _validateSession(silent: true);
      if (!isValid) return;

      final session = Supabase.instance.client.auth.currentSession;
      if (session != null) {
        PresenceService().init();

        // ✅ ПРИ СТАРТЕ ПРИЛОЖЕНИЯ ТОЖЕ ОБНОВЛЯЕМ ТОКЕН
        if (!kIsWeb && !Platform.isWindows) {
          try {
            final token = await FirebaseMessaging.instance.getToken();
            if (token != null) {
              await _saveTokenToSupabase(token, session.user.id);
            }
          } catch (e) {
            debugPrint('SYS//: Error getting FCM token on start: $e');
          }
        }

        await _checkAccessAndNavigate(session);
      } else {
        _navigateToScreen(const TermsShieldScreen());
      }
    } catch (e) {
      debugPrint('SYS//: Ошибка проверки стартовой сессии: $e');
      if (mounted) _navigateToScreen(const TermsShieldScreen());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSubscription?.cancel();
    _fallbackTimer?.cancel();
    _sessionCheckTimer?.cancel();
    BackendHealth.instance.stop();
    super.dispose();
  }

  Future<bool> _validateSession({bool silent = false}) async {
    final client = Supabase.instance.client;
    final session = client.auth.currentSession;
    if (session == null) return false;

    try {
      final userResp =
          await client.auth.getUser().timeout(const Duration(seconds: 8));

      if (userResp.user == null) {
        return await _tryRefreshSession(client);
      }
      return true;
    } catch (e) {
      final lower = e.toString().toLowerCase();

      if (lower.contains('socket') ||
          lower.contains('connection') ||
          lower.contains('network') ||
          lower.contains('timeout') ||
          lower.contains('failed host lookup')) {
        debugPrint('SYS//: session check network error, ignoring');
        return true;
      }

      if (lower.contains('user_not_found') ||
          lower.contains('user from sub claim') ||
          lower.contains('jwt') ||
          lower.contains('invalid token') ||
          lower.contains('invalid claim') ||
          lower.contains('401') ||
          lower.contains('unauthorized') ||
          lower.contains('refresh token') ||
          lower.contains('session_not_found') ||
          lower.contains('session from session_id claim')) {
        debugPrint('SYS//: Session expired. Trying to refresh...');
        return await _tryRefreshSession(client);
      }

      debugPrint('SYS//: session check unknown error: $e');
      return true;
    }
  }

  Future<bool> _tryRefreshSession(SupabaseClient client) async {
    try {
      final response = await client.auth
          .refreshSession()
          .timeout(const Duration(seconds: 8));
      if (response.session != null) {
        debugPrint('SYS//: Token refreshed successfully!');
        return true;
      }
    } catch (e) {
      debugPrint('SYS//: Refresh failed: $e');
    }

    await _forceLogout();
    return false;
  }

  Future<void> _forceLogout() async {
    if (!mounted) return;

    try {
      await Supabase.instance.client.auth.signOut();
    } catch (e) {
      debugPrint('SYS//: signOut error (ignored): $e');
    }
    if (!mounted) return;

    PresenceService().dispose();

    try {
      final prefs = await SharedPreferences.getInstance();
      final keys =
          prefs.getKeys().where((k) => k.startsWith('cached_username_'));
      for (final k in keys) {
        await prefs.remove(k);
      }
    } catch (_) {}

    if (!mounted) return;

    if (_isLocked) {
      setState(() => _isLocked = false);
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Сессия завершена — войдите снова',
          style: TextStyle(fontFamily: 'monospace', fontSize: 12.5),
        ),
        backgroundColor: Colors.redAccent,
        duration: Duration(seconds: 3),
      ),
    );

    _hasNavigated = false;
    _navigateToScreen(const TermsShieldScreen());
  }

  void _navigateToScreen(Widget screen) {
    if (_hasNavigated) return;
    _hasNavigated = true;
    _fallbackTimer?.cancel();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      navigatorKey.currentState?.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => screen),
        (route) => false,
      );
    });
  }

  /// SYS//: принудительная замена текущего экрана (например, бан во время работы).
  void _replaceScreen(Widget screen) {
    _hasNavigated = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      navigatorKey.currentState?.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => screen),
        (route) => false,
      );
    });
  }

  /// SYS//: true, если пользователь забанен и уже показан BanScreen.
  Future<bool> _guardBan(String userId, {bool force = false}) async {
    final ban = await BanService.currentBan(userId: userId);
    if (ban == null) return false;

    final screen = BanScreen(info: ban);
    if (force) {
      _replaceScreen(screen);
    } else {
      _navigateToScreen(screen);
    }
    return true;
  }

  /// SYS//: открывает основной экран, но при смене версии — сначала
  /// «Что нового» с кнопкой «Настроить сейчас».
  Future<void> _navigateToApp(Widget app) async {
    try {
      final screen = await WhatsNewScreen.gate(app);
      if (!mounted) return;
      _navigateToScreen(screen);
    } catch (e) {
      debugPrint('SYS// WHATS NEW: gate failed: $e');
      _navigateToScreen(app);
    }
  }

  Future<void> _checkAccessAndNavigate(Session session) async {
    if (_isCheckingProfile) return;
    _isCheckingProfile = true;

    try {
      // SYS//: бан проверяем первым — он важнее онбординга и условий.
      if (await _guardBan(session.user.id)) return;

      if (isBetaClosed && DateTime.now().isBefore(betaReleaseDate)) {
        _navigateToScreen(const BetaPlugScreen());
        return;
      }

      final prefs = await SharedPreferences.getInstance();
      final acceptedTerms = prefs.getBool('accepted_terms') ?? false;
      if (!acceptedTerms) {
        _navigateToScreen(const TermsShieldScreen());
        return;
      }

      final user = session.user;
      final cachedUsername = prefs.getString('cached_username_${user.id}');

      if (cachedUsername != null && cachedUsername.trim().isNotEmpty) {
        unawaited(_navigateToApp(DialogsScreen(
          isRussian: _isRussian,
          onLanguageToggle: _toggleLanguage,
        )));
        unawaited(_verifyProfileInBackground(user.id, prefs));
        return;
      }

      await _verifyProfileAndNavigate(user.id, prefs);
    } catch (e) {
      debugPrint('SYS//: Ошибка проверки доступа: $e. Фоллбэк в диалоги.');
      unawaited(_navigateToApp(DialogsScreen(
        isRussian: _isRussian,
        onLanguageToggle: _toggleLanguage,
      )));
    } finally {
      _isCheckingProfile = false;
    }
  }

  Future<void> _verifyProfileInBackground(
      String userId, SharedPreferences prefs) async {
    try {
      // SYS//: бан мог быть выдан, пока приложение открыто.
      if (await _guardBan(userId, force: true)) return;

      final response = await Supabase.instance.client
          .from('profiles')
          .select('username')
          .eq('id', userId)
          .maybeSingle()
          .timeout(const Duration(seconds: 4));

      final username = response?['username'] as String?;
      if (username == null || username.trim().isEmpty) {
        await prefs.remove('cached_username_$userId');
      } else {
        await prefs.setString('cached_username_$userId', username);
      }
    } catch (e) {
      debugPrint('SYS//: Фоновая проверка профиля: $e');
    }
  }

  Future<void> _verifyProfileAndNavigate(
      String userId, SharedPreferences prefs) async {
    try {
      final response = await Supabase.instance.client
          .from('profiles')
          .select('username')
          .eq('id', userId)
          .maybeSingle()
          .timeout(const Duration(seconds: 2));

      final username = response?['username'] as String?;

      if (username == null || username.trim().isEmpty) {
        _navigateToScreen(const ProfileSetupScreen());
      } else {
        await prefs.setString('cached_username_$userId', username);
        await _navigateToApp(DialogsScreen(
          isRussian: _isRussian,
          onLanguageToggle: _toggleLanguage,
        ));
      }
    } catch (e) {
      debugPrint('SYS//: Таймаут проверки профиля: $e. Фоллбэк в диалоги.');
      await _navigateToApp(DialogsScreen(
        isRussian: _isRussian,
        onLanguageToggle: _toggleLanguage,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);

    if (_bootStage == 0) {
      return MaterialApp(
        navigatorKey: navigatorKey,
        debugShowCheckedModeBanner: false,
        theme: themeProvider.currentTheme,
        home: SplashScreen(onDone: _afterSplash),
      );
    }

    if (_bootStage == 1) {
      return MaterialApp(
        navigatorKey: navigatorKey,
        debugShowCheckedModeBanner: false,
        theme: themeProvider.currentTheme,
        home: OnboardingScreen(onDone: _afterOnboarding),
      );
    }

    return MaterialApp(
      navigatorKey: navigatorKey,
      title: 'Ather Messenger',
      debugShowCheckedModeBanner: false,
      theme: themeProvider.currentTheme,
      builder: (context, child) {
        final content = child ?? const SizedBox.shrink();
        return Stack(
          children: [
            RelayStatusBanner(
              primary: themeProvider.primaryColor,
              child: OfflineBanner(
                primary: themeProvider.primaryColor,
                child: content,
              ),
            ),
            if (!_lockInitialized || _isLocked)
              Positioned.fill(
                child: _lockInitialized
                    ? LockScreen(
                        onUnlocked: () => setState(() => _isLocked = false),
                      )
                    : Container(
                        color: themeProvider.backgroundColor,
                        child: Center(
                          child: CircularProgressIndicator(
                            color: themeProvider.primaryColor,
                          ),
                        ),
                      ),
              ),
            const ImpersonationBanner(),
          ],
        );
      },
      home: Scaffold(
        backgroundColor: themeProvider.backgroundColor,
        // SYS//: пока идёт проверка сессии — то же тело сплэша (без вложенного
        // MaterialApp), чтобы не было резкой смены на пустой экран.
        body: const AtherSplashBody(),
      ),
    );
  }
}

class BetaPlugScreen extends StatefulWidget {
  const BetaPlugScreen({super.key});

  @override
  State<BetaPlugScreen> createState() => _BetaPlugScreenState();
}

class _BetaPlugScreenState extends State<BetaPlugScreen> {
  Timer? _timer;
  Duration _timeLeft = Duration.zero;
  bool _isDecrypted = false;

  @override
  void initState() {
    super.initState();
    _calculateTimeLeft();
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      _calculateTimeLeft();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _calculateTimeLeft() {
    final now = DateTime.now();
    final difference = betaReleaseDate.difference(now);

    if (difference.isNegative) {
      _timer?.cancel();
      if (mounted) {
        navigatorKey.currentState?.pushAndRemoveUntil(
          MaterialPageRoute(
            builder: (_) =>
                DialogsScreen(isRussian: true, onLanguageToggle: () {}),
          ),
          (route) => false,
        );
      }
    } else {
      if (mounted) {
        setState(() {
          _timeLeft = difference;
        });
      }
    }
  }

  Future<void> _launchURL(String urlString) async {
    if (urlString.isEmpty) return;
    final Uri url = Uri.parse(urlString);
    if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
      debugPrint('SYS//: Не удалось открыть ссылку: $urlString');
    }
  }

  Future<void> _logout() async {
    await Supabase.instance.client.auth.signOut();
    if (!mounted) return;
    navigatorKey.currentState?.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const AuthScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final days = _timeLeft.inDays;
    final hours = _timeLeft.inHours % 24;
    final minutes = _timeLeft.inMinutes % 60;
    final seconds = _timeLeft.inSeconds % 60;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xBF000000),
                  Color(0x59000000),
                  Color(0xEA000000),
                ],
                stops: [0.0, 0.45, 1.0],
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          border: Border.all(color: const Color(0x9900FF66)),
                          borderRadius: BorderRadius.circular(20),
                          color: const Color(0xBF000000),
                        ),
                        child: const Text(
                          '// РЕГИСТРАЦИЯ ЗАКРЫТА',
                          style: TextStyle(
                            color: Color(0xFF00FF66),
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.2,
                            fontSize: 11,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.logout, color: Colors.redAccent),
                        tooltip: 'Выйти',
                        onPressed: _logout,
                      ),
                    ],
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        '11 СЕНТЯБРЯ',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 4,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        _isDecrypted
                            ? '${days}д ${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}'
                            : 'До релиза: $days дн.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0xFF00FF66),
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'monospace',
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF00FF66),
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          onPressed: () {
                            setState(() => _isDecrypted = !_isDecrypted);
                          },
                          child: Text(
                              _isDecrypted ? '// СВЕРНУТЬ' : '// РАСШИФРОВАТЬ'),
                        ),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 12.0),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white70,
                              side: const BorderSide(color: Color(0x6600FF66)),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            onPressed: () => _launchURL(kTgDevRedirect),
                            child: const Text(
                              'ТГК Разработчика',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white70,
                              side: const BorderSide(color: Color(0x6600FF66)),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            onPressed: () => _launchURL(kTgProjectRedirect),
                            child: const Text(
                              'ТГК Проекта',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// SYS//: анимированный сплэш — показывается, пока идёт инициализация.
class AtherSplashScreen extends StatelessWidget {
  const AtherSplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: Color(0xFF030604),
        body: AtherSplashBody(),
      ),
    );
  }
}

/// Тело сплэша без собственного `MaterialApp` — переиспользуется на этапе
/// проверки сессии, чтобы не было вложенного навигатора и мигания экрана.
class AtherSplashBody extends StatefulWidget {
  const AtherSplashBody({super.key});

  @override
  State<AtherSplashBody> createState() => _AtherSplashBodyState();
}

class _AtherSplashBodyState extends State<AtherSplashBody>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF3EE68A);

    return Center(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final v = _c.value;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Пульсирующий логотип.
              Container(
                width: 96 + 10 * v,
                height: 96 + 10 * v,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accent.withValues(alpha: 0.10 + 0.08 * v),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.35 + 0.35 * v),
                    width: 2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.10 + 0.14 * v),
                      blurRadius: 28 + 14 * v,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: const Center(
                  child: Icon(Icons.chat_bubble_outline,
                      color: accent, size: 42),
                ),
              ),
              const SizedBox(height: 26),
              const Text(
                'ATHER',
                style: TextStyle(
                  color: accent,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w900,
                  fontSize: 20,
                  letterSpacing: 6,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'MESSENGER',
                style: TextStyle(
                  color: accent.withValues(alpha: 0.45),
                  fontFamily: 'monospace',
                  fontSize: 9.5,
                  letterSpacing: 4.2,
                ),
              ),
              const SizedBox(height: 30),
              SizedBox(
                width: 132,
                height: 2,
                child: LinearProgressIndicator(
                  backgroundColor: accent.withValues(alpha: 0.12),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    accent.withValues(alpha: 0.75),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'SYS// ИНИЦИАЛИЗАЦИЯ…',
                style: TextStyle(
                  color: accent.withValues(alpha: 0.45),
                  fontFamily: 'monospace',
                  fontSize: 10,
                  letterSpacing: 1.4,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// SYS//: экран ошибки инициализации с кнопкой «Повторить».
class StartupErrorScreen extends StatelessWidget {
  final String message;
  final Future<void> Function() onRetry;

  const StartupErrorScreen({
    super.key,
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF3EE68A);

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFF030604),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.wifi_off, size: 56, color: accent),
                const SizedBox(height: 20),
                const Text(
                  'Нет связи с сервером',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Проверьте интернет или отключите VPN.\n'
                  'Локальные чаты доступны без сети.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white54,
                    fontSize: 12.5,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('ПОВТОРИТЬ'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 28,
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  message.length > 160 ? message.substring(0, 160) : message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.25),
                    fontSize: 9.5,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// SYS//: последний рубеж — фатальная ошибка вне зоны инициализации.
class FatalErrorScreen extends StatelessWidget {
  final String message;

  const FatalErrorScreen({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF3EE68A);

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFF030604),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, size: 56, color: accent),
                const SizedBox(height: 20),
                const Text(
                  'Что-то пошло не так',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  message.length > 220 ? message.substring(0, 220) : message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 11,
                    fontFamily: 'monospace',
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: () => main(),
                  icon: const Icon(Icons.restart_alt, size: 18),
                  label: const Text('ПЕРЕЗАПУСТИТЬ'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
