import 'package:flutter/material.dart';

/// Базовый стиль текста сообщения.
/// height: 1.3 убирает «прилипание» строк друг к другу.
const TextStyle kMessageTextStyle = TextStyle(
  fontSize: 15,
  height: 1.3,
  fontWeight: FontWeight.w400,
);

/// Пузырь сообщения.
///
/// Отвечает только за «оболочку»: позицию, ширину, фон, скругление,
/// внутренние отступы и нижнюю строку. Содержимое (текст / фото / файл /
/// голосовое) передаётся готовым виджетом в [content] — так сообщение
/// с любым типом вложения выглядит одинаково аккуратно.
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.isMe,
    required this.content,
    this.footer,
    this.backgroundColor,
    this.borderColor,
    this.borderWidth = 1.0,
    this.borderRadius = 16.0,
    this.padding = const EdgeInsets.fromLTRB(14, 9, 12, 7),
    this.margin = const EdgeInsets.symmetric(vertical: 4),
    this.maxWidthFactor = 0.75,
    this.boxShadow,
    this.selectionLeading,
    this.reactions,
    this.animationDuration = Duration.zero,
  });

  final bool isMe;
  final Widget content;
  final Widget? footer;

  final Color? backgroundColor;
  final Color? borderColor;
  final double borderWidth;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;

  /// 0.75 = 75% ширины экрана.
  final double maxWidthFactor;

  final List<BoxShadow>? boxShadow;

  /// Чекбокс режима выделения (слева от пузыря).
  final Widget? selectionLeading;

  /// Плашка реакций под текстом.
  final Widget? reactions;

  /// Анимация смены цвета/рамки (например, 250 мс при выделении).
  final Duration animationDuration;

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;

    final bubble = AnimatedContainer(
      duration: animationDuration,
      decoration: BoxDecoration(
        color: backgroundColor,
        border: borderColor == null
            ? null
            : Border.all(color: borderColor!, width: borderWidth),
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: boxShadow,
      ),
      child: Padding(
        padding: padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            content,
            if (reactions != null) reactions!,
            if (footer != null) ...[
              const SizedBox(height: 5),
              footer!,
            ],
          ],
        ),
      ),
    );

    return Container(
      margin: margin,
      child: Row(
        mainAxisAlignment:
            isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (selectionLeading != null)
            Padding(
              padding: const EdgeInsets.only(right: 8, top: 4),
              child: selectionLeading,
            ),
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: screenWidth * maxWidthFactor,
                // минимум, чтобы «ок» не превращалось в точку
                minWidth: 64,
              ),
              child: bubble,
            ),
          ),
        ],
      ),
    );
  }
}

/// Нижняя строка пузыря: «изменено», время, TTL, галочки / просмотры.
/// Использует Wrap, поэтому никогда не даёт overflow на узких экранах.
class MessageFooter extends StatelessWidget {
  const MessageFooter({
    super.key,
    required this.isMe,
    required this.time,
    this.isEdited = false,
    this.editedLabel = '',
    this.hasTtl = false,
    this.isPending = false,
    this.isError = false,
    this.onRetry,
    this.isRead = false,
    this.isChannel = false,
    this.views = 0,
    this.accentColor = const Color(0xFF3EE68A),
    this.color = Colors.white38,
    this.editedTextColor,
    this.onEditedTap,
  });

  final bool isMe;
  final String time;
  final bool isEdited;
  final String editedLabel;
  final bool hasTtl;
  final bool isPending;
  final bool isError;
  final VoidCallback? onRetry;
  final bool isRead;
  final bool isChannel;
  final int views;
  final Color accentColor;
  final Color color;
  final Color? editedTextColor;
  final VoidCallback? onEditedTap;

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[
      if (hasTtl) ...[
        Icon(Icons.timer, size: 10, color: accentColor.withValues(alpha: 0.7)),
        const SizedBox(width: 2),
      ],
      if (isEdited)
        GestureDetector(
          onTap: onEditedTap,
          child: Text(
            editedLabel.isEmpty ? 'изменено' : editedLabel,
            style: TextStyle(
              color: editedTextColor ?? color.withValues(alpha: 0.8),
              fontSize: 10,
              height: 1.0,
            ),
          ),
        ),
      Text(
        time,
        style: TextStyle(color: color, fontSize: 10, height: 1.0),
      ),
      if (isMe) ...[
        if (isChannel) ...[
          Icon(Icons.visibility, size: 12, color: color),
          Text(
            '$views',
            style: TextStyle(color: color, fontSize: 10, height: 1.0),
          ),
        ] else if (isError)
          GestureDetector(
            onTap: onRetry,
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline, size: 12, color: Colors.redAccent),
                SizedBox(width: 3),
                Text(
                  'Повторить',
                  style: TextStyle(
                    color: Colors.redAccent,
                    fontSize: 10,
                    height: 1.0,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ],
            ),
          )
        else if (isPending)
          const Icon(Icons.access_time, size: 12, color: Colors.amber)
        else
          Icon(
            Icons.done_all,
            size: 12,
            color: isRead ? accentColor : color,
          ),
      ],
    ];

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Wrap(
        spacing: 4,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: items,
      ),
    );
  }
}
