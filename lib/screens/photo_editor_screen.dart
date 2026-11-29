import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

class PhotoEditorScreen extends StatefulWidget {
  final File source;
  final Color primary;
  final Color surface;

  const PhotoEditorScreen({
    super.key,
    required this.source,
    required this.primary,
    required this.surface,
  });

  @override
  State<PhotoEditorScreen> createState() => _PhotoEditorScreenState();
}

class _PhotoEditorScreenState extends State<PhotoEditorScreen> {
  int _rotation = 0;
  bool _flipH = false;
  bool _flipV = false;
  double _brightness = 0;
  double _contrast = 1.0;
  double _quality = 82;

  bool _saving = false;
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _loadBytes();
  }

  Future<void> _loadBytes() async {
    final b = await widget.source.readAsBytes();
    if (mounted) setState(() => _bytes = b);
  }

  void _rotate() => setState(() => _rotation = (_rotation + 90) % 360);

  void _reset() => setState(() {
    _rotation = 0;
    _flipH = false;
    _flipV = false;
    _brightness = 0;
    _contrast = 1.0;
    _quality = 82;
  });

  Future<void> _save() async {
    if (_bytes == null || _saving) return;
    setState(() => _saving = true);
    try {
      final decoded = img.decodeImage(_bytes!);
      if (decoded == null) throw 'decode failed';

      img.Image image = decoded;

      if (_flipH) image = img.flipHorizontal(image);
      if (_flipV) image = img.flipVertical(image);
      for (int i = 0; i < _rotation ~/ 90; i++) {
        image = img.copyRotate(image, angle: 90);
      }
      if (_brightness != 0 || _contrast != 1.0) {
        image = img.adjustColor(
          image,
          brightness: 1.0 + _brightness,
          contrast: _contrast,
        );
      }

      final jpg = img.encodeJpg(image, quality: _quality.toInt());
      final dir = widget.source.parent;
      final newPath =
          '${dir.path}/edited_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final out = File(newPath);
      await out.writeAsBytes(jpg);

      if (!mounted) return;
      Navigator.pop(context, out);
    } catch (e) {
      debugPrint('SYS//: editor save error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ошибка обработки: $e')),
        );
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = widget.primary;
    final surface = widget.surface;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: surface,
        iconTheme: IconThemeData(color: primary),
        title: Text(
          '// РЕДАКТОР',
          style: TextStyle(
            color: primary,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
            fontSize: 14,
          ),
        ),
        actions: [
          _saving
              ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: primary),
              ),
            ),
          )
              : IconButton(
            icon: Icon(Icons.check, color: primary),
            onPressed: _save,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _bytes == null
                ? Center(child: CircularProgressIndicator(color: primary))
                : Center(
              child: LayoutBuilder(
                builder: (context, c) {
                  return ColorFiltered(
                    colorFilter: ColorFilter.matrix([
                      _contrast, 0, 0, 0, 255 * _brightness,
                      0, _contrast, 0, 0, 255 * _brightness,
                      0, 0, _contrast, 0, 255 * _brightness,
                      0, 0, 0, 1, 0,
                    ]),
                    child: Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..rotateZ(_rotation * 3.14159 / 180)
                        ..scale(
                          _flipH ? -1.0 : 1.0,
                          _flipV ? -1.0 : 1.0,
                          1.0,
                        ),
                      child: Image.memory(
                        _bytes!,
                        fit: BoxFit.contain,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          _controls(primary, surface),
        ],
      ),
    );
  }

  Widget _controls(Color primary, Color surface) {
    return Container(
      color: surface,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _toolBtn(Icons.rotate_right, 'Поворот', primary, _rotate),
              _toolBtn(Icons.flip, 'Отразить H', primary,
                      () => setState(() => _flipH = !_flipH),
                  active: _flipH),
              _toolBtn(Icons.swap_vert, 'Отразить V', primary,
                      () => setState(() => _flipV = !_flipV),
                  active: _flipV),
              _toolBtn(Icons.restart_alt, 'Сброс', primary, _reset),
            ],
          ),
          const SizedBox(height: 10),
          _slider('Яркость', _brightness, -0.5, 0.5, primary,
                  (v) => setState(() => _brightness = v)),
          _slider('Контраст', _contrast, 0.5, 2.0, primary,
                  (v) => setState(() => _contrast = v)),
          _slider('Качество', _quality, 60, 95, primary,
                  (v) => setState(() => _quality = v)),
        ],
      ),
    );
  }

  Widget _toolBtn(IconData icon, String label, Color primary, VoidCallback onTap,
      {bool active = false}) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: active ? primary.withValues(alpha: 0.15) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? primary : primary.withValues(alpha: 0.2),
          ),
        ),
        child: Column(
          children: [
            Icon(icon, color: primary, size: 20),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                color: primary,
                fontSize: 9,
                fontFamily: 'monospace',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _slider(String label, double value, double min, double max,
      Color primary, ValueChanged<double> onChanged) {
    return Row(
      children: [
        SizedBox(
          width: 70,
          child: Text(label,
              style: TextStyle(
                  color: primary, fontSize: 11, fontFamily: 'monospace')),
        ),
        Expanded(
          child: Slider(
            value: value,
            min: min,
            max: max,
            activeColor: primary,
            inactiveColor: Colors.white12,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 45,
          child: Text(
            value.toStringAsFixed(2),
            textAlign: TextAlign.right,
            style: TextStyle(color: primary, fontSize: 10),
          ),
        ),
      ],
    );
  }
}