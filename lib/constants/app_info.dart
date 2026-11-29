import 'package:ather_messenger/constants/env.dart';

class AppInfo {
  static const String version = Env.appVersion;
  static const String buildNumber = '3001';
  static const String fullVersion = 'v$version (build $buildNumber)';
  static const String shortVersion = 'v3.0';
  static const String releaseDate = '2026-10-09';
  static const String releaseDateHuman = '9 октября 2026';
  static const String appName = 'Ather Messenger';
  static const String developerTelegram = 'https://ilito12.github.io/ather-landing/go/tg-dev';
  static const String projectTelegram = 'https://ilito12.github.io/ather-landing/go/tg-project';
  static const String donatexUrl = 'https://donatex.gg/donate/1l1t0';
  static const String githubUrl = 'https://github.com/ather-messenger';

  /// Увеличивать при каждом релизе с чейнджлогом
  static const int changelogVersion = 3;
}