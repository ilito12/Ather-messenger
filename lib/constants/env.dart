/// Централизованное чтение dart-define переменных.
///
/// Публичные значения (URL проекта, publishable key, ссылки) продублированы
/// в defaultValue — чтобы APK, собранный БЕЗ `--dart-define`, всё равно работал.
/// Секретов здесь нет: publishable key предназначен для клиента,
/// secret/service_role — никогда не попадают сюда.
class Env {
  // ─── Supabase ─────────────────────────────────────────────────────────
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://xafgeschfbsowypcchjv.supabase.co',
  );

  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_jPtLe6AmY5zu8TENcQPUzg_g9RRaLQG',
  );

  // ─── Домашний relay (LAN failover) ────────────────────────────────────
  // Пусто = relay выключен, приложение работает как обычно.
  static const String homeRelayUrl = String.fromEnvironment(
    'HOME_RELAY_URL',
    defaultValue: '',
  );

  static const String homeRelayAnonKey = String.fromEnvironment(
    'HOME_RELAY_ANON_KEY',
    defaultValue: '',
  );

  static const String homeRelayToken = String.fromEnvironment(
    'HOME_RELAY_TOKEN',
    defaultValue: '',
  );

  // ─── App ──────────────────────────────────────────────────────────────
  static const String appVersion = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: '3.0.1',
  );

  // ─── Ссылки ───────────────────────────────────────────────────────────
  static const String devTg = String.fromEnvironment(
    'DEV_TG',
    defaultValue: '@personalllaccount',
  );

  static const String projectTg = String.fromEnvironment(
    'PROJECT_TG',
    defaultValue: '@Project12root',
  );

  static const String githubUrl = String.fromEnvironment(
    'GITHUB_URL',
    defaultValue: 'https://github.com/ilito12/Aether-messenger',
  );

  // ─── Проверка конфигурации ────────────────────────────────────────────
  static void assertConfigured() {
    assert(
    supabaseUrl.isNotEmpty,
    'SUPABASE_URL не задан. Проверь dart-define или defaultValue в Env.',
    );
    assert(
    supabaseAnonKey.isNotEmpty,
    'SUPABASE_ANON_KEY не задан. Проверь dart-define или defaultValue в Env.',
    );
  }
}