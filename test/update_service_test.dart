// SYS//: окно обновления не должно появляться без реальной новой версии.
import 'package:flutter_test/flutter_test.dart';

import 'package:ather_messenger/services/update_service.dart';

void main() {
  group('compareVersions', () {
    test('patch/minor/major ordering', () {
      expect(UpdateService.compareVersions('3.0.1', '3.0.0'), 1);
      expect(UpdateService.compareVersions('3.1.0', '3.0.9'), 1);
      expect(UpdateService.compareVersions('4.0.0', '3.99.99'), 1);
      expect(UpdateService.compareVersions('3.0.1', '3.0.1'), 0);
      expect(UpdateService.compareVersions('3.0.0', '3.0.1'), -1);
    });

    test('numeric (not lexicographic) comparison', () {
      expect(UpdateService.compareVersions('3.0.10', '3.0.9'), 1);
      expect(UpdateService.compareVersions('3.0.9', '3.0.10'), -1);
    });

    test('suffixes and build metadata are ignored', () {
      expect(UpdateService.compareVersions('3.0.1+3001', '3.0.1'), 0);
      expect(UpdateService.compareVersions('v3.0.1', '3.0.1'), 0);
      expect(UpdateService.compareVersions('3.0.1-beta', '3.0.1'), 0);
    });

    test('different segment counts', () {
      expect(UpdateService.compareVersions('3.0', '3.0.0'), 0);
      expect(UpdateService.compareVersions('3.0.0.1', '3.0'), 1);
    });
  });

  test('UpdateInfo.isNewerThan uses the same ordering', () {
    const info = UpdateInfo(
      version: '3.0.2',
      notes: '',
      isMandatory: false,
      apkUrls: {},
    );
    expect(info.isNewerThan('3.0.1'), isTrue);
    expect(info.isNewerThan('3.0.2'), isFalse);
    expect(info.isNewerThan('3.0.3'), isFalse);
  });
}