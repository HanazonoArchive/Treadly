import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../core/toast.dart';
import '../../models/app_user_record.dart';
import '../../models/inquiry.dart';
import '../../models/user_report.dart';
import '../auth_controller.dart';
import '../inquiry/inquiry_controller.dart';

/// Handles staff-to-admin user reports and admin moderation actions
/// (blocking, unblocking, and terminating user accounts).
class AdminController extends GetxController {
  final RxList<UserReport> reports = <UserReport>[].obs;
  final RxList<AppUserRecord> users = <AppUserRecord>[].obs;
  final RxBool isLoadingReports = false.obs;
  final RxBool isLoadingUsers = false.obs;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _reportsSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _usersSub;
  final List<Worker> _authWorkers = [];

  int get pendingReportsCount =>
      reports.where((r) => r.status == ReportStatus.pending).length;

  int get blockedUsersCount =>
      users.where((u) => u.isBlocked).length;

  int get terminatedUsersCount =>
      users.where((u) => u.isTerminated).length;

  @override
  void onInit() {
    super.onInit();
    _syncStreamsForCurrentSession();
    try {
      if (Get.isRegistered<AuthController>()) {
        final auth = Get.find<AuthController>();
        _authWorkers.add(ever(auth.userId, (_) => _syncStreamsForCurrentSession()));
        _authWorkers.add(ever(auth.userEmail, (_) => _syncStreamsForCurrentSession()));
        _authWorkers.add(ever(auth.userRole, (_) => _syncStreamsForCurrentSession()));
        _authWorkers.add(ever(auth.isGuest, (_) => _syncStreamsForCurrentSession()));
      }
    } catch (_) {}
  }

  @override
  void onClose() {
    for (final w in _authWorkers) {
      w.dispose();
    }
    _authWorkers.clear();
    stopAdminStreams();
    super.onClose();
  }

  void _syncStreamsForCurrentSession() {
    try {
      if (Get.isRegistered<AuthController>()) {
        final auth = Get.find<AuthController>();
        if (!auth.isGuest.value && auth.isAdmin) {
          startAdminStreams();
          return;
        }
      }
    } catch (_) {}
    stopAdminStreams();
  }

  void startAdminStreams() {
    _startReportsStream();
    _startUsersStream();
  }

  void stopAdminStreams() {
    _reportsSub?.cancel();
    _reportsSub = null;
    _usersSub?.cancel();
    _usersSub = null;
  }

  void _startReportsStream() {
    _reportsSub?.cancel();
    try {
      isLoadingReports.value = true;
      _reportsSub = FirebaseFirestore.instance
          .collection('reports')
          .snapshots()
          .listen(
        (snapshot) {
          final parsed = snapshot.docs
              .map((doc) => UserReport.fromJson(doc.data(), docId: doc.id))
              .toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
          reports.assignAll(parsed);
          isLoadingReports.value = false;
        },
        onError: (e) {
          debugPrint('[AdminController] Reports stream note: $e');
          isLoadingReports.value = false;
        },
      );
    } catch (e) {
      debugPrint('[AdminController] Reports init note: $e');
      isLoadingReports.value = false;
    }
  }

  void _startUsersStream() {
    _usersSub?.cancel();
    try {
      isLoadingUsers.value = true;
      _usersSub = FirebaseFirestore.instance
          .collection('users')
          .snapshots()
          .listen(
        (snapshot) {
          final Map<String, AppUserRecord> deduped = {};
          for (final doc in snapshot.docs) {
            final record = AppUserRecord.fromJson(doc.data(), docId: doc.id);
            final key = record.email.isNotEmpty
                ? record.email.toLowerCase()
                : record.uid;
            final existing = deduped[key];
            if (existing == null) {
              deduped[key] = record;
            } else {
              // Prefer terminated > blocked > active, or newer update timestamp
              if (record.isTerminated && !existing.isTerminated) {
                deduped[key] = record;
              } else if (record.isBlocked && existing.isActive) {
                deduped[key] = record;
              } else if (record.status == existing.status &&
                  (record.updatedAt?.millisecondsSinceEpoch ?? 0) >
                      (existing.updatedAt?.millisecondsSinceEpoch ?? 0)) {
                deduped[key] = record;
              }
            }
          }
          final list = deduped.values.toList()
            ..sort((a, b) {
              final orderA = a.isAdmin ? 2 : (a.isStaff ? 1 : 0);
              final orderB = b.isAdmin ? 2 : (b.isStaff ? 1 : 0);
              if (orderA != orderB) return orderA.compareTo(orderB);
              return a.name.toLowerCase().compareTo(b.name.toLowerCase());
            });
          users.assignAll(list);
          isLoadingUsers.value = false;
        },
        onError: (e) {
          debugPrint('[AdminController] Users stream note: $e');
          isLoadingUsers.value = false;
        },
      );
    } catch (e) {
      debugPrint('[AdminController] Users init note: $e');
      isLoadingUsers.value = false;
    }
  }

  Future<void> refreshAll() async {
    try {
      final repSnap = await FirebaseFirestore.instance.collection('reports').get();
      final parsedReps = repSnap.docs
          .map((doc) => UserReport.fromJson(doc.data(), docId: doc.id))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      reports.assignAll(parsedReps);

      final userSnap = await FirebaseFirestore.instance.collection('users').get();
      final parsedUsers = userSnap.docs
          .map((doc) => AppUserRecord.fromJson(doc.data(), docId: doc.id))
          .toList();
      users.assignAll(parsedUsers);
    } catch (e) {
      debugPrint('[AdminController] Refresh note: $e');
    }
  }

  /// Submits a staff report about a customer to the admin queue.
  Future<UserReport> submitReport({
    required String reportedUserId,
    required String reportedUserName,
    String reportedUserEmail = '',
    required String inquiryId,
    required String reason,
    String details = '',
  }) async {
    String staffId = 'staff';
    String staffName = 'Staff';
    try {
      if (Get.isRegistered<AuthController>()) {
        final auth = Get.find<AuthController>();
        staffId = auth.userId.value.isNotEmpty
            ? auth.userId.value
            : auth.userEmail.value;
        staffName = auth.displayName.value;
      }
    } catch (_) {}

    final now = DateTime.now();
    final reportId = 'RPT-${now.millisecondsSinceEpoch.toString().substring(7)}';
    final report = UserReport(
      id: reportId,
      reportedUserId: reportedUserId,
      reportedUserName: reportedUserName,
      reportedUserEmail: reportedUserEmail,
      reportedByStaffId: staffId,
      reportedByStaffName: staffName,
      inquiryId: inquiryId,
      reason: reason.trim(),
      details: details.trim(),
      status: ReportStatus.pending,
      createdAt: now,
      updatedAt: now,
    );

    reports.insert(0, report);

    try {
      await FirebaseFirestore.instance
          .collection('reports')
          .doc(reportId)
          .set(report.toJson());
    } catch (e) {
      debugPrint('[AdminController] Error writing report: $e');
    }

    showToast('Report sent to Admin');
    return report;
  }

  /// Resolves a user's email from known records when only userId is available.
  String _resolveUserEmail(String userId, String? providedEmail) {
    final cleanProvided = (providedEmail ?? '').trim().toLowerCase();
    if (cleanProvided.contains('@')) return cleanProvided;
    final match = users.firstWhereOrNull((u) => u.uid == userId);
    if (match != null && match.email.contains('@')) return match.email;
    return '';
  }

  bool _isProtectedAdmin(String userId, String? email) {
    final cleanEmail = _resolveUserEmail(userId, email);
    if (AuthController.isAdminEmail(cleanEmail)) return true;
    final match = users.firstWhereOrNull((u) => u.uid == userId);
    if (match != null && match.isAdmin) return true;
    try {
      if (Get.isRegistered<AuthController>()) {
        final auth = Get.find<AuthController>();
        if (auth.userId.value == userId && auth.isAdmin) return true;
      }
    } catch (_) {}
    return false;
  }

  /// Blocks a user so they cannot sign in or stay active, reversible via unblock.
  Future<bool> blockUser({
    required String userId,
    String? email,
    String reason = 'Blocked due to trolling or policy violation.',
    String? reportId,
  }) async {
    if (userId.isEmpty || userId == 'guest') {
      showToast('Guest sessions cannot be blocked directly.');
      return false;
    }
    if (_isProtectedAdmin(userId, email)) {
      showToast('Administrator accounts cannot be blocked.');
      return false;
    }

    final cleanEmail = _resolveUserEmail(userId, email);
    final cleanReason = reason.trim().isNotEmpty
        ? reason.trim()
        : 'Blocked by administrator.';

    // Optimistic local state update
    for (int i = 0; i < users.length; i++) {
      final u = users[i];
      if (u.uid == userId || (cleanEmail.isNotEmpty && u.email == cleanEmail)) {
        users[i] = u.copyWith(
          status: 'blocked',
          statusReason: cleanReason,
          updatedAt: DateTime.now(),
        );
      }
    }
    users.refresh();

    await _resolveMatchingReports(
      userId: userId,
      reportId: reportId,
      action: 'blocked',
    );

    await _applyStatusToFirestoreUserDocs(
      userId: userId,
      email: cleanEmail,
      payload: {
        'status': 'blocked',
        'status_reason': cleanReason,
        'blocked_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      },
    );

    showToast('User blocked');
    return true;
  }

  /// Restores a previously blocked user back to active status.
  Future<bool> unblockUser({
    required String userId,
    String? email,
  }) async {
    final target = users.firstWhereOrNull((u) => u.uid == userId);
    if (target != null && target.isTerminated) {
      showToast('Terminated accounts cannot be restored.');
      return false;
    }

    final cleanEmail = _resolveUserEmail(userId, email);
    for (int i = 0; i < users.length; i++) {
      final u = users[i];
      if (u.uid == userId || (cleanEmail.isNotEmpty && u.email == cleanEmail)) {
        users[i] = u.copyWith(
          status: 'active',
          statusReason: '',
          updatedAt: DateTime.now(),
        );
      }
    }
    users.refresh();

    await _applyStatusToFirestoreUserDocs(
      userId: userId,
      email: cleanEmail,
      payload: {
        'status': 'active',
        'status_reason': '',
        'updated_at': DateTime.now().toIso8601String(),
      },
    );

    showToast('User unblocked');
    return true;
  }

  /// Permanently terminates a user account and closes their open chats/orders.
  Future<bool> terminateUser({
    required String userId,
    String? email,
    String reason = 'Account terminated by administrator.',
    String? reportId,
  }) async {
    if (userId.isEmpty || userId == 'guest') {
      showToast('Guest sessions cannot be terminated directly.');
      return false;
    }
    if (_isProtectedAdmin(userId, email)) {
      showToast('Administrator accounts cannot be terminated.');
      return false;
    }

    final cleanEmail = _resolveUserEmail(userId, email);
    final cleanReason = reason.trim().isNotEmpty
        ? reason.trim()
        : 'Account terminated by administrator.';

    for (int i = 0; i < users.length; i++) {
      final u = users[i];
      if (u.uid == userId || (cleanEmail.isNotEmpty && u.email == cleanEmail)) {
        users[i] = u.copyWith(
          status: 'terminated',
          statusReason: cleanReason,
          updatedAt: DateTime.now(),
        );
      }
    }
    users.refresh();

    await _resolveMatchingReports(
      userId: userId,
      reportId: reportId,
      action: 'terminated',
    );

    await _applyStatusToFirestoreUserDocs(
      userId: userId,
      email: cleanEmail,
      payload: {
        'status': 'terminated',
        'status_reason': cleanReason,
        'terminated_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      },
    );

    await _cancelUserOpenInquiries(userId: userId, email: cleanEmail);

    showToast('User account terminated');
    return true;
  }

  Future<void> dismissReport(String reportId) async {
    final now = DateTime.now();
    for (int i = 0; i < reports.length; i++) {
      if (reports[i].id == reportId) {
        reports[i] = reports[i].copyWith(
          status: ReportStatus.dismissed,
          resolutionAction: 'dismissed',
          updatedAt: now,
        );
      }
    }
    reports.refresh();

    try {
      await FirebaseFirestore.instance.collection('reports').doc(reportId).set({
        'status': ReportStatus.dismissed.value,
        'resolution_action': 'dismissed',
        'updated_at': now.toIso8601String(),
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('[AdminController] Error dismissing report: $e');
    }

    showToast('Report dismissed');
  }

  Future<void> _resolveMatchingReports({
    required String userId,
    String? reportId,
    required String action,
  }) async {
    final now = DateTime.now();
    final List<String> updatedIds = [];

    for (int i = 0; i < reports.length; i++) {
      final r = reports[i];
      final matchesTarget = r.id == reportId ||
          (r.reportedUserId == userId && r.status == ReportStatus.pending);
      if (matchesTarget) {
        reports[i] = r.copyWith(
          status: ReportStatus.resolved,
          resolutionAction: action,
          updatedAt: now,
        );
        updatedIds.add(r.id);
      }
    }
    if (reportId != null && !updatedIds.contains(reportId)) {
      updatedIds.add(reportId);
    }
    reports.refresh();

    for (final id in updatedIds) {
      try {
        await FirebaseFirestore.instance.collection('reports').doc(id).set({
          'status': ReportStatus.resolved.value,
          'resolution_action': action,
          'updated_at': now.toIso8601String(),
        }, SetOptions(merge: true));
      } catch (e) {
        debugPrint('[AdminController] Error resolving report $id: $e');
      }
    }
  }

  Future<void> _applyStatusToFirestoreUserDocs({
    required String userId,
    required String email,
    required Map<String, dynamic> payload,
  }) async {
    try {
      final usersRef = FirebaseFirestore.instance.collection('users');
      await usersRef.doc(userId).set(
        {'user_id': userId, ...payload},
        SetOptions(merge: true),
      );
      if (email.isNotEmpty) {
        final snap = await usersRef.where('email', isEqualTo: email).get();
        for (final doc in snap.docs) {
          if (doc.id == userId) continue;
          await doc.reference.set(payload, SetOptions(merge: true));
        }
      }
    } catch (e) {
      debugPrint('[AdminController] Firestore user status update note: $e');
    }
  }

  Future<void> _cancelUserOpenInquiries({
    required String userId,
    required String email,
  }) async {
    try {
      if (Get.isRegistered<InquiryController>()) {
        final inqCtrl = Get.find<InquiryController>();
        final toCancel = inqCtrl.inquiries.where((inq) {
          final owned = inq.userId == userId ||
              (email.isNotEmpty && inq.userId.toLowerCase() == email);
          return owned && inq.status != InquiryStatus.completed && inq.status != InquiryStatus.cancelled;
        }).toList();
        for (final inq in toCancel) {
          await inqCtrl.updateInquiryStatus(inq.id, InquiryStatus.cancelled);
        }
      }
    } catch (_) {}

    try {
      final inqRef = FirebaseFirestore.instance.collection('inquiries');
      final byUid = await inqRef.where('user_id', isEqualTo: userId).get();
      for (final doc in byUid.docs) {
        final status = InquiryStatusX.fromString(doc.data()['status'] as String?);
        if (status != InquiryStatus.completed && status != InquiryStatus.cancelled) {
          await doc.reference.set({
            'status': InquiryStatus.cancelled.value,
            'updated_at': DateTime.now().toIso8601String(),
          }, SetOptions(merge: true));
        }
      }
    } catch (e) {
      debugPrint('[AdminController] Firestore inquiry cleanup note: $e');
    }
  }
}
