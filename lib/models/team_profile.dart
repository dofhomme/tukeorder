import '../utils/json_coercion.dart';

/// 团队角色
enum TeamRole { owner, member, none }

/// 当前账号的团队上下文（登录后从平台拉取）
class TeamProfile {
  final TeamRole role;
  final int? userId;
  final String? phone;
  final String displayName;
  final int? ownerUserId;
  final String? ownerPhone;
  final String? ownerShopName;
  final int memberCount;
  final bool isAdmin;

  const TeamProfile({
    required this.role,
    this.userId,
    this.phone,
    this.displayName = '',
    this.ownerUserId,
    this.ownerPhone,
    this.ownerShopName,
    this.memberCount = 0,
    this.isAdmin = false,
  });

  bool get isMember => role == TeamRole.member;
  bool get isOwner => role == TeamRole.owner;
  /// 管理员兼商铺老板（可审核 + 管理团队）
  bool get isAdminOwner => isAdmin && isOwner;

  factory TeamProfile.fromJson(Map<String, dynamic>? json) {
    if (json == null) return TeamProfile.none();
    final roleStr = (json['role'] as String?) ?? 'owner';
    final role = roleStr == 'member'
        ? TeamRole.member
        : (roleStr == 'owner' ? TeamRole.owner : TeamRole.none);
    return TeamProfile(
      role: role,
      userId: json['userId'] is int
          ? json['userId'] as int
          : int.tryParse('${json['userId']}'),
      phone: json['phone'] as String?,
      displayName: (json['displayName'] as String?) ?? '',
      ownerUserId: json['ownerUserId'] is int
          ? json['ownerUserId'] as int
          : int.tryParse('${json['ownerUserId']}'),
      ownerPhone: json['ownerPhone'] as String?,
      ownerShopName: json['ownerShopName'] as String?,
      memberCount: json['memberCount'] is int
          ? json['memberCount'] as int
          : int.tryParse('${json['memberCount']}') ?? 0,
      isAdmin: json['isAdmin'] == true,
    );
  }

  factory TeamProfile.none() => const TeamProfile(role: TeamRole.none);

  Map<String, dynamic> toJson() => {
        'role': role.name,
        'userId': userId,
        'phone': phone,
        'displayName': displayName,
        'ownerUserId': ownerUserId,
        'ownerPhone': ownerPhone,
        'ownerShopName': ownerShopName,
        'memberCount': memberCount,
        'isAdmin': isAdmin,
      };
}

class TeamMemberInfo {
  final int id;
  final int userId;
  final String phone;
  final String displayName;
  final String? joinedAt;

  const TeamMemberInfo({
    required this.id,
    required this.userId,
    required this.phone,
    required this.displayName,
    this.joinedAt,
  });

  factory TeamMemberInfo.fromJson(Map<String, dynamic> json) => TeamMemberInfo(
        id: JsonCoercion.toInt(json['id']),
        userId: JsonCoercion.toInt(json['userId']),
        phone: json['phone'] as String,
        displayName: (json['displayName'] as String?) ?? json['phone'] as String,
        joinedAt: json['joinedAt'] as String?,
      );
}
