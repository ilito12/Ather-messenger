import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ather_messenger/constants/env.dart';
import 'package:ather_messenger/services/ather_http_client.dart'; // <--- ИМПОРТ

class SupabaseConfig {
  static Future<void> initialize() async {
    await Supabase.initialize(
      url: Env.supabaseUrl,
      anonKey: Env.supabaseAnonKey,
      httpClient: AtherHttpClient(), // <--- ПОДКЛЮЧАЕМ СЕТЕВОЙ КЛИЕНТ С РЕТРАЯМИ
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: true, // <--- АВТО-ОБНОВЛЕНИЕ ТОКЕНА В ФОНЕ
      ),
    );
  }
}