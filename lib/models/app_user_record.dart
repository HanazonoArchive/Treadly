import 'package:cloud_firestore/cloud_firestore.dart';

/// Represents a registered account in the `users` Firestore collection
/// for Admin moderation (block, unblock, terminate).
class AppUserRecord {
  final String uid;
  final String name;
  final String email;
  final String avatarUrl;
  final String role; // 'customer' | 'staff' | 'admin'
  final String status; // 'active' | 'blocked' | 'terminated'
  final String statusReason;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const AppUserRecord({
    required this.uid,
    required this.name,
    required this.email,
    this.avatarUrl = '',
    this.role = 'customer',
    this.status = 'active',
    this.statusReason = '',
    this.createdAt,
    this.updatedAt,
  });

  bool get isAdmin =>
      role.trim().toLowerCase() == 'admin' ||
      email.trim().toLowerCase() == 'admin@treadly.com';

  bool get isStaff =>
      !isAdmin &&
      (role.trim().toLowerCase() == 'staff' ||
          email.trim().toLowerCase().endsWith('@treadly.com'));

  bool get isBlocked => status.trim().toLowerCase() == 'blocked';
  bool get isTerminated => status.trim().toLowerCase() == 'terminated';
  bool get isActive => !isBlocked && !isTerminated;

  String get roleLabel {
    if (isAdmin) return 'Admin';
    if (isStaff) return 'Staff';
    return 'Customer';
  }

  String get statusLabel {
    if (isTerminated) return 'Terminated';
    if (isBlocked) return 'Blocked';
    return 'Active';
  }

  AppUserRecord copyWith({
    String? uid,
    String? name,
    String? email,
    String? avatarUrl,
    String? role,
    String? status,
    String? statusReason,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return AppUserRecord(
      uid: uid ?? this.uid,
      name: name ?? this.name,
      email: email ?? this.email,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      role: role ?? this.role,
      status: status ?? this.status,
      statusReason: statusReason ?? this.statusReason,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  static DateTime? _parseDate(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is String) return DateTime.tryParse(raw);
    return null;
  }

  factory AppUserRecord.fromJson(Map<String, dynamic> json, {String? docId}) {
    final email = (json['email'] as String? ?? '').trim().toLowerCase();
    final rawRole = (json['role'] as String? ?? '').trim().toLowerCase();
    final resolvedRole = rawRole.isNotEmpty
        ? rawRole
        : (email == 'admin@treadly.com'
            ? 'admin'
            : (email.endsWith('@treadly.com') ? 'staff' : 'customer'));

    final rawUid = (json['user_id'] as String? ?? '').trim();
    final rawStatus = (json['status'] as String? ?? 'active').trim().toLowerCase();
    final status = (rawStatus == 'blocked' || rawStatus == 'terminated')
        ? rawStatus
        : 'active';

    return AppUserRecord(
      uid: rawUid.isNotEmpty ? rawUid : (docId ?? ''),
      name: (json['name'] as String? ?? '').trim().isNotEmpty
          ? (json['name'] as String).trim()
          : (email.contains('@') ? email.split('@').first : 'User'),
      email: email,
      avatarUrl: (json['avatar_url'] as String? ?? '').trim(),
      role: resolvedRole,
      status: status,
      statusReason: (json['status_reason'] as String? ?? '').trim(),
      createdAt: _parseDate(json['created_at']),
      updatedAt: _parseDate(json['updated_at']),
    );
  }

  Map<String, dynamic> toJson() => {
        'user_id': uid,
        'name': name,
        'email': email,
        'avatar_url': avatarUrl,
        'role': role,
        'status': status,
        'status_reason': statusReason,
      };
}
