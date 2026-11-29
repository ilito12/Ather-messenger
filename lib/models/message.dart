class Message {
  final String id;
  final String chatId;
  final String senderId;
  String content;
  final String type;
  final DateTime createdAt;
  bool isPending;
  bool isError;
  bool isEdited;
  final String? replyTo;
  final Map<String, dynamic>? profile;
  final Map<String, dynamic>? reactions;

  Message({
    required this.id,
    required this.chatId,
    required this.senderId,
    required this.content,
    required this.type,
    required this.createdAt,
    this.isPending = false,
    this.isError = false,
    this.isEdited = false,
    this.replyTo,
    this.profile,
    this.reactions,
  });

  factory Message.fromJson(Map<String, dynamic> json) {
    return Message(
      id: json['id']?.toString() ?? '',
      chatId: (json['chat_id'] ?? json['chatId'])?.toString() ?? '',
      senderId: (json['sender_id'] ?? json['senderId'])?.toString() ?? '',
      content: json['content']?.toString() ?? '',
      type: json['type']?.toString() ?? 'text',
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'].toString())
          : DateTime.now(),
      isPending: json['isPending'] ?? json['is_pending'] ?? false,
      isError: json['isError'] ?? json['is_error'] ?? false,
      isEdited: json['is_edited'] ?? json['isEdited'] ?? false,
      replyTo: (json['reply_to'] ?? json['reply_id'] ?? json['replyTo'])?.toString(),
      profile: json['profiles'] as Map<String, dynamic>?,
      reactions: json['reactions'] as Map<String, dynamic>?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'chat_id': chatId,
      'sender_id': senderId,
      'content': content,
      'type': type,
      'created_at': createdAt.toIso8601String(),
      'isPending': isPending,
      'isError': isError,
      'is_edited': isEdited,
      'reply_to': replyTo,
      'profiles': profile,
      'reactions': reactions,
    };
  }

  Message copyWith({
    String? id,
    String? chatId,
    String? senderId,
    String? content,
    String? type,
    DateTime? createdAt,
    bool? isPending,
    bool? isError,
    bool? isEdited,
    String? replyTo,
    Map<String, dynamic>? profile,
    Map<String, dynamic>? reactions,
  }) {
    return Message(
      id: id ?? this.id,
      chatId: chatId ?? this.chatId,
      senderId: senderId ?? this.senderId,
      content: content ?? this.content,
      type: type ?? this.type,
      createdAt: createdAt ?? this.createdAt,
      isPending: isPending ?? this.isPending,
      isError: isError ?? this.isError,
      isEdited: isEdited ?? this.isEdited,
      replyTo: replyTo ?? this.replyTo,
      profile: profile ?? this.profile,
      reactions: reactions ?? this.reactions,
    );
  }
}