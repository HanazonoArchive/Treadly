import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:treadly/controllers/auth_controller.dart';
import 'package:treadly/controllers/settings_controller.dart';
import 'package:treadly/core/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    Get.testMode = true;
    Get.reset();
  });

  tearDown(() {
    Get.reset();
  });

  test('AppTheme uses Poppins as default font family', () {
    expect(AppTheme.light.textTheme.bodyMedium?.fontFamily, 'Poppins');
    expect(AppTheme.light.appBarTheme.titleTextStyle?.fontFamily, 'Poppins');
  });

  test('Customer name and avatar changes persist across app restarts', () async {
    SharedPreferences.setMockInitialValues({
      'auth_user_id': 'user-123',
      'auth_user_email': 'driver@gmail.com',
      'auth_display_name': 'driver',
      'auth_avatar_url': '',
    });

    final auth = Get.put(AuthController(), permanent: true);
    // Wait for _checkInitialSession() to restore from SharedPreferences
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(auth.isGuest.value, isFalse);
    expect(auth.displayName.value, 'driver');

    final settings = Get.put(SettingsController());
    settings.nameInputController.text = 'Carlo Reyes';
    await settings.updateName();
    await settings.setAvatar('https://res.cloudinary.com/demo/image/upload/avatar.jpg');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('auth_display_name'), 'Carlo Reyes');
    expect(
      prefs.getString('auth_avatar_url'),
      'https://res.cloudinary.com/demo/image/upload/avatar.jpg',
    );

    // Simulate closing and reopening the app with a fresh AuthController
    Get.reset();
    final restartedAuth = Get.put(AuthController(), permanent: true);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(restartedAuth.userId.value, 'user-123');
    expect(restartedAuth.displayName.value, 'Carlo Reyes');
    expect(
      restartedAuth.avatarUrl.value,
      'https://res.cloudinary.com/demo/image/upload/avatar.jpg',
    );
  });

  test('Staff display name update persists across restart', () async {
    SharedPreferences.setMockInitialValues({
      'auth_user_id': 'staff-1',
      'auth_user_email': 'mark@treadly.com',
      'auth_display_name': 'mark',
      'auth_avatar_url': '',
    });

    final auth = Get.put(AuthController(), permanent: true);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await auth.updateDisplayName('Mark Santos');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('auth_display_name'), 'Mark Santos');
    expect(prefs.getString('latest_staff_name'), 'Mark Santos');

    Get.reset();
    final restartedAuth = Get.put(AuthController(), permanent: true);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(restartedAuth.displayName.value, 'Mark Santos');
    expect(restartedAuth.isStaff, isTrue);
  });
}
