/// 档口数据申请状态（由平台/管理员维护）
enum StallApplyStatus {
  /// 未提交
  none,

  /// 已提交，等待管理员采集
  pending,

  /// 管理员采集中
  collecting,

  /// 已审核通过，可下载商品
  approved,

  /// 已拒绝
  rejected,
}

extension StallApplyStatusX on StallApplyStatus {
  String get label {
    switch (this) {
      case StallApplyStatus.none:
        return '未提交';
      case StallApplyStatus.pending:
        return '待处理';
      case StallApplyStatus.collecting:
        return '采集中';
      case StallApplyStatus.approved:
        return '已通过';
      case StallApplyStatus.rejected:
        return '未通过';
    }
  }

  static StallApplyStatus fromString(String? raw) {
    switch (raw?.toLowerCase()) {
      case 'pending':
      case '待处理':
        return StallApplyStatus.pending;
      case 'collecting':
      case '采集中':
        return StallApplyStatus.collecting;
      case 'approved':
      case '已通过':
      case 'passed':
        return StallApplyStatus.approved;
      case 'rejected':
      case '未通过':
      case 'failed':
        return StallApplyStatus.rejected;
      default:
        return StallApplyStatus.none;
    }
  }
}

/// 用户提交的档口申请（本地缓存 + 平台返回）
class StallApplication {
  const StallApplication({
    required this.clientId,
    required this.stallUrl,
    this.stallId,
    this.status = StallApplyStatus.none,
    this.adminMessage,
    this.submittedAt,
    this.updatedAt,
  });

  final String clientId;
  final String stallUrl;
  final String? stallId;
  final StallApplyStatus status;
  final String? adminMessage;
  final DateTime? submittedAt;
  final DateTime? updatedAt;

  bool get canDownload => status == StallApplyStatus.approved;

  StallApplication copyWith({
    String? stallUrl,
    String? stallId,
    StallApplyStatus? status,
    String? adminMessage,
    DateTime? submittedAt,
    DateTime? updatedAt,
  }) =>
      StallApplication(
        clientId: clientId,
        stallUrl: stallUrl ?? this.stallUrl,
        stallId: stallId ?? this.stallId,
        status: status ?? this.status,
        adminMessage: adminMessage ?? this.adminMessage,
        submittedAt: submittedAt ?? this.submittedAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toJson() => {
        'clientId': clientId,
        'stallUrl': stallUrl,
        'stallId': stallId,
        'status': status.name,
        'adminMessage': adminMessage,
        'submittedAt': submittedAt?.toIso8601String(),
        'updatedAt': updatedAt?.toIso8601String(),
      };

  factory StallApplication.fromJson(Map<String, dynamic> json) =>
      StallApplication(
        clientId: json['clientId'] as String? ?? '',
        stallUrl: json['stallUrl'] as String? ?? '',
        stallId: json['stallId'] as String?,
        status: StallApplyStatusX.fromString(json['status'] as String?),
        adminMessage: json['adminMessage'] as String?,
        submittedAt: json['submittedAt'] != null
            ? DateTime.tryParse(json['submittedAt'] as String)
            : null,
        updatedAt: json['updatedAt'] != null
            ? DateTime.tryParse(json['updatedAt'] as String)
            : null,
      );
}
