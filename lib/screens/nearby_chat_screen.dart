import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/services/nearby_mesh_service.dart';
import 'package:ather_messenger/services/db_service.dart';
import 'package:ather_messenger/utils/time_formatter.dart';
import 'package:ather_messenger/services/geo_limit.dart';

class NearbyChatScreen extends StatefulWidget {
  final String endpointId;
  final String peerName;
  final NearbyMeshService mesh;

  const NearbyChatScreen({
    super.key,
    required this.endpointId,
    required this.peerName,
    required this.mesh,
  });

  @override
  State<NearbyChatScreen> createState() => _NearbyChatScreenState();
}

class _NearbyChatScreenState extends State<NearbyChatScreen> {
  final _controller = TextEditingController();
  List<Map<String, dynamic>> _messages = [];
  late String _chatId;

  @override
  void initState() {
    super.initState();
    _chatId = widget.mesh.chatIdForPeer(widget.endpointId);

    _loadHistory();

    widget.mesh.onMessageReceived = (sender, text) {
      _loadHistory(); // мгновенное обновление UI
    };
    widget.mesh.onPeerIdentified = (endpointId, userId) {
      if (endpointId != widget.endpointId) return;
      if (!mounted) return;
      setState(() => _chatId = widget.mesh.chatIdForPeer(endpointId));
      _loadHistory();
    };
    widget.mesh.requestPeerInfo(widget.endpointId);
  }

  Future<void> _loadHistory() async {
    final myId = Supabase.instance.client.auth.currentUser?.id ?? 'me';
    final localRows = await DBService().getMessages(_chatId, userId: myId);

    if (mounted) {
      setState(() {
        _messages = localRows.reversed.map((m) {
          return {
            'isMe': m['sender_id'] == 'me',
            'text': m['decrypted_content'] ?? m['content'],
            'time': m['created_at'],
          };
        }).toList();
      });
    }
  }

  @override
  void dispose() {
    widget.mesh.onMessageReceived = null;
    widget.mesh.onPeerIdentified = null;
    _controller.dispose();
    super.dispose();
  }

  Widget _distanceBanner(Color primary, Color surface) {
    final distance = widget.mesh.peerDistance[widget.endpointId];
    final connected = widget.mesh.connectedEndpoints.containsKey(widget.endpointId);

    if (!connected) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        color: Colors.orange.withValues(alpha: 0.12),
        child: const Text(
          'Соединение потеряно. Устройство вышло за пределы 500 метров.',
          style: TextStyle(color: Colors.orangeAccent, fontSize: 11),
        ),
      );
    }

    if (distance?.isRisky != true) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      color: Colors.orange.withValues(alpha: 0.10),
      child: Text(
        '⚠️ Устройство может быть дальше ${kP2pRadiusMeters.round()} метров '
        '(${distance?.label ?? 'сигнал слабый'}). Связь может быть нестабильной.',
        style: const TextStyle(color: Colors.orangeAccent, fontSize: 11, height: 1.4),
      ),
    );
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    _controller.clear();

    await widget.mesh.sendMessage(widget.endpointId, text);
    _loadHistory();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;
    final bg = theme.backgroundColor;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: surface,
        iconTheme: IconThemeData(color: primary),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.peerName,
                style: TextStyle(color: primary, fontSize: 15, fontWeight: FontWeight.bold)),
            Row(
              children: [
                Icon(Icons.wifi_tethering,
                    size: 11, color: primary.withValues(alpha: 0.7)),
                const SizedBox(width: 4),
                Text(
                  'P2P · лимит ${kP2pRadiusMeters.round()} м',
                  style: TextStyle(
                      color: primary.withValues(alpha: 0.6),
                      fontSize: 10,
                      fontFamily: 'monospace'),
                ),
              ],
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          _distanceBanner(primary, surface),
          Expanded(
            child: ListView.builder(
              reverse: true,
              padding: const EdgeInsets.all(16),
              itemCount: _messages.length,
              itemBuilder: (context, i) {
                final m = _messages[i];
                final isMe = m['isMe'] == true;
                return Align(
                  alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: isMe ? primary.withValues(alpha: 0.2) : surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: primary.withValues(alpha: 0.3)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(m['text'] ?? '', style: TextStyle(color: isMe ? primary : Colors.white)),
                        const SizedBox(height: 4),
                        Text(
                          TimeFormatter.format(m['time']),
                          style: const TextStyle(color: Colors.white38, fontSize: 9),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Container(
            padding: const EdgeInsets.all(8),
            color: surface,
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    style: TextStyle(color: primary),
                    decoration: InputDecoration(
                      hintText: 'Сообщение...',
                      hintStyle: TextStyle(color: primary.withValues(alpha: 0.4)),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: Icon(Icons.send, color: primary),
                  onPressed: _send,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}