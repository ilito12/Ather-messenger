import 'package:flutter/material.dart';

enum AdminRole {
  root,
  admin1,
  admin2,
  admin3,
  admin4,
  admin5,
  moderator,
  user,
  unknown,
}

extension AdminRoleX on AdminRole {
  String get code {
    switch (this) {
      case AdminRole.root:
        return 'root';
      case AdminRole.admin1:
        return 'admin_1';
      case AdminRole.admin2:
        return 'admin_2';
      case AdminRole.admin3:
        return 'admin_3';
      case AdminRole.admin4:
        return 'admin_4';
      case AdminRole.admin5:
        return 'admin_5';
      case AdminRole.moderator:
        return 'moderator';
      case AdminRole.user:
        return 'user';
      case AdminRole.unknown:
        return 'unknown';
    }
  }

  String get label {
    switch (this) {
      case AdminRole.root:
        return '[ROOT]';
      case AdminRole.admin1:
        return '[ADMIN-1]';
      case AdminRole.admin2:
        return '[ADMIN-2]';
      case AdminRole.admin3:
        return '[ADMIN-3]';
      case AdminRole.admin4:
        return '[ADMIN-4]';
      case AdminRole.admin5:
        return '[ADMIN-5]';
      case AdminRole.moderator:
        return '[MOD]';
      case AdminRole.user:
        return '';
      case AdminRole.unknown:
        return '[?]';
    }
  }

  int get level {
    switch (this) {
      case AdminRole.root:
        return 6;
      case AdminRole.admin1:
        return 5;
      case AdminRole.admin2:
        return 4;
      case AdminRole.admin3:
        return 3;
      case AdminRole.admin4:
        return 2;
      case AdminRole.admin5:
        return 1;
      case AdminRole.moderator:
        return 0;
      case AdminRole.user:
        return -1;
      case AdminRole.unknown:
        return -2;
    }
  }

  Color get color {
    switch (this) {
      case AdminRole.root:
        return const Color(0xFFFF3355);
      case AdminRole.admin1:
        return const Color(0xFFFF8C00);
      case AdminRole.admin2:
        return const Color(0xFFFFC107);
      case AdminRole.admin3:
        return const Color(0xFF4CAF50);
      case AdminRole.admin4:
        return const Color(0xFF2196F3);
      case AdminRole.admin5:
      case AdminRole.moderator:
        return const Color(0xFF9E9E9E);
      case AdminRole.user:
      case AdminRole.unknown:
        return Colors.transparent;
    }
  }

  bool get isAdmin => level >= 1;
  bool get isRoot => this == AdminRole.root;
  bool get isModerator => level == 0;

  static AdminRole fromCode(String? code) {
    switch (code) {
      case 'root':
        return AdminRole.root;
      case 'admin_1':
        return AdminRole.admin1;
      case 'admin_2':
        return AdminRole.admin2;
      case 'admin_3':
        return AdminRole.admin3;
      case 'admin_4':
        return AdminRole.admin4;
      case 'admin_5':
        return AdminRole.admin5;
      case 'moderator':
        return AdminRole.moderator;
      case 'user':
        return AdminRole.user;
      default:
        return AdminRole.unknown;
    }
  }
}

class AdminPermissions {
  final AdminRole role;
  final bool canBanUsers;
  final bool canBanAdmins;
  final bool canDeleteChats;
  final bool canJoinAnyChat;
  final bool canGivePremium;
  final bool canCreatePromocodes;
  final bool canViewLogs;
  final bool canModeratePosts;
  final bool canAssignRoles;
  final int banMaxDays;
  final int level;

  const AdminPermissions({
    required this.role,
    required this.canBanUsers,
    required this.canBanAdmins,
    required this.canDeleteChats,
    required this.canJoinAnyChat,
    required this.canGivePremium,
    required this.canCreatePromocodes,
    required this.canViewLogs,
    required this.canModeratePosts,
    required this.canAssignRoles,
    required this.banMaxDays,
    required this.level,
  });

  factory AdminPermissions.fromMap(Map<String, dynamic> m) {
    return AdminPermissions(
      role: AdminRoleX.fromCode(m['role']?.toString()),
      canBanUsers: m['can_ban_users'] == true,
      canBanAdmins: m['can_ban_admins'] == true,
      canDeleteChats: m['can_delete_chats'] == true,
      canJoinAnyChat: m['can_join_any_chat'] == true,
      canGivePremium: m['can_give_premium'] == true,
      canCreatePromocodes: m['can_create_promocodes'] == true,
      canViewLogs: m['can_view_logs'] == true,
      canModeratePosts: m['can_moderate_posts'] == true,
      canAssignRoles: m['can_assign_roles'] == true,
      banMaxDays: (m['ban_max_days'] as num?)?.toInt() ?? 0,
      level: (m['level'] as num?)?.toInt() ?? 0,
    );
  }

  static const AdminPermissions none = AdminPermissions(
    role: AdminRole.user,
    canBanUsers: false,
    canBanAdmins: false,
    canDeleteChats: false,
    canJoinAnyChat: false,
    canGivePremium: false,
    canCreatePromocodes: false,
    canViewLogs: false,
    canModeratePosts: false,
    canAssignRoles: false,
    banMaxDays: 0,
    level: 0,
  );

  static const AdminPermissions root = AdminPermissions(
    role: AdminRole.root,
    canBanUsers: true,
    canBanAdmins: true,
    canDeleteChats: true,
    canJoinAnyChat: true,
    canGivePremium: true,
    canCreatePromocodes: true,
    canViewLogs: true,
    canModeratePosts: true,
    canAssignRoles: true,
    banMaxDays: 36500,
    level: 6,
  );
}

class BanRecord {
  final String id;
  final String userId;
  final String? bannedBy;
  final String? reason;
  final String banType;
  final String? chatId;
  final DateTime startsAt;
  final DateTime? endsAt;
  final bool isActive;

  BanRecord({
    required this.id,
    required this.userId,
    this.bannedBy,
    this.reason,
    required this.banType,
    this.chatId,
    required this.startsAt,
    this.endsAt,
    required this.isActive,
  });

  factory BanRecord.fromMap(Map<String, dynamic> m) {
    return BanRecord(
      id: m['id']?.toString() ?? '',
      userId: m['user_id']?.toString() ?? '',
      bannedBy: m['banned_by']?.toString(),
      reason: m['reason']?.toString(),
      banType: m['ban_type']?.toString() ?? 'global',
      chatId: m['chat_id']?.toString(),
      startsAt:
          DateTime.tryParse(m['starts_at']?.toString() ?? '') ?? DateTime.now(),
      endsAt: m['ends_at'] != null
          ? DateTime.tryParse(m['ends_at'].toString())
          : null,
      isActive: m['is_active'] == true,
    );
  }

  bool get isPermanent => endsAt == null;

  String get durationLabel {
    if (isPermanent) return 'Навсегда';
    final left = endsAt!.difference(DateTime.now());
    if (left.isNegative) return 'Истёк';
    if (left.inDays > 0) return '${left.inDays} дн.';
    if (left.inHours > 0) return '${left.inHours} ч.';
    return '${left.inMinutes} мин.';
  }
}

class AdminException implements Exception {
  final String message;
  final String? code;
  AdminException(this.message, {this.code});

  @override
  String toString() => message;
}
