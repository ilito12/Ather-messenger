import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ather_messenger/theme/app_theme.dart';
import 'package:ather_messenger/services/nearby_mesh_service.dart';

class MeshSearchScreen extends StatefulWidget {
  const MeshSearchScreen({super.key});

  @override
  State<MeshSearchScreen> createState() => _MeshSearchScreenState();
}

class _MeshSearchScreenState extends State<MeshSearchScreen> {
  final NearbyMeshService _meshService = NearbyMeshService();
  String _myNick = 'User';

  @override
  void initState() {
    super.initState();
    final user = Supabase.instance.client.auth.currentUser;
    if (user?.email != null) {
      _myNick = user!.email!.split('@').first;
    }

    _meshService.onDeviceFound = (id, name) {
      if (mounted) setState(() {});
    };
    _meshService.onDeviceLost = (id) {
      if (mounted) setState(() {});
    };
  }

  @override
  void dispose() {
    _meshService.onDeviceFound = null;
    _meshService.onDeviceLost = null;
    if (_meshService.isDiscovering) {
      _meshService.stopAll();
    }
    super.dispose();
  }

  void _toggleSearch() async {
    if (_meshService.isDiscovering) {
      await _meshService.stopAll();
    } else {
      await _meshService.startDiscovery(_myNick);
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final devices = _meshService.discoveredEndpoints.entries.toList();

    return Scaffold(
      backgroundColor: AtherColors.background,
      appBar: AppBar(
        backgroundColor: AtherColors.surface,
        title: Text('Радар', style: TextStyle(color: AtherColors.primary)),
        iconTheme: IconThemeData(color: AtherColors.primary),
      ),
      body: Column(
        children: [
          const SizedBox(height: 40),
          Center(
            child: MeshRadarPulse(
              isScanning: _meshService.isDiscovering,
              onTap: _toggleSearch,
              size: 120.0,
            ),
          ),
          const SizedBox(height: 30),
          Text(
            _meshService.isDiscovering
                ? '// ПОИСК УСТРОЙСТВ В РАДИУСЕ...'
                : '// НАЖМИТЕ НА РАДАР ДЛЯ ПОИСКА',
            style: TextStyle(
              color: _meshService.isDiscovering ? AtherColors.primary : AtherColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 20),
          Expanded(
            child: devices.isEmpty
                ? Center(
              child: Text(
                'Никого нет рядом :(',
                style: TextStyle(color: AtherColors.textSecondary.withValues(alpha: 0.5)),
              ),
            )
                : ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: devices.length,
              itemBuilder: (context, index) {
                final endpointId = devices[index].key;
                final userName = devices[index].value;

                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AtherColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AtherColors.primary.withValues(alpha: 0.3)),
                  ),
                  child: ListTile(
                    leading: Stack(
                      children: [
                        CircleAvatar(
                          backgroundColor: AtherColors.primary.withValues(alpha: 0.2),
                          child: Text(
                            userName.isNotEmpty ? userName[0].toUpperCase() : '?',
                            style: TextStyle(color: AtherColors.primary, fontWeight: FontWeight.bold),
                          ),
                        ),
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: Colors.greenAccent,
                              shape: BoxShape.circle,
                              border: Border.all(color: AtherColors.surface, width: 2),
                              boxShadow: [
                                BoxShadow(color: Colors.greenAccent.withValues(alpha: 0.6), blurRadius: 4, spreadRadius: 1)
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    title: Text(userName, style: TextStyle(color: AtherColors.textMain)),
                    subtitle: Text('ID: $endpointId', style: const TextStyle(color: Colors.white38, fontSize: 11)),
                    trailing: IconButton(
                      icon: Icon(Icons.chat_bubble_outline, color: AtherColors.primary),
                      onPressed: () {
                        _meshService.connectToDevice(_myNick, endpointId);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Подключение к $userName...'), backgroundColor: AtherColors.primary),
                          );
                        }
                      },
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class MeshRadarPulse extends StatefulWidget {
  final bool isScanning;
  final VoidCallback onTap;
  final double size;

  const MeshRadarPulse({
    super.key,
    required this.isScanning,
    required this.onTap,
    this.size = 120.0,
  });

  @override
  State<MeshRadarPulse> createState() => _MeshRadarPulseState();
}

class _MeshRadarPulseState extends State<MeshRadarPulse> with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );
    if (widget.isScanning) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(MeshRadarPulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isScanning != oldWidget.isScanning) {
      if (widget.isScanning) {
        _controller.repeat();
      } else {
        _controller.stop();
        _controller.reset();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return CustomPaint(
            painter: _RadarPulsePainter(
              progress: _controller.value,
              isScanning: widget.isScanning,
              color: AtherColors.primary,
            ),
            child: Container(
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AtherColors.surface,
                border: Border.all(
                  color: widget.isScanning ? AtherColors.primary : AtherColors.textSecondary.withValues(alpha: 0.5),
                  width: 2,
                ),
                boxShadow: widget.isScanning
                    ? [
                  BoxShadow(
                    color: AtherColors.primary.withValues(alpha: 0.4),
                    blurRadius: 15,
                    spreadRadius: 2,
                  )
                ]
                    : [],
              ),
              child: Center(
                child: Icon(
                  Icons.radar,
                  size: widget.size * 0.45,
                  color: widget.isScanning ? AtherColors.primary : AtherColors.textSecondary,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _RadarPulsePainter extends CustomPainter {
  final double progress;
  final bool isScanning;
  final Color color;

  _RadarPulsePainter({
    required this.progress,
    required this.isScanning,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (!isScanning) return;
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = size.width * 0.9;

    for (int i = 0; i < 3; i++) {
      final waveProgress = (progress + (i * 0.33)) % 1.0;
      final radius = (size.width / 2) + waveProgress * (maxRadius - size.width / 2);
      final opacity = (1.0 - waveProgress).clamp(0.0, 1.0) * 0.5;

      final paint = Paint()
        ..color = color.withValues(alpha: opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0;

      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(_RadarPulsePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.isScanning != isScanning;
}