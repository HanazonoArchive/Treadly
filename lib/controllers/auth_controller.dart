import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/firebase_sync_service.dart';
import 'inquiry/inquiry_controller.dart';
import 'sync_controller.dart';
import '../core/toast.dart';

class AuthController extends GetxController {
  final RxBool isGuest = true.obs;
  final RxString displayName = 'Guest'.obs;
  final RxString userEmail = ''.obs;
  final RxString userId = ''.obs;
  final RxString avatarUrl = ''.obs;
  final RxString userRole = 'customer'.obs;
  final RxBool hasTokenClaims = false.obs;
  final RxString accountStatus = 'active'.obs;
  final RxBool isLoading = false.obs;
  int _profileEditRevision = 0;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _userStatusSub;

  static bool isAdminEmail(String email) =>
      email.trim().toLowerCase() == 'admin@treadly.com';

  static bool isStaffEmail(String email) {
    final clean = email.trim().toLowerCase();
    return clean.endsWith('@treadly.com') && !isAdminEmail(clean);
  }

  /// Extracts `admin`, `staff`, or `customer` from Firebase Auth ID token
  /// custom claims, or returns `null` when no role claim is set.
  static String? roleFromClaims(Map<String, dynamic>? claims) {
    if (claims == null) return null;
    final rawRole = claims['role'];
    if (rawRole is String) {
      final normalized = rawRole.trim().toLowerCase();
      if (normalized == 'admin' ||
          normalized == 'staff' ||
          normalized == 'customer') {
        return normalized;
      }
    }
    if (claims['admin'] == true) return 'admin';
    if (claims['staff'] == true) return 'staff';
    return null;
  }

  bool get isAdmin {
    final role = userRole.value.trim().toLowerCase();
    if (hasTokenClaims.value) {
      return role == 'admin';
    }
    return role == 'admin' || isAdminEmail(userEmail.value);
  }

  bool get isStaff {
    if (isAdmin) return false;
    final role = userRole.value.trim().toLowerCase();
    if (hasTokenClaims.value) {
      return role == 'staff';
    }
    return role == 'staff' || isStaffEmail(userEmail.value);
  }

  @override
  void onInit() {
    super.onInit();
    _checkInitialSession();
  }

  Future<void> _checkInitialSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedUid = prefs.getString('auth_user_id');
      final savedEmail = prefs.getString('auth_user_email');
      final savedName = prefs.getString('auth_display_name');
      final savedAvatar = prefs.getString('auth_avatar_url');
      final savedRole = prefs.getString('auth_user_role');

      if (savedUid != null && savedUid.isNotEmpty) {
        final rev = _profileEditRevision;
        final email = savedEmail ?? '';
        final fallbackRole = isAdminEmail(email)
            ? 'admin'
            : (isStaffEmail(email) ? 'staff' : 'customer');
        _setAuthenticatedUserDirect(
          newUserId: savedUid,
          email: email,
          name: (savedName != null && savedName.trim().isNotEmpty)
              ? savedName.trim()
              : _fallbackNameFromEmail(email),
          avatar: savedAvatar ?? '',
          role: (savedRole != null && savedRole.trim().isNotEmpty)
              ? savedRole.trim().toLowerCase()
              : fallbackRole,
          status: 'active',
          persist: false,
        );
        await _verifyRestoredSession(email, savedUid, rev);
      }
    } catch (e) {
      debugPrint('[AuthController] SharedPreferences restore note: $e');
    }
  }

  String _fallbackNameFromEmail(String email) {
    final trimmed = email.trim();
    if (trimmed.contains('@')) {
      return trimmed.split('@').first;
    }
    return 'Driver';
  }

  Future<String?> _readTokenClaimRole(
    fb.User user, {
    bool forceRefresh = true,
  }) async {
    fb.IdTokenResult tokenResult;
    try {
      tokenResult = await user.getIdTokenResult(forceRefresh);
    } catch (_) {
      tokenResult = await user.getIdTokenResult(false);
    }
    hasTokenClaims.value = true;
    return roleFromClaims(tokenResult.claims);
  }

  Future<void> _verifyRestoredSession(
    String savedEmail,
    String savedUid,
    int editRev,
  ) async {
    try {
      final user = fb.FirebaseAuth.instance.currentUser ??
          await fb.FirebaseAuth.instance
              .authStateChanges()
              .first
              .timeout(const Duration(seconds: 8));
      final authEmail = user?.email?.trim().toLowerCase() ?? '';
      if (user == null || authEmail != savedEmail.trim().toLowerCase()) {
        await signOut(silent: true);
        return;
      }

      // Read signed custom claims first, then refresh profile & moderation status.
      final claimRole = await _readTokenClaimRole(user, forceRefresh: true);
      final profile = await _loadOrCreateProfile(
        authEmail,
        user.uid,
        claimRole: claimRole,
      );
      if (profile.status == 'blocked' || profile.status == 'terminated') {
        await signOut(silent: true);
        showToast(_blockedMessage(profile.status, profile.statusReason));
        return;
      }
      if (_profileEditRevision != editRev || userId.value.isEmpty) return;

      final resolvedUid = profile.uid.isNotEmpty ? profile.uid : savedUid;
      userId.value = resolvedUid;
      displayName.value = profile.name;
      avatarUrl.value = profile.avatar;
      userRole.value = profile.role;
      accountStatus.value = profile.status;
      await _persistSession(
        resolvedUid,
        authEmail,
        profile.name,
        profile.avatar,
        role: profile.role,
      );
      _startUserStatusListener(resolvedUid);
      await _syncStaffNameCacheIfNeeded(profile.name);
    } catch (e) {
      debugPrint('[AuthController] Session verification note: $e');
    }
  }

  void _setAuthenticatedUserDirect({
    required String newUserId,
    required String email,
    required String name,
    required String avatar,
    String role = 'customer',
    String status = 'active',
    bool persist = true,
  }) {
    userEmail.value = email;
    displayName.value = name;
    avatarUrl.value = avatar;
    userRole.value = role;
    accountStatus.value = status;
    userId.value = newUserId;
    isGuest.value = false;

    if (persist) {
      _persistSession(newUserId, email, name, avatar, role: role);
    }

    if (Get.isRegistered<SyncController>()) {
      Get.find<SyncController>().syncUserData(newUserId);
    }

    if (Get.isRegistered<InquiryController>()) {
      Get.find<InquiryController>().onUserSessionChanged();
    }
  }

  Future<void> updateDisplayName(String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    _profileEditRevision++;
    displayName.value = trimmed;

    try {
      final prefs = await SharedPreferences.getInstance();
      if (userId.value.isNotEmpty) {
        await prefs.setString('auth_display_name', trimmed);
      }
      if (isStaff) {
        await prefs.setString('latest_staff_name', trimmed);
        await prefs.setString('staff_display_name', trimmed);
      }
    } catch (_) {}

    try {
      final currentUser = fb.FirebaseAuth.instance.currentUser;
      if (currentUser != null) {
        await currentUser.updateDisplayName(trimmed);
      }
    } catch (_) {}

    if (userId.value.isNotEmpty) {
      await _syncProfileAcrossDocs(
        name: trimmed,
        avatar: avatarUrl.value,
      );
    }

    if (isStaff && Get.isRegistered<InquiryController>()) {
      final staffId = userId.value.isNotEmpty ? userId.value : userEmail.value;
      await Get.find<InquiryController>().updateStaffDisplayName(
        staffId: staffId,
        newDisplayName: trimmed,
      );
    }
  }

  Future<void> updateAvatarUrl(String newAvatarUrl) async {
    final trimmed = newAvatarUrl.trim();
    if (trimmed.isEmpty) return;
    _profileEditRevision++;
    avatarUrl.value = trimmed;

    try {
      final prefs = await SharedPreferences.getInstance();
      if (userId.value.isNotEmpty) {
        await prefs.setString('auth_avatar_url', trimmed);
      }
    } catch (_) {}

    try {
      final currentUser = fb.FirebaseAuth.instance.currentUser;
      if (currentUser != null) {
        await currentUser.updatePhotoURL(trimmed);
      }
    } catch (_) {}

    if (userId.value.isNotEmpty) {
      await _syncProfileAcrossDocs(
        name: displayName.value,
        avatar: trimmed,
      );
    }
  }

  Future<void> _syncProfileAcrossDocs({
    required String name,
    required String avatar,
  }) async {
    final uid = userId.value.trim();
    final email = userEmail.value.trim().toLowerCase();
    if (uid.isEmpty) return;

    try {
      await FirebaseSyncService.instance.syncProfile(
        userId: uid,
        name: name,
        email: email,
        avatarUrl: avatar,
      );
    } catch (e) {
      debugPrint('[AuthController] Primary profile sync note: $e');
    }

    try {
      final authUid = fb.FirebaseAuth.instance.currentUser?.uid;
      if (authUid != null && authUid.isNotEmpty && authUid != uid) {
        await FirebaseSyncService.instance.syncProfile(
          userId: authUid,
          name: name,
          email: email,
          avatarUrl: avatar,
        );
      }
    } catch (_) {}

    if (email.isNotEmpty) {
      try {
        final snap = await FirebaseFirestore.instance
            .collection('users')
            .where('email', isEqualTo: email)
            .get();
        for (final doc in snap.docs) {
          if (doc.id == uid) continue;
          await doc.reference.set({
            'name': name,
            'avatar_url': avatar,
            'updated_at': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        }
      } catch (_) {}
    }
  }

  Future<void> _syncStaffNameCacheIfNeeded(String name) async {
    if (isStaff && name.trim().isNotEmpty && name.trim().toLowerCase() != 'staff') {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('latest_staff_name', name.trim());
        await prefs.setString('staff_display_name', name.trim());
      } catch (_) {}
      if (Get.isRegistered<InquiryController>()) {
        Get.find<InquiryController>().activeStaffDisplayName.value = name.trim();
      }
    }
  }

  Future<void> _persistSession(
    String uid,
    String email,
    String name,
    String avatar, {
    String role = 'customer',
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('auth_user_id', uid);
      await prefs.setString('auth_user_email', email);
      await prefs.setString('auth_display_name', name);
      await prefs.setString('auth_avatar_url', avatar);
      await prefs.setString('auth_user_role', role);
    } catch (_) {}
  }

  Future<void> _clearPersistedSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('auth_user_id');
      await prefs.remove('auth_user_email');
      await prefs.remove('auth_display_name');
      await prefs.remove('auth_avatar_url');
      await prefs.remove('auth_user_role');
    } catch (_) {}
  }

  String _blockedMessage(String status, String reason) {
    final cleanReason = reason.trim();
    final suffix = cleanReason.isNotEmpty ? ' Reason: $cleanReason' : '';
    if (status == 'terminated') {
      return 'Your account has been terminated by an administrator.$suffix';
    }
    return 'Your account has been blocked by an administrator.$suffix';
  }

  void _startUserStatusListener(String uid) {
    _userStatusSub?.cancel();
    if (uid.isEmpty || isAdmin) return;
    try {
      _userStatusSub = FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .snapshots()
          .listen(
        (doc) async {
          if (!doc.exists || isGuest.value || isAdmin) return;
          final data = doc.data() ?? <String, dynamic>{};
          final status = (data['status'] as String? ?? 'active').trim().toLowerCase();
          final reason = (data['status_reason'] as String? ?? '').trim();
          final role = (data['role'] as String? ?? '').trim().toLowerCase();
          if (!hasTokenClaims.value && role.isNotEmpty && role != userRole.value) {
            userRole.value = role;
          }
          if (status == 'blocked' || status == 'terminated') {
            _userStatusSub?.cancel();
            _userStatusSub = null;
            await signOut(silent: true);
            Get.until((route) => route.isFirst);
            showToast(_blockedMessage(status, reason));
          }
        },
        onError: (e) {
          debugPrint('[AuthController] Status listener note: $e');
        },
      );
    } catch (e) {
      debugPrint('[AuthController] Status listener init note: $e');
    }
  }

  /// Signs in with Firebase Authentication
  Future<bool> signIn({required String email, required String password}) async {
    isLoading.value = true;
    final cleanEmail = email.trim().toLowerCase();

    try {
      final credential = await fb.FirebaseAuth.instance.signInWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );
      final claimRole = await _readTokenClaimRole(
        credential.user!,
        forceRefresh: true,
      );
      final profile = await _loadOrCreateProfile(
        cleanEmail,
        credential.user!.uid,
        claimRole: claimRole,
      );

      if (profile.status == 'blocked' || profile.status == 'terminated') {
        await fb.FirebaseAuth.instance.signOut();
        await _clearPersistedSession();
        hasTokenClaims.value = false;
        isLoading.value = false;
        showToast(_blockedMessage(profile.status, profile.statusReason));
        return false;
      }

      _setAuthenticatedUserDirect(
        newUserId: profile.uid,
        email: cleanEmail,
        name: profile.name,
        avatar: profile.avatar,
        role: profile.role,
        status: profile.status,
        persist: false,
      );
      await _persistSession(
        profile.uid,
        cleanEmail,
        profile.name,
        profile.avatar,
        role: profile.role,
      );
      _startUserStatusListener(profile.uid);
      await _syncStaffNameCacheIfNeeded(profile.name);

      isLoading.value = false;
      if (claimRole == null &&
          (isAdminEmail(cleanEmail) || isStaffEmail(cleanEmail))) {
        debugPrint(
          '[AuthController] $cleanEmail signed in without staff/admin custom claims; run scripts/set_custom_claims.mjs.',
        );
        showToast(
          'Signed in as customer — staff/admin access requires Firebase custom claims.',
        );
      } else {
        showToast('Signed in as ${displayName.value}');
      }
      return true;
    } on fb.FirebaseAuthException catch (e) {
      isLoading.value = false;
      showToast(_authErrorMessage(e.code));
      return false;
    } catch (e) {
      debugPrint('[AuthController] Sign-in error: $e');
      isLoading.value = false;
      showToast('Could not reach the server. Check your connection and try again.');
      return false;
    }
  }

  /// Creates a Firebase Authentication account
  Future<bool> signUp({required String email, required String password}) async {
    final cleanEmail = email.trim().toLowerCase();

    if (cleanEmail.endsWith('@treadly.com')) {
      showToast('Staff and admin accounts are created by the administrator. Please sign in instead.');
      return false;
    }

    isLoading.value = true;
    try {
      final credential = await fb.FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );
      final claimRole = await _readTokenClaimRole(
        credential.user!,
        forceRefresh: false,
      );
      final profile = await _loadOrCreateProfile(
        cleanEmail,
        credential.user!.uid,
        claimRole: claimRole,
      );

      if (profile.status == 'blocked' || profile.status == 'terminated') {
        await fb.FirebaseAuth.instance.signOut();
        await _clearPersistedSession();
        hasTokenClaims.value = false;
        isLoading.value = false;
        showToast(_blockedMessage(profile.status, profile.statusReason));
        return false;
      }

      _setAuthenticatedUserDirect(
        newUserId: profile.uid,
        email: cleanEmail,
        name: profile.name,
        avatar: profile.avatar,
        role: profile.role,
        status: profile.status,
        persist: false,
      );
      await _persistSession(
        profile.uid,
        cleanEmail,
        profile.name,
        profile.avatar,
        role: profile.role,
      );
      _startUserStatusListener(profile.uid);

      isLoading.value = false;
      showToast('Welcome to Treadly, ${displayName.value}!');
      return true;
    } on fb.FirebaseAuthException catch (e) {
      isLoading.value = false;
      showToast(_authErrorMessage(e.code));
      return false;
    } catch (e) {
      debugPrint('[AuthController] Sign-up error: $e');
      isLoading.value = false;
      showToast('Could not reach the server. Check your connection and try again.');
      return false;
    }
  }

  Future<({
    String uid,
    String name,
    String avatar,
    String role,
    String status,
    String statusReason,
  })> _loadOrCreateProfile(
    String cleanEmail,
    String authUid, {
    String? claimRole,
  }) async {
    final users = FirebaseFirestore.instance.collection('users');
    final directDoc = await users.doc(authUid).get();
    final emailSnap = await users.where('email', isEqualTo: cleanEmail).get();

    final docsById = <String, DocumentSnapshot<Map<String, dynamic>>>{};
    if (directDoc.exists) {
      docsById[directDoc.id] = directDoc;
    }
    for (final doc in emailSnap.docs) {
      docsById[doc.id] = doc;
    }

    final defaultName = _fallbackNameFromEmail(cleanEmail);
    // Custom claims from Firebase Auth are authoritative when verified.
    final defaultRole = claimRole ??
        (hasTokenClaims.value
            ? 'customer'
            : (isAdminEmail(cleanEmail)
                ? 'admin'
                : (isStaffEmail(cleanEmail) ? 'staff' : 'customer')));
    final fbUser = fb.FirebaseAuth.instance.currentUser;

    if (docsById.isNotEmpty) {
      final canonicalUid = authUid;

      // Prefer the richest/most recently updated name and avatar across any matching docs
      String bestName = '';
      String bestAvatar = '';
      String resolvedRole = defaultRole;
      String resolvedStatus = 'active';
      String resolvedReason = '';
      int bestNameUpdatedMs = -1;
      int bestAvatarUpdatedMs = -1;

      for (final doc in docsById.values) {
        final data = doc.data() ?? <String, dynamic>{};
        final updatedAt = data['updated_at'];
        final tsMs = updatedAt is Timestamp ? updatedAt.millisecondsSinceEpoch : 0;

        if (!hasTokenClaims.value && claimRole == null) {
          final candidateRole = (data['role'] as String? ?? '').trim().toLowerCase();
          if (candidateRole == 'admin') {
            resolvedRole = 'admin';
          } else if (candidateRole == 'staff' && resolvedRole != 'admin') {
            resolvedRole = 'staff';
          }
        }

        final candidateStatus = (data['status'] as String? ?? 'active').trim().toLowerCase();
        final candidateReason = (data['status_reason'] as String? ?? '').trim();
        if (candidateStatus == 'terminated') {
          resolvedStatus = 'terminated';
          if (candidateReason.isNotEmpty) resolvedReason = candidateReason;
        } else if (candidateStatus == 'blocked' && resolvedStatus != 'terminated') {
          resolvedStatus = 'blocked';
          if (candidateReason.isNotEmpty) resolvedReason = candidateReason;
        }

        final candidateName = (data['name'] as String? ?? '').trim();
        final candidateAvatar = (data['avatar_url'] as String? ?? '').trim();

        final isCandidateCustomName =
            candidateName.isNotEmpty && candidateName != defaultName;
        final isBestCustomName =
            bestName.isNotEmpty && bestName != defaultName;

        if (candidateName.isNotEmpty &&
            ((isCandidateCustomName && !isBestCustomName) ||
                (isCandidateCustomName == isBestCustomName && tsMs > bestNameUpdatedMs))) {
          bestName = candidateName;
          bestNameUpdatedMs = tsMs;
        }
        if (candidateAvatar.isNotEmpty && tsMs >= bestAvatarUpdatedMs) {
          bestAvatar = candidateAvatar;
          bestAvatarUpdatedMs = tsMs;
        }
      }

      if (bestName.isEmpty) {
        final fbName = (fbUser?.displayName ?? '').trim();
        bestName = fbName.isNotEmpty ? fbName : defaultName;
      }
      if (bestAvatar.isEmpty) {
        bestAvatar = (fbUser?.photoURL ?? '').trim();
      }

      // Heal canonical doc for active accounts without altering protected fields on existing docs.
      if (resolvedStatus == 'active') {
        try {
          if (!directDoc.exists) {
            await users.doc(canonicalUid).set({
              'user_id': canonicalUid,
              'auth_uid': authUid,
              'email': cleanEmail,
              'name': bestName,
              'avatar_url': bestAvatar,
              'role': resolvedRole,
              'status': 'active',
              'status_reason': '',
              'created_at': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true));
          } else {
            final payload = <String, dynamic>{
              'user_id': canonicalUid,
              'auth_uid': authUid,
              'email': cleanEmail,
              'name': bestName,
              'avatar_url': bestAvatar,
            };
            if (claimRole != null &&
                (directDoc.data()?['role'] as String?)?.trim().toLowerCase() !=
                    claimRole) {
              if (claimRole == 'admin') {
                payload['role'] = claimRole;
              }
            }
            await users.doc(canonicalUid).set(payload, SetOptions(merge: true));
          }
        } catch (_) {}
      }

      return (
        uid: canonicalUid,
        name: bestName,
        avatar: bestAvatar,
        role: resolvedRole,
        status: resolvedStatus,
        statusReason: resolvedReason,
      );
    }

    final initialName = (fbUser?.displayName ?? '').trim().isNotEmpty
        ? fbUser!.displayName!.trim()
        : defaultName;
    final initialAvatar = (fbUser?.photoURL ?? '').trim();
    await users.doc(authUid).set({
      'user_id': authUid,
      'auth_uid': authUid,
      'email': cleanEmail,
      'name': initialName,
      'avatar_url': initialAvatar,
      'role': defaultRole,
      'status': 'active',
      'status_reason': '',
      'created_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    return (
      uid: authUid,
      name: initialName,
      avatar: initialAvatar,
      role: defaultRole,
      status: 'active',
      statusReason: '',
    );
  }

  String _authErrorMessage(String code) {
    switch (code) {
      case 'invalid-credential':
      case 'wrong-password':
      case 'user-not-found':
        return 'Incorrect email or password.';
      case 'invalid-email':
        return 'Please enter a valid email address.';
      case 'email-already-in-use':
        return 'An account with this email already exists. Please sign in.';
      case 'weak-password':
        return 'Password must be at least 6 characters long.';
      case 'user-disabled':
        return 'This account has been disabled.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a moment and try again.';
      case 'network-request-failed':
        return 'Could not reach the server. Check your connection and try again.';
      default:
        return 'Something went wrong ($code). Please try again.';
    }
  }

  Future<void> signOut({bool silent = false}) async {
    _userStatusSub?.cancel();
    _userStatusSub = null;
    try {
      await fb.FirebaseAuth.instance.signOut();
    } catch (e) {
      debugPrint('[AuthController] Firebase sign-out note: $e');
    }
    await _clearPersistedSession();

    isGuest.value = true;
    displayName.value = 'Guest';
    userEmail.value = '';
    userId.value = '';
    avatarUrl.value = '';
    userRole.value = 'customer';
    hasTokenClaims.value = false;
    accountStatus.value = 'active';

    if (Get.isRegistered<SyncController>()) {
      Get.find<SyncController>().resetLocalData();
    }

    if (Get.isRegistered<InquiryController>()) {
      await Get.find<InquiryController>().clearOnSignOut();
    }

    if (silent) return;

    showToast('You are now browsing as Guest');
  }

  @override
  void onClose() {
    _userStatusSub?.cancel();
    super.onClose();
  }
}
