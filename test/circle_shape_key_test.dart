// SYS//: форма кружка должна переживать передачу через текст сообщения.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ather_messenger/screens/custom_shape_drawer.dart';

String _encode(List<Offset> pts) {
  final bytes = Uint8List(pts.length * 2);
  for (var i = 0; i < pts.length; i++) {
    bytes[i * 2] = (pts[i].dx * 255).round().clamp(0, 255);
    bytes[i * 2 + 1] = (pts[i].dy * 255).round().clamp(0, 255);
  }
  return 'custom:${base64Url.encode(bytes).replaceAll('=', '')}';
}

void main() {
  // Квадратный контур из 12 точек.
  final square = <Offset>[
    for (var i = 0; i < 3; i++) Offset(0.1 + i * 0.4, 0.1),
    for (var i = 0; i < 3; i++) Offset(0.9, 0.1 + i * 0.4),
    for (var i = 0; i < 3; i++) Offset(0.9 - i * 0.4, 0.9),
    for (var i = 0; i < 3; i++) Offset(0.1, 0.9 - i * 0.4),
    const Offset(0.1, 0.1),
  ];

  test('custom shape key round-trips', () {
    final key = _encode(square);
    expect(key.startsWith('custom:'), isTrue);

    final decoded = CustomShapeStore.decodeKey(key);
    expect(decoded, isNotNull);
    expect(decoded!.length, square.length);
    expect(decoded.first.dx, closeTo(square.first.dx, 0.01));
    expect(decoded.last.dy, closeTo(square.last.dy, 0.01));
  });

  test('presets and garbage return null', () {
    expect(CustomShapeStore.decodeKey('circle'), isNull);
    expect(CustomShapeStore.decodeKey('squircle'), isNull);
    expect(CustomShapeStore.decodeKey('custom:'), isNull);
    expect(CustomShapeStore.decodeKey('custom:AAAA'), isNull);
    expect(CustomShapeStore.decodeKey(null), isNull);
  });

  test('degenerate line is rejected', () {
    final line = [for (var i = 0; i < 10; i++) Offset(0.5, 0.1 + i * 0.05)];
    expect(CustomShapeStore.decodeKey(_encode(line)), isNull);
  });
}