import '../models/team_profile.dart';

/// 团队权限：成员仅开单，老板全权限。
class PermissionService {
  PermissionService._();

  static TeamProfile _profile = TeamProfile.none();

  static TeamProfile get profile => _profile;

  static void setProfile(TeamProfile p) => _profile = p;

  static void clear() => _profile = TeamProfile.none();

  /// 团队成员（受限）
  static bool get isTeamMember => _profile.isMember;

  /// 老板或未加入团队的用户
  static bool get isBossOrStandalone => !_profile.isMember;

  static bool get canManageProducts => isBossOrStandalone || _profile.isAdmin;
  static bool get canManageCustomers => isBossOrStandalone || _profile.isAdmin;
  /// 订单列表全员可见（员工仅可改删自己的单）
  static bool get canViewAllOrders => true;
  static bool get canEditShopSettings => isBossOrStandalone;
  static bool get canManageTeam => _profile.isOwner;
  static bool get canUploadTeamData => _profile.isOwner;

  static bool canEditOrder({int? createdByUserId}) {
    if (isBossOrStandalone) return true;
    if (createdByUserId == null || _profile.userId == null) return false;
    return createdByUserId == _profile.userId;
  }

  static bool canDeleteOrder({int? createdByUserId}) => canEditOrder(
        createdByUserId: createdByUserId,
      );

  /// 打印不受角色限制
  static bool canPrintOrder({int? createdByUserId}) => true;

  static String get orderListTitle => '全部订单';
}
