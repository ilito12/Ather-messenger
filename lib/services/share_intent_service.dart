import 'dart:async';

import 'package:flutter/services.dart';

class SharedContent {
  final String mimeType;
  final String? text;
  final String? filePath;

  const SharedContent({required this.mimeType, this.text, this.filePath});

  bool get hasFile => filePath != null && filePath!.isNotEmpty;
}

class ShareIntentService {
  static const MethodChannel _channel = MethodChannel('ather/share');
  static final StreamController<SharedContent> _controller =
      StreamController<SharedContent>.broadcast();

  static Stream<SharedContent> get stream => _controller.stream;

  static void init() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onShare') {
        final content = _parse(call.arguments);
        if (content != null) _controller.add(content);
      }
      return null;
    });
  }

  static Future<SharedContent?> getInitial() async {
    try {
      final data = await _channel.invokeMethod<Map>('getInitialShare');
      return data == null ? null : _parse(data);
    } catch (_) {
      return null;
    }
  }

  static SharedContent? _parse(dynamic raw) {
    if (raw is! Map) return null;
    final mime = raw['type']?.toString() ?? 'text/plain';
    final text = raw['text']?.toString();
    final path = raw['path']?.toString();
    if ((text == null || text.isEmpty) && (path == null || path.isEmpty)) {
      return null;
    }
    return SharedContent(
      mimeType: mime,
      text: text?.isEmpty == true ? null : text,
      filePath: path?.isEmpty == true ? null : path,
    );
  }
}
