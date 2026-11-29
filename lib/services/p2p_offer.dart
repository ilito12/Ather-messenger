// SYS//: Подсказка «отправить через P2P» вместо ожидания облака.
import 'package:flutter/material.dart';

import 'package:ather_messenger/screens/nearby_chat_screen.dart';
import 'package:ather_messenger/services/network_service.dart';
import 'package:ather_messenger/services/nearby_mesh_service.dart';

class P2pOffer {
  P2pOffer._();

  /// Ищет connected nearby-устройство с тем же user_id (если он известен).
  static ({String endpointId, String name})? findPeerFor(String? peerUserId) {
    if (!NetworkService.instance.isOffline) return null;
    final mesh = NearbyMeshService();
    if (mesh.connectedEndpoints.isEmpty) return null;

    for (final entry in mesh.connectedEndpoints.entries) {
      final endpointId = entry.key;
      final name = entry.value;
      if (peerUserId == null) {
        return (endpointId: endpointId, name: name);
      }
      if (mesh.peerUserIds[endpointId] == peerUserId) {
        return (endpointId: endpointId, name: name);
      }
    }
    return null;
  }

  /// Диалог «Интернета нет, но X рядом. Отправить через P2P?».
  static Future<bool> ask(
    BuildContext context, {
    required String peerName,
    required String endpointId,
    required String draft,
    required Color primary,
    required Color surface,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: primary.withValues(alpha: 0.35)),
        ),
        title: Text(
          'Нет интернета',
          style: TextStyle(
            color: primary,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
        ),
        content: Text(
          'Но $peerName рядом. Отправить сообщение через P2P?',
          style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('В очередь', style: TextStyle(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'Через P2P',
              style: TextStyle(color: primary, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (result != true) return false;

    await NearbyMeshService().sendMessage(endpointId, draft);
    if (context.mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => NearbyChatScreen(
            endpointId: endpointId,
            peerName: peerName,
            mesh: NearbyMeshService(),
          ),
        ),
      );
    }
    return true;
  }
}
