import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../controllers/auth_controller.dart';
import '../controllers/navigation_controller.dart';
import '../widgets/app_bottom_nav.dart';
import 'admin/admin_dashboard_view.dart';
import 'home_feed_view.dart';
import 'inquiries_view.dart';
import 'profile_view.dart';
import 'search_view.dart';
import 'shop/shop_dashboard_view.dart';

class HomeView extends StatelessWidget {
  HomeView({super.key});

  final NavigationController nav = Get.put(NavigationController());

  static const List<Widget> _pages = [
    HomeFeedView(),
    SearchView(),
    InquiriesView(),
    ProfileView(),
  ];

  @override
  Widget build(BuildContext context) {
    final auth = Get.find<AuthController>();

    return Obx(() {
      // Admin (admin@treadly.com or role='admin') -> Admin Portal
      // Staff (@treadly.com) -> Treadly Desk
      // Everyone else -> Customer App
      if (!auth.isGuest.value && auth.isAdmin) {
        return const AdminDashboardView();
      }
      if (!auth.isGuest.value && auth.isStaff) {
        return const ShopDashboardView();
      }

      return Scaffold(
        body: Obx(
          () => IndexedStack(
            index: nav.currentTab.value.clamp(0, _pages.length - 1),
            children: _pages,
          ),
        ),
        bottomNavigationBar: const AppBottomNav(),
      );
    });
  }
}
