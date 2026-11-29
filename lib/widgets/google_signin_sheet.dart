// SYS//: Вход через Google внутри приложения (модальное окно с WebView).
//
// Раньше открывался системный браузер: пользователь уходил из Ather и мог
// не вернуться. Теперь OAuth-страница показывается в модальном sheet,
// редирект `io.supabase.athermessenger://login-callback` перехватывается
// и сессия сразу устанавливается через `getSessionFromUrl`.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:webview_flutter/webview_flutter.dart';

const String kOAuthRedirect = 'io.supabase.athermessenger://login-callback';

class GoogleSignInSheet extends StatefulWidget {
  final String authUrl;
  final Color primary;
  final Color surface;

  const GoogleSignInSheet({
    super.key,
    required this.authUrl,
    required this.primary,
    required this.surface,
  });

  /// Показывает модальное окно и возвращает `true`, если вход удался.
  static Future<bool> show(
    BuildContext context, {
    required String authUrl,
    required Color primary,
    required Color surface,
  }) async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => GoogleSignInSheet(
        authUrl: authUrl,
        primary: primary,
        surface: surface,
      ),
    );
    return result == true;
  }

  @override
  State<GoogleSignInSheet> createState() => _GoogleSignInSheetState();
}

class _GoogleSignInSheetState extends State<GoogleSignInSheet> {
  WebViewController? _web;
  bool _loading = true;
  String? _error;
  bool _handled = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.white)
        ..setNavigationDelegate(
          NavigationDelegate(
            onPageStarted: (_) {
              if (mounted) setState(() => _loading = true);
            },
            onPageFinished: (_) {
              if (mounted) setState(() => _loading = false);
            },
            onWebResourceError: (e) {
              // Ошибки загрузки сторонних ресурсов игнорируем — страница
              // Google часто грузит статику с отдельных доменов.
              if (e.isForMainFrame == true && mounted) {
                setState(() => _error = e.description);
              }
            },
            onNavigationRequest: (request) {
              return _onNavigation(request.url);
            },
          ),
        )
        ..loadRequest(Uri.parse(widget.authUrl));

      if (!mounted) return;
      setState(() => _web = controller);
    } catch (e) {
      debugPrint('SYS// OAUTH: webview init failed: $e');
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Не удалось открыть окно входа: $e';
        });
      }
    }
  }

  /// Перехват редиректа на кастомную схему.
  NavigationDecision _onNavigation(String url) {
    if (!url.startsWith(kOAuthRedirect)) {
      return NavigationDecision.navigate;
    }
    if (_handled) return NavigationDecision.prevent;
    _handled = true;

    // SYS//: сначала закрываем окно, потом обмениваем code на сессию.
    Navigator.of(context).pop(true);
    _exchange(Uri.parse(url));
    return NavigationDecision.prevent;
  }

  Future<void> _exchange(Uri uri) async {
    try {
      await Supabase.instance.client.auth
          .getSessionFromUrl(uri)
          .timeout(const Duration(seconds: 15));
      debugPrint('SYS// OAUTH: session established');
    } catch (e) {
      debugPrint('SYS// OAUTH: exchange failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = widget.primary;
    final height = MediaQuery.of(context).size.height * 0.86;

    return Container(
      height: height,
      decoration: BoxDecoration(
        color: widget.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(
          top: BorderSide(color: primary.withValues(alpha: 0.4), width: 1.5),
        ),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
            child: Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: primary.withValues(alpha: 0.12),
                  ),
                  child: Icon(Icons.g_mobiledata, color: primary, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '// ВХОД ЧЕРЕЗ GOOGLE',
                    style: TextStyle(
                      color: primary,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w700,
                      fontSize: 11.5,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white54, size: 20),
                  onPressed: () => Navigator.of(context).pop(false),
                ),
              ],
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(bottom: Radius.circular(20)),
              child: Stack(
                children: [
                  if (_web != null)
                    WebViewWidget(controller: _web!)
                  else
                    const ColoredBox(color: Colors.white),
                  if (_loading)
                    LinearProgressIndicator(
                      color: primary,
                      backgroundColor: primary.withValues(alpha: 0.12),
                    ),
                  if (_error != null)
                    ColoredBox(
                      color: widget.surface,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.error_outline, color: primary, size: 34),
                              const SizedBox(height: 12),
                              Text(
                                'Не удалось загрузить страницу входа.\n$_error',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white60,
                                  fontSize: 11.5,
                                  height: 1.5,
                                ),
                              ),
                            ],
                          ),
                        ),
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
