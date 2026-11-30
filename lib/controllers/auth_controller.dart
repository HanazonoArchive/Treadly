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
  final RxBool isLoading = false.obs;
  int _profileEditRevision = 0;

  bool get isStaff => userEmail.value.trim().toLowerCase().endsWith('@treadly.com');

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

      if (savedUid != null && savedUid.isNotEmpty) {
        final rev = _profileEditRevision;
        _setAuthenticatedUserDirect(
          newUserId: savedUid,
          email: savedEmail ?? '',
          name: (savedName != null && savedName.trim().isNotEmpty)
              ? savedName.trim()
              : _fallbackNameFromEmail(savedEmail ?? ''),
          avatar: savedAvatar ?? '',
          persist: false,
        );
        await _verifyRestoredSession(savedEmail ?? '', savedUid, rev);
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

      // Refresh latest name and avatar from Firestore without overwriting
      // newer local edits made while restoring.
      final profile = await _loadOrCreateProfile(authEmail, user.uid);
      if (_profileEditRevision != editRev || userId.value.isEmpty) return;

      final resolvedUid = profile.uid.isNotEmpty ? profile.uid : savedUid;
      userId.value = resolvedUid;
      displayName.value = profile.name;
      avatarUrl.value = profile.avatar;
      await _persistSession(resolvedUid, authEmail, profile.name, profile.avatar);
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
    bool persist = true,
  }) {
    userEmail.value = email;
    displayName.value = name;
    avatarUrl.value = avatar;
    userId.value = newUserId;
    isGuest.value = false;

    if (persist) {
      _persistSession(newUserId, email, name, avatar);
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

  Future<void> _persistSession(String uid, String email, String name, String avatar) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('auth_user_id', uid);
      await prefs.setString('auth_user_email', email);
      await prefs.setString('auth_display_name', name);
      await prefs.setString('auth_avatar_url', avatar);
    } catch (_) {}
  }

  Future<void> _clearPersistedSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('auth_user_id');
      await prefs.remove('auth_user_email');
      await prefs.remove('auth_display_name');
      await prefs.remove('auth_avatar_url');
    } catch (_) {}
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
      final profile = await _loadOrCreateProfile(cleanEmail, credential.user!.uid);

      _setAuthenticatedUserDirect(
        newUserId: profile.uid,
        email: cleanEmail,
        name: profile.name,
        avatar: profile.avatar,
        persist: false,
      );
      await _persistSession(profile.uid, cleanEmail, profile.name, profile.avatar);
      await _syncStaffNameCacheIfNeeded(profile.name);

      isLoading.value = false;
      showToast('Signed in as ${displayName.value}');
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
      showToast('Staff accounts are created by the shop administrator. Please sign in instead.');
      return false;
    }

    isLoading.value = true;
    try {
      final credential = await fb.FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );
      final profile = await _loadOrCreateProfile(cleanEmail, credential.user!.uid);

      _setAuthenticatedUserDirect(
        newUserId: profile.uid,
        email: cleanEmail,
        name: profile.name,
        avatar: profile.avatar,
        persist: false,
      );
      await _persistSession(profile.uid, cleanEmail, profile.name, profile.avatar);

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

  Future<({String uid, String name, String avatar})> _loadOrCreateProfile(
    String cleanEmail,
    String authUid,
  ) async {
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
    final fbUser = fb.FirebaseAuth.instance.currentUser;

    if (docsById.isNotEmpty) {
      // Pick canonical doc (prefer authUid doc when present so reads/writes align)
      final canonicalDoc = docsById[authUid] ?? docsById.values.first;
      final canonicalData = canonicalDoc.data() ?? <String, dynamic>{};
      final rawUidField = (canonicalData['user_id'] as String? ?? '').trim();
      final canonicalUid = directDoc.exists
          ? authUid
          : (rawUidField.isNotEmpty ? rawUidField : canonicalDoc.id);

      // Prefer the richest/most recently updated name and avatar across any matching docs
      String bestName = '';
      String bestAvatar = '';
      int bestNameUpdatedMs = -1;
      int bestAvatarUpdatedMs = -1;

      for (final doc in docsById.values) {
        final data = doc.data() ?? <String, dynamic>{};
        final updatedAt = data['updated_at'];
        final tsMs = updatedAt is Timestamp ? updatedAt.millisecondsSinceEpoch : 0;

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

      // Heal canonical and auth_uid link so future writes and queries always agree
      try {
        await users.doc(canonicalUid).set({
          'user_id': canonicalUid,
          'auth_uid': authUid,
          'email': cleanEmail,
          'name': bestName,
          'avatar_url': bestAvatar,
        }, SetOptions(merge: true));
      } catch (_) {}

      return (uid: canonicalUid, name: bestName, avatar: bestAvatar);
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
      'created_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    return (uid: authUid, name: initialName, avatar: initialAvatar);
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

    if (Get.isRegistered<SyncController>()) {
      Get.find<SyncController>().resetLocalData();
    }

    if (Get.isRegistered<InquiryController>()) {
      await Get.find<InquiryController>().clearOnSignOut();
    }

    if (silent) return;

    showToast('You are now browsing as Guest');
  }
}
