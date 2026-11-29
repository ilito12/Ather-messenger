// SYS//: проверка разбора бан-записей (без сети и Supabase).
import 'package:flutter_test/flutter_test.dart';

import 'package:ather_messenger/services/ban_service.dart';

void main() {
  group('user_roles', () {
    test('active ban has reason and deadline', () {
      final until = DateTime.now().add(const Duration(days: 3));
      final info = BanService.fromRoleRow({
        'is_banned': true,
        'ban_reason': 'Спам в публичных чатах',
        'ban_until': until.toIso8601String(),
      });

      expect(info, isNotNull);
      expect(info!.reason, 'Спам в публичных чатах');
      expect(info.isActive, isTrue);
      expect(info.until, isNotNull);
    });

    test('expired ban is not active', () {
      final info = BanService.fromRoleRow({
        'is_banned': true,
        'ban_reason': 'Старое нарушение',
        'ban_until':
            DateTime.now().subtract(const Duration(hours: 1)).toIso8601String(),
      });

      expect(info, isNotNull);
      expect(info!.isActive, isFalse);
    });

    test('no flag → no ban', () {
      expect(BanService.fromRoleRow({'is_banned': false}), isNull);
      expect(BanService.fromRoleRow(null), isNull);
    });

    test('empty reason falls back to default', () {
      final info = BanService.fromRoleRow({
        'is_banned': true,
        'ban_reason': '   ',
        'ban_until': null,
      });

      expect(info!.reason, 'Нарушение правил сообщества Ather');
      expect(info.forever, isTrue);
    });
  });

  group('user_bans', () {
    test('is_forever → no deadline', () {
      final info = BanService.fromBanRow({
        'reason': 'Мошенничество',
        'is_forever': true,
        'expires_at': null,
      });

      expect(info, isNotNull);
      expect(info!.forever, isTrue);
      expect(info.isActive, isTrue);
    });

    test('expired temporary ban is inactive', () {
      final info = BanService.fromBanRow({
        'reason': 'Флуд',
        'is_forever': false,
        'expires_at':
            DateTime.now().subtract(const Duration(minutes: 5)).toIso8601String(),
      });

      expect(info!.isActive, isFalse);
    });
  });
}