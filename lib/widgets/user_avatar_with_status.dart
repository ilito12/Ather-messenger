import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:ather_messenger/services/presence_service.dart';

class UserAvatarWithStatus extends StatelessWidget {
  final String userId;
  final String? avatarUrl;
  final double radius;
  final Color backgroundColor;
  final Widget? child;

  const UserAvatarWithStatus({
    super.key,
    required this.userId,
    this.avatarUrl,
    this.radius = 24,
    this.backgroundColor = Colors.black26,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: PresenceService().onlineUsers,
      builder: (context, onlineIds, _) {
        final isOnline = userId.isNotEmpty && onlineIds.contains(userId);

        return Stack(
          clipBehavior: Clip.none,
          children: [
            CircleAvatar(
              radius: radius,
              backgroundColor: backgroundColor,
              backgroundImage: (avatarUrl != null && avatarUrl!.isNotEmpty)
                  ? CachedNetworkImageProvider(avatarUrl!, maxWidth: 160)
                  : null,
              child: (avatarUrl == null || avatarUrl!.isEmpty) ? child : null,
            ),
            if (isOnline)
              Positioned(
                bottom: 0,
                right: 0,
                child: Container(
                  width: radius * 0.65,
                  height: radius * 0.65,
                  decoration: BoxDecoration(
                    color: const Color(0xFF3EE68A), // Зеленый Ather
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.black, // Черная обводка для контраста
                      width: 2.0,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}