// lib/widgets/mesh_radar_pulse.dart
import 'package:flutter/material.dart';
import 'package:ather_messenger/theme/app_theme.dart';

class MeshRadarPulse extends StatefulWidget {
  final bool isScanning;
  final VoidCallback onTap;
  final double size;

  const MeshRadarPulse({
    super.key,
    required this.isScanning,
    required this.onTap,
    this.size = 150.0,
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
    if (widget.isScanning && !oldWidget.isScanning) {
      _controller.repeat();
    } else if (!widget.isScanning && oldWidget.isScanning) {
      _controller.stop();
      _controller.reset();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _buildRipple(double scale, double opacity) {
    return Transform.scale(
      scale: scale,
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AtherColors.primary.withValues(alpha: opacity),
          border: Border.all(color: AtherColors.primary.withValues(alpha: opacity * 2), width: 1),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (widget.isScanning)
            AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    _buildRipple(_controller.value * 1.5, (1.0 - _controller.value) * 0.3),
                    _buildRipple(_controller.value * 2.0, (1.0 - _controller.value) * 0.15),
                  ],
                );
              },
            ),
          Container(
            width: widget.size * 0.8,
            height: widget.size * 0.8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.isScanning ? AtherColors.primary.withValues(alpha: 0.2) : AtherColors.surface,
              boxShadow: widget.isScanning
                  ? [BoxShadow(color: AtherColors.primary.withValues(alpha: 0.5), blurRadius: 20, spreadRadius: 5)]
                  : [],
            ),
            child: Icon(
              widget.isScanning ? Icons.radar : Icons.wifi_tethering_off,
              color: widget.isScanning ? AtherColors.primary : Colors.white38,
              size: widget.size * 0.4,
            ),
          ),
        ],
      ),
    );
  }
}