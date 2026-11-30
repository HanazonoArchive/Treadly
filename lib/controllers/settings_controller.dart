import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloudinary_public/cloudinary_public.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';

import '../core/app_theme.dart';
import '../core/image_compressor.dart';
import 'auth_controller.dart';
import '../core/toast.dart';

class SettingsController extends GetxController {
  final AuthController auth = Get.find<AuthController>();

  late final TextEditingController nameInputController;
  final TextEditingController customAvatarController = TextEditingController();
  final RxBool isSavingName = false.obs;
  final RxBool isUploadingAvatar = false.obs;

  /// Cloudinary
  final CloudinaryPublic _cloudinary = CloudinaryPublic('pcfavaxs', 'cce106', cache: false);

  // Preset avatars
  static const List<String> avatarPresets = [
    'https://images.unsplash.com/photo-1534528741775-53994a69daeb?auto=format&fit=crop&w=200&q=80',
    'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?auto=format&fit=crop&w=200&q=80',
    'https://images.unsplash.com/photo-1517841905240-472988babdf9?auto=format&fit=crop&w=200&q=80',
    'https://images.unsplash.com/photo-1500648767791-00dcc994a43e?auto=format&fit=crop&w=200&q=80',
    'https://images.unsplash.com/photo-1494790108377-be9c29b29330?auto=format&fit=crop&w=200&q=80',
  ];

  Worker? _nameSyncWorker;
  String _lastSyncedAuthName = '';

  @override
  void onInit() {
    super.onInit();
    _lastSyncedAuthName = auth.isGuest.value ? '' : auth.displayName.value;
    nameInputController = TextEditingController(text: _lastSyncedAuthName);
    _nameSyncWorker = ever(auth.displayName, (String updated) {
      if (auth.isGuest.value) return;
      final currentInput = nameInputController.text;
      if (currentInput.isEmpty || currentInput == _lastSyncedAuthName) {
        nameInputController.text = updated;
      }
      _lastSyncedAuthName = updated;
    });
  }

  Future<void> updateName() async {
    if (auth.isGuest.value) {
      Get.toNamed('/sign-in');
      showToast('Please sign in to update your profile.');
      return;
    }

    final newName = nameInputController.text.trim();
    if (newName.isEmpty) {
      showToast('Name cannot be empty.');
      return;
    }

    isSavingName.value = true;
    try {
      await auth.updateDisplayName(newName);
      _lastSyncedAuthName = newName;
      showToast('Profile name updated to $newName');
    } catch (_) {
      showToast('Name updated locally.');
    } finally {
      isSavingName.value = false;
    }
  }

  Future<void> setAvatar(String url) async {
    if (auth.isGuest.value) {
      Get.toNamed('/sign-in');
      return;
    }

    final cleanUrl = url.trim();
    if (cleanUrl.isEmpty) return;

    await auth.updateAvatarUrl(cleanUrl);
    if (Get.isBottomSheetOpen ?? false) {
      Get.back();
    }
    showToast('Your profile picture has been updated.');
  }

  // Profile Image Compression Algorithm and Upload
  Future<void> uploadAvatar() async {
    if (auth.isGuest.value) {
      Get.toNamed('/sign-in');
      return;
    }

    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      maxHeight: 1600,
    );
    if (picked == null) return;

    isUploadingAvatar.value = true;
    try {
      final compressed = await compressAvatar(await picked.readAsBytes());
      if (compressed == null) {
        showToast('That file is not a supported image.');
        return;
      }
      final response = await _cloudinary.uploadFile(
        CloudinaryFile.fromBytesData(
          compressed,
          identifier: 'avatar.jpg',
          folder: 'treadly/avatars',
          resourceType: CloudinaryResourceType.Image,
        ),
      );
      await setAvatar(response.secureUrl);
    } on CloudinaryException catch (e) {
      showToast('Upload failed: ${e.message ?? 'please try again.'}');
    } catch (_) {
      showToast('Upload failed. Please try again.');
    } finally {
      isUploadingAvatar.value = false;
    }
  }

  void promptAccountTermination() {
    if (auth.isGuest.value) {
      showToast('You are currently browsing as a guest. There is no registered account to delete.');
      return;
    }

    Get.dialog(
      AlertDialog(
        backgroundColor: AppTheme.surfaceDark,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Terminate Account?',
          style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold, fontSize: 18),
        ),
        content: const Text(
          'This will permanently delete your account and order history. This action CANNOT be undone.',
          style: TextStyle(color: AppTheme.textPrimary, fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(),
            child: const Text('Cancel', style: TextStyle(color: AppTheme.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () async {
              Get.back();
              await _executeAccountTermination();
            },
            child: const Text('Delete Account', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Future<void> _executeAccountTermination() async {
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(auth.userId.value)
          .delete();
    } catch (_) {}

    try {
      await fb.FirebaseAuth.instance.currentUser?.delete();
    } catch (e) {
      debugPrint('[SettingsController] Auth account deletion note: $e');
    }

    await auth.signOut();
    Get.until((route) => route.isFirst);

    showToast('Your account and data have been removed.');
  }

  @override
  void onClose() {
    _nameSyncWorker?.dispose();
    nameInputController.dispose();
    customAvatarController.dispose();
    super.onClose();
  }
}
