import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:ather_messenger/theme/app_theme.dart';

class ChatMessagesList extends StatefulWidget {
  final List<Map<String, dynamic>> messages;
  final String currentUserId;
  final Function(Map<String, dynamic> msg)? onMessageLongPress;

  const ChatMessagesList({
    super.key,
    required this.messages,
    required this.currentUserId,
    this.onMessageLongPress,
  });

  @override
  State<ChatMessagesList> createState() => _ChatMessagesListState();
}

class _ChatMessagesListState extends State<ChatMessagesList> {
  final ScrollController _scrollController = ScrollController();

  @override
  void didUpdateWidget(covariant ChatMessagesList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.messages.length != oldWidget.messages.length) {
      _scrollToBottom();
    }
  }

  void _scrollToBottom() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  }

  void _showImageViewer(BuildContext context, String imageUrl) {
    int quarterTurns = 0;
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      pageBuilder: (context, anim1, anim2) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return Scaffold(
              backgroundColor: Colors.black,
              appBar: AppBar(
                backgroundColor: Colors.black,
                elevation: 0,
                leading: IconButton(
                  icon: const Icon(Icons.arrow_back, color: Colors.white),
                  onPressed: () => Navigator.pop(context),
                ),
                actions: [
                  IconButton(
                    icon: Icon(Icons.rotate_right, color: AtherColors.primary),
                    onPressed: () {
                      setDialogState(() {
                        quarterTurns = (quarterTurns + 1) % 4;
                      });
                    },
                  ),
                ],
              ),
              body: Center(
                child: InteractiveViewer(
                  minScale: 0.5,
                  maxScale: 4.0,
                  child: RotatedBox(
                    quarterTurns: quarterTurns,
                    child: CachedNetworkImage(
                      imageUrl: imageUrl,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildContent(String content, bool isMe) {
    if (content.startsWith('[Фотография]: ')) {
      final url = content.replaceFirst('[Фотография]: ', '').trim();
      return GestureDetector(
        onTap: () => _showImageViewer(context, url),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: CachedNetworkImage(
            imageUrl: url,
            fit: BoxFit.cover,
            placeholder: (context, url) => Container(
              height: 120,
              color: Colors.black26,
              child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: AtherColors.primary)),
            ),
            errorWidget: (context, url, error) => const Icon(Icons.broken_image, color: Colors.white54),
          ),
        ),
      );
    } else if (content.startsWith('[Файл]: ')) {
      final url = content.replaceFirst('[Файл]: ', '').trim();
      final fileName = url.split('/').last;
      return InkWell(
        onTap: () async {
          final uri = Uri.parse(url);
          if (await canLaunchUrl(uri)) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          }
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.insert_drive_file, color: AtherColors.primary, size: 24),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                fileName,
                style: TextStyle(color: AtherColors.textMain, fontSize: 13, fontWeight: FontWeight.bold),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
    } else if (content.startsWith('[🎙 Голосовое сообщение')) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: isMe ? AtherColors.primary : Colors.white12,
            child: Icon(Icons.play_arrow, color: isMe ? Colors.black : AtherColors.primary, size: 18),
          ),
          const SizedBox(width: 8),
          Text(
            'Голосовое сообщение',
            style: TextStyle(color: AtherColors.textMain, fontSize: 13, fontWeight: FontWeight.bold),
          ),
        ],
      );
    }

    return Text(
      content,
      style: TextStyle(color: AtherColors.textMain, fontSize: 14),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reversedMessages = widget.messages.reversed.toList();

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: ListView.builder(
        controller: _scrollController,
        reverse: true,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        itemCount: reversedMessages.length,
        itemBuilder: (context, index) {
          final msg = reversedMessages[index];
          final isMe = msg['sender_id'] == widget.currentUserId;
          final content = msg['decrypted_content'] ?? msg['content'] ?? '';

          return GestureDetector(
            onLongPress: () {
              if (widget.onMessageLongPress != null) {
                widget.onMessageLongPress!(msg);
              }
            },
            child: Align(
              alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 4),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
                decoration: BoxDecoration(
                  color: isMe ? AtherColors.primary.withValues(alpha: 0.2) : AtherColors.surface,
                  border: Border.all(
                    color: isMe ? AtherColors.primary : AtherColors.primary.withValues(alpha: 0.3),
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: _buildContent(content, isMe),
              ),
            ),
          );
        },
      ),
    );
  }
}