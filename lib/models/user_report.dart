import 'package:cloud_firestore/cloud_firestore.dart';

enum ReportStatus {
  pending,
  resolved,
  dismissed;
}

extension ReportStatusX on ReportStatus {
  String get value {
    switch (this) {
      case ReportStatus.pending:
        return 'pending';
      case ReportStatus.resolved:
        return 'resolved';
      case ReportStatus.dismissed:
        return 'dismissed';
    }
  }

  String get label {
    switch (this) {
      case ReportStatus.pending:
        return 'Pending';
      case ReportStatus.resolved:
        return 'Resolved';
      case ReportStatus.dismissed:
        return 'Dismissed';
    }
  }

  static ReportStatus fromString(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'resolved':
        return ReportStatus.resolved;
      case 'dismissed':
        return ReportStatus.dismissed;
      case 'pending':
      default:
        return ReportStatus.pending;
    }
  }
}

/// A staff-submitted report against a trolling or abusive customer.
class UserReport {
  final String id;
  final String reportedUserId;
  final String reportedUserName;
  final String reportedUserEmail;
  final String reportedByStaffId;
  final String reportedByStaffName;
  final String inquiryId;
  final String reason;
  final String details;
  final ReportStatus status;
  final String? resolutionAction;
  final DateTime createdAt;
  final DateTime updatedAt;

  const UserReport({
    required this.id,
    required this.reportedUserId,
    required this.reportedUserName,
    this.reportedUserEmail = '',
    required this.reportedByStaffId,
    required this.reportedByStaffName,
    required this.inquiryId,
    required this.reason,
    this.details = '',
    this.status = ReportStatus.pending,
    this.resolutionAction,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isPending => status == ReportStatus.pending;

  UserReport copyWith({
    String? id,
    String? reportedUserId,
    String? reportedUserName,
    String? reportedUserEmail,
    String? reportedByStaffId,
    String? reportedByStaffName,
    String? inquiryId,
    String? reason,
    String? details,
    ReportStatus? status,
    String? resolutionAction,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return UserReport(
      id: id ?? this.id,
      reportedUserId: reportedUserId ?? this.reportedUserId,
      reportedUserName: reportedUserName ?? this.reportedUserName,
      reportedUserEmail: reportedUserEmail ?? this.reportedUserEmail,
      reportedByStaffId: reportedByStaffId ?? this.reportedByStaffId,
      reportedByStaffName: reportedByStaffName ?? this.reportedByStaffName,
      inquiryId: inquiryId ?? this.inquiryId,
      reason: reason ?? this.reason,
      details: details ?? this.details,
      status: status ?? this.status,
      resolutionAction: resolutionAction ?? this.resolutionAction,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'reported_user_id': reportedUserId,
        'reported_user_name': reportedUserName,
        'reported_user_email': reportedUserEmail,
        'reported_by_staff_id': reportedByStaffId,
        'reported_by_staff_name': reportedByStaffName,
        'inquiry_id': inquiryId,
        'reason': reason,
        'details': details,
        'status': status.value,
        'resolution_action': resolutionAction,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  static DateTime _parseDate(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is String) return DateTime.tryParse(raw) ?? DateTime.now();
    return DateTime.now();
  }

  factory UserReport.fromJson(Map<String, dynamic> json, {String? docId}) {
    final rawId = (json['id'] as String? ?? '').trim();
    return UserReport(
      id: rawId.isNotEmpty ? rawId : (docId ?? ''),
      reportedUserId: json['reported_user_id'] as String? ?? '',
      reportedUserName: json['reported_user_name'] as String? ?? 'Customer',
      reportedUserEmail: json['reported_user_email'] as String? ?? '',
      reportedByStaffId: json['reported_by_staff_id'] as String? ?? '',
      reportedByStaffName: json['reported_by_staff_name'] as String? ?? 'Staff',
      inquiryId: json['inquiry_id'] as String? ?? '',
      reason: json['reason'] as String? ?? 'Trolling / Abuse',
      details: json['details'] as String? ?? '',
      status: ReportStatusX.fromString(json['status'] as String?),
      resolutionAction: json['resolution_action'] as String?,
      createdAt: _parseDate(json['created_at']),
      updatedAt: _parseDate(json['updated_at']),
    );
  }
}
