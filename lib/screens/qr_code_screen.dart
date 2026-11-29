import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../theme/app_theme.dart';

class QrCodeScreen extends StatefulWidget {
  const QrCodeScreen({super.key});

  @override
  State<QrCodeScreen> createState() => _QrCodeScreenState();
}

class _QrCodeScreenState extends State<QrCodeScreen>
    with SingleTickerProviderStateMixin {
  static const Color matrixGreen = Color(0xFF00FF66);
  static const Color matrixSurface = Color(0xFF0B140B);

  late final MobileScannerController _scannerController;
  late AnimationController _animController;
  late Animation<double> _glowAnimation;
  bool _screenOpened = false;
  bool _isProcessing = false;

  @override
  void initState() {
    super.initState();
    _scannerController = MobileScannerController();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);

    _glowAnimation = Tween<double>(begin: 0.3, end: 0.9).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _animController.dispose();
    _scannerController.dispose();
    super.dispose();
  }

  bool get _isDesktop {
    if (kIsWeb) return false;
    return Platform.isWindows || Platform.isLinux || Platform.isMacOS;
  }

  void _handleDetect(BarcodeCapture capture) {
    if (_screenOpened || _isProcessing) return;
    final List<Barcode> barcodes = capture.barcodes;
    for (final barcode in barcodes) {
      final String? rawValue = barcode.rawValue;
      if (rawValue != null && rawValue.isNotEmpty) {
        setState(() {
          _isProcessing = true;
          _screenOpened = true;
        });
        Navigator.pop(context, rawValue);
        break;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // ✅ Убран const у backgroundColor, т.к. AtherColors.background — getter
      backgroundColor: AtherColors.background,
      appBar: AppBar(
        backgroundColor: matrixSurface,
        iconTheme: const IconThemeData(color: matrixGreen),
        title: const Text(
          '// СКАНИРОВАНИЕ QR-КОДА',
          style: TextStyle(
            color: matrixGreen,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.2,
          ),
        ),
      ),
      body: Stack(
        children: [
          _isDesktop
              ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: AnimatedBuilder(
                animation: _glowAnimation,
                builder: (context, child) {
                  return Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: matrixSurface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: matrixGreen.withValues(alpha: _glowAnimation.value),
                        width: 1.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: matrixGreen.withValues(alpha: _glowAnimation.value * 0.2),
                          blurRadius: 16,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                    child: child,
                  );
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.qr_code_scanner, size: 64, color: matrixGreen),
                    const SizedBox(height: 16),
                    const Text(
                      "[ ВНИМАНИЕ: DESKTOP_PLATFORM ]",
                      style: TextStyle(color: matrixGreen, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 12),
                    // ✅ Убран const перед TextStyle (AtherColors.textMuted — getter)
                    Text(
                      "Камера доступна только на мобильных устройствах.",
                      style: TextStyle(color: AtherColors.textMuted),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: matrixGreen,
                        // ✅ Убран const у foregroundColor (AtherColors.background — getter)
                        foregroundColor: AtherColors.background,
                      ),
                      onPressed: () => Navigator.pop(context),
                      child: const Text('НАЗАД', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ),
            ),
          )
              : MobileScanner(
            controller: _scannerController,
            onDetect: _handleDetect,
          ),
          if (_isProcessing)
            Container(
              color: Colors.black87,
              child: const Center(
                child: CircularProgressIndicator(color: matrixGreen),
              ),
            ),
        ],
      ),
    );
  }
}