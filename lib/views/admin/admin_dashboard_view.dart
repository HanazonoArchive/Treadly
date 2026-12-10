import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../controllers/admin/admin_controller.dart';
import '../../controllers/auth_controller.dart';
import '../../controllers/inquiry/inquiry_controller.dart';
import '../../core/app_theme.dart';
import '../../models/app_user_record.dart';
import '../../models/user_report.dart';
import '../inquiry_chat_view.dart';

/// Dedicated Admin Portal for reviewing staff reports and moderating users
/// (blocking, unblocking, and terminating accounts).
class AdminDashboardView extends StatefulWidget {
  const AdminDashboardView({super.key});

  @override
  State<AdminDashboardView> createState() => _AdminDashboardViewState();
}

class _AdminDashboardViewState extends State<AdminDashboardView>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String _reportFilter = 'All';
  String _userFilter = 'All';
  String _reportQuery = '';
  String _userQuery = '';
  final TextEditingController _reportSearchCtrl = TextEditingController();
  final TextEditingController _userSearchCtrl = TextEditingController();

  static const List<String> _reportFilters = [
    'All',
    'Pending',
    'Resolved',
    'Dismissed',
  ];

  static const List<String> _userFilters = [
    'All',
    'Active',
    'Blocked',
    'Terminated',
    'Staff',
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _reportSearchCtrl.dispose();
    _userSearchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final adminCtrl = Get.isRegistered<AdminController>()
        ? Get.find<AdminController>()
        : Get.put(AdminController(), permanent: true);

    if (!Get.isRegistered<InquiryController>()) {
      Get.put(InquiryController(), permanent: true);
    }

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(context, adminCtrl),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildReportsTab(context, adminCtrl),
                  _buildUsersTab(context, adminCtrl),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _buildBottomNav(adminCtrl),
    );
  }

  Widget _buildHeader(BuildContext context, AdminController adminCtrl) {
    final auth = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>()
        : null;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      decoration: const BoxDecoration(
        color: AppTheme.headerDark,
        border: Border(bottom: BorderSide(color: AppTheme.borderDark)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Treadly Admin',
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPrimary,
                  ),
                ),
                if (auth != null)
                  Obx(
                    () => Text(
                      'Signed in as ${auth.displayName.value}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(
              LucideIcons.refreshCw,
              color: AppTheme.textPrimary,
              size: 19,
            ),
            onPressed: () => adminCtrl.refreshAll(),
          ),
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(
              LucideIcons.logOut,
              color: AppTheme.textPrimary,
              size: 20,
            ),
            onPressed: () => _confirmSignOut(context),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Reports Tab
  // ---------------------------------------------------------------------------

  bool _matchesReportFilter(UserReport r, String filter) {
    if (filter == 'Pending') return r.status == ReportStatus.pending;
    if (filter == 'Resolved') return r.status == ReportStatus.resolved;
    if (filter == 'Dismissed') return r.status == ReportStatus.dismissed;
    return true;
  }

  bool _matchesReportSearch(UserReport r) {
    final q = _reportQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    return r.id.toLowerCase().contains(q) ||
        r.reportedUserName.toLowerCase().contains(q) ||
        r.reportedUserEmail.toLowerCase().contains(q) ||
        r.reportedByStaffName.toLowerCase().contains(q) ||
        r.reason.toLowerCase().contains(q) ||
        r.inquiryId.toLowerCase().contains(q);
  }

  Widget _buildReportsTab(BuildContext context, AdminController adminCtrl) {
    return Obx(() {
      final all = adminCtrl.reports.toList();
      final visible = all
          .where((r) => _matchesReportFilter(r, _reportFilter) && _matchesReportSearch(r))
          .toList();

      Widget body;
      if (all.isEmpty) {
        body = _buildEmptyState(
          icon: LucideIcons.shieldCheck,
          title: 'No user reports yet',
          message: 'Reports submitted by shop staff for trolling or abuse will appear here.',
        );
      } else if (visible.isEmpty) {
        body = _buildEmptyState(
          icon: Icons.inbox_outlined,
          title: 'No matching reports',
          message: 'Try changing the status filter or search query.',
          actionLabel: 'Show all reports',
          onAction: () => setState(() {
            _reportFilter = 'All';
            _reportSearchCtrl.clear();
            _reportQuery = '';
          }),
        );
      } else {
        body = RefreshIndicator(
          color: AppTheme.accentOrange,
          backgroundColor: AppTheme.surfaceDark,
          onRefresh: () => adminCtrl.refreshAll(),
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            itemCount: visible.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (ctx, index) => _buildReportCard(ctx, visible[index], adminCtrl),
          ),
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSearchField(
            controller: _reportSearchCtrl,
            hint: 'Search reported user, reason or staff',
            onChanged: (val) => setState(() => _reportQuery = val),
          ),
          _buildChipRow([
            for (final filter in _reportFilters)
              _buildCountChip(
                label: filter,
                count: all.where((r) => _matchesReportFilter(r, filter)).length,
                selected: _reportFilter == filter,
                onTap: () => setState(() => _reportFilter = filter),
              ),
          ]),
          Expanded(child: body),
        ],
      );
    });
  }

  Widget _buildReportCard(
    BuildContext context,
    UserReport report,
    AdminController adminCtrl,
  ) {
    final targetUser = adminCtrl.users.firstWhereOrNull(
      (u) => u.uid == report.reportedUserId ||
          (report.reportedUserEmail.isNotEmpty && u.email == report.reportedUserEmail.toLowerCase()),
    );

    Color statusColor;
    String statusLabel;
    if (report.status == ReportStatus.pending) {
      statusColor = const Color(0xFFD97706);
      statusLabel = 'Pending';
    } else if (report.status == ReportStatus.dismissed) {
      statusColor = AppTheme.textSecondary;
      statusLabel = 'Dismissed';
    } else {
      final act = (report.resolutionAction ?? 'resolved').toLowerCase();
      if (act == 'terminated') {
        statusColor = AppTheme.statusCancelled;
        statusLabel = 'Terminated';
      } else if (act == 'blocked') {
        statusColor = AppTheme.accentOrange;
        statusLabel = 'Blocked';
      } else {
        statusColor = AppTheme.statusCompleted;
        statusLabel = 'Resolved';
      }
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surfaceDark,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: report.isPending
              ? const Color(0xFFF59E0B).withValues(alpha: 0.45)
              : AppTheme.borderDark,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '#${report.id}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _timeAgo(report.createdAt),
                  style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                ),
              ),
              _buildStatusPill(statusLabel, statusColor),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppTheme.inputBg,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppTheme.borderDark),
                ),
                child: const Icon(LucideIcons.user, size: 18, color: AppTheme.textPrimary),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            report.reportedUserName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ),
                        if (targetUser != null && !targetUser.isActive) ...[
                          const SizedBox(width: 6),
                          _buildStatusPill(
                            targetUser.statusLabel,
                            targetUser.isTerminated
                                ? AppTheme.statusCancelled
                                : const Color(0xFFD97706),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      report.reportedUserEmail.isNotEmpty
                          ? report.reportedUserEmail
                          : 'ID: ${report.reportedUserId}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.inputBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Reason: ${report.reason}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPrimary,
                  ),
                ),
                if (report.details.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    report.details,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary,
                      height: 1.35,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  'Reported by ${report.reportedByStaffName}${report.inquiryId.isNotEmpty ? ' · Ref #${report.inquiryId}' : ''}',
                  style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: [
              if (report.inquiryId.isNotEmpty)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.textPrimary,
                    side: const BorderSide(color: AppTheme.borderDark),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: () => Get.to(() => InquiryChatView(inquiryId: report.inquiryId)),
                  child: const Text('View Chat', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                ),
              if (report.isPending) ...[
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: AppTheme.textSecondary,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                  onPressed: () => adminCtrl.dismissReport(report.id),
                  child: const Text('Dismiss', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.accentOrange,
                    side: const BorderSide(color: AppTheme.accentOrange),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: () => _promptModerationAction(
                    context,
                    adminCtrl: adminCtrl,
                    userId: report.reportedUserId,
                    userName: report.reportedUserName,
                    userEmail: report.reportedUserEmail,
                    reportId: report.id,
                    defaultReason: report.reason,
                    isTerminate: false,
                  ),
                  child: const Text('Block', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.statusCancelled,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: () => _promptModerationAction(
                    context,
                    adminCtrl: adminCtrl,
                    userId: report.reportedUserId,
                    userName: report.reportedUserName,
                    userEmail: report.reportedUserEmail,
                    reportId: report.id,
                    defaultReason: report.reason,
                    isTerminate: true,
                  ),
                  child: const Text('Terminate', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Users Tab
  // ---------------------------------------------------------------------------

  bool _matchesUserFilter(AppUserRecord u, String filter) {
    if (filter == 'Active') return u.isActive;
    if (filter == 'Blocked') return u.isBlocked;
    if (filter == 'Terminated') return u.isTerminated;
    if (filter == 'Staff') return u.isStaff;
    return true;
  }

  bool _matchesUserSearch(AppUserRecord u) {
    final q = _userQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    return u.name.toLowerCase().contains(q) ||
        u.email.toLowerCase().contains(q) ||
        u.roleLabel.toLowerCase().contains(q);
  }

  Widget _buildUsersTab(BuildContext context, AdminController adminCtrl) {
    return Obx(() {
      final all = adminCtrl.users.toList();
      final visible = all
          .where((u) => _matchesUserFilter(u, _userFilter) && _matchesUserSearch(u))
          .toList();

      Widget body;
      if (all.isEmpty) {
        body = _buildEmptyState(
          icon: LucideIcons.users,
          title: 'No user accounts loaded',
          message: 'Registered customers and staff accounts will appear here.',
        );
      } else if (visible.isEmpty) {
        body = _buildEmptyState(
          icon: Icons.search_off,
          title: 'No users match',
          message: 'Try clearing the filter or search query.',
          actionLabel: 'Show all users',
          onAction: () => setState(() {
            _userFilter = 'All';
            _userSearchCtrl.clear();
            _userQuery = '';
          }),
        );
      } else {
        body = RefreshIndicator(
          color: AppTheme.accentOrange,
          backgroundColor: AppTheme.surfaceDark,
          onRefresh: () => adminCtrl.refreshAll(),
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            itemCount: visible.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (ctx, index) => _buildUserCard(ctx, visible[index], adminCtrl),
          ),
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSearchField(
            controller: _userSearchCtrl,
            hint: 'Search user name or email',
            onChanged: (val) => setState(() => _userQuery = val),
          ),
          _buildChipRow([
            for (final filter in _userFilters)
              _buildCountChip(
                label: filter,
                count: all.where((u) => _matchesUserFilter(u, filter)).length,
                selected: _userFilter == filter,
                onTap: () => setState(() => _userFilter = filter),
              ),
          ]),
          Expanded(child: body),
        ],
      );
    });
  }

  Widget _buildUserCard(
    BuildContext context,
    AppUserRecord user,
    AdminController adminCtrl,
  ) {
    final Color statusColor = user.isTerminated
        ? AppTheme.statusCancelled
        : (user.isBlocked ? const Color(0xFFD97706) : AppTheme.statusCompleted);
    final Color roleColor = user.isAdmin
        ? const Color(0xFF7C3AED)
        : (user.isStaff ? const Color(0xFF0284C7) : AppTheme.textSecondary);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surfaceDark,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.borderDark),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTheme.inputBg,
                  border: Border.all(color: AppTheme.borderDark),
                  image: user.avatarUrl.isNotEmpty
                      ? DecorationImage(
                          image: NetworkImage(user.avatarUrl),
                          fit: BoxFit.cover,
                        )
                      : null,
                ),
                child: user.avatarUrl.isEmpty
                    ? const Icon(LucideIcons.user, size: 20, color: AppTheme.textPrimary)
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      user.email.isNotEmpty ? user.email : user.uid,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _buildStatusPill(user.roleLabel, roleColor),
              const SizedBox(width: 6),
              _buildStatusPill(user.statusLabel, statusColor),
            ],
          ),
          if (user.statusReason.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: AppTheme.inputBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Note: ${user.statusReason}',
                style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
            ),
          ],
          if (!user.isAdmin) ...[
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (user.isTerminated)
                  const Text(
                    'Account permanently terminated',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.statusCancelled,
                      fontWeight: FontWeight.w600,
                    ),
                  )
                else ...[
                  if (user.isBlocked)
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.statusCompleted,
                        side: const BorderSide(color: AppTheme.statusCompleted),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: () => adminCtrl.unblockUser(
                        userId: user.uid,
                        email: user.email,
                      ),
                      child: const Text('Unblock', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                    )
                  else
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.accentOrange,
                        side: const BorderSide(color: AppTheme.accentOrange),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: () => _promptModerationAction(
                        context,
                        adminCtrl: adminCtrl,
                        userId: user.uid,
                        userName: user.name,
                        userEmail: user.email,
                        defaultReason: 'Blocked by administrator.',
                        isTerminate: false,
                      ),
                      child: const Text('Block', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.statusCancelled,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    onPressed: () => _promptModerationAction(
                      context,
                      adminCtrl: adminCtrl,
                      userId: user.uid,
                      userName: user.name,
                      userEmail: user.email,
                      defaultReason: 'Account terminated by administrator.',
                      isTerminate: true,
                    ),
                    child: const Text('Terminate', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Dialogs & Shared Widgets
  // ---------------------------------------------------------------------------

  void _promptModerationAction(
    BuildContext context, {
    required AdminController adminCtrl,
    required String userId,
    required String userName,
    required String userEmail,
    String? reportId,
    required String defaultReason,
    required bool isTerminate,
  }) {
    final reasonCtrl = TextEditingController(text: defaultReason);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surfaceDark,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text(
          isTerminate ? 'Terminate $userName?' : 'Block $userName?',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: isTerminate ? AppTheme.statusCancelled : AppTheme.accentOrange,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isTerminate
                  ? 'This will permanently revoke access for $userName and cancel all their active chats and orders.'
                  : 'Blocking prevents $userName from signing in or using the app until an administrator unblocks them.',
              style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonCtrl,
              maxLines: 2,
              style: const TextStyle(fontSize: 13, color: AppTheme.textPrimary),
              decoration: InputDecoration(
                labelText: 'Reason',
                labelStyle: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                filled: true,
                fillColor: AppTheme.inputBg,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: AppTheme.borderDark),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel', style: TextStyle(color: AppTheme.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: isTerminate ? AppTheme.statusCancelled : AppTheme.accentOrange,
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            onPressed: () async {
              final reason = reasonCtrl.text.trim();
              Navigator.of(ctx).pop();
              if (isTerminate) {
                await adminCtrl.terminateUser(
                  userId: userId,
                  email: userEmail,
                  reason: reason,
                  reportId: reportId,
                );
              } else {
                await adminCtrl.blockUser(
                  userId: userId,
                  email: userEmail,
                  reason: reason,
                  reportId: reportId,
                );
              }
            },
            child: Text(isTerminate ? 'Terminate Account' : 'Block User'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surfaceDark,
        title: const Text(
          'Sign out?',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
        ),
        content: const Text(
          'You will need to sign in again to open the Admin Portal.',
          style: TextStyle(fontSize: 14, color: AppTheme.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Back', style: TextStyle(color: AppTheme.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(
              'Sign out',
              style: TextStyle(color: AppTheme.accentOrange, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    if (result == true && Get.isRegistered<AuthController>()) {
      await Get.find<AuthController>().signOut();
    }
  }

  Widget _buildSearchField({
    required TextEditingController controller,
    required String hint,
    required ValueChanged<String> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        style: const TextStyle(fontSize: 14, color: AppTheme.textPrimary),
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          hintStyle: const TextStyle(fontSize: 14, color: AppTheme.textMuted),
          prefixIcon: const Icon(Icons.search, size: 20, color: AppTheme.textSecondary),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close, size: 18, color: AppTheme.textSecondary),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
          filled: true,
          fillColor: AppTheme.surfaceDark,
          contentPadding: const EdgeInsets.symmetric(vertical: 10),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: AppTheme.borderDark),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: AppTheme.borderDark),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: AppTheme.textSecondary),
          ),
        ),
      ),
    );
  }

  Widget _buildCountChip({
    required String label,
    required int count,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? AppTheme.accentOrange : AppTheme.surfaceDark,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? AppTheme.accentOrange : AppTheme.borderDark,
            ),
          ),
          child: Text(
            '$label  $count',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : AppTheme.textPrimary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChipRow(List<Widget> chips) {
    return SizedBox(
      height: 50,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
        children: chips,
      ),
    );
  }

  Widget _buildStatusPill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget _buildEmptyState({
    required IconData icon,
    required String title,
    required String message,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: AppTheme.textMuted),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 8),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: AppTheme.accentOrange),
                onPressed: onAction,
                child: Text(actionLabel),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _timeAgo(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${time.month}/${time.day}/${time.year}';
  }

  Widget _buildBottomNav(AdminController adminCtrl) {
    return Container(
      decoration: const BoxDecoration(
        color: AppTheme.headerDark,
        border: Border(top: BorderSide(color: AppTheme.borderDark, width: 1.2)),
      ),
      child: SafeArea(
        top: false,
        child: Container(
          height: 58,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Obx(
                () => _buildBottomNavItem(
                  index: 0,
                  icon: LucideIcons.flag,
                  label: 'Reports',
                  badgeCount: adminCtrl.pendingReportsCount,
                ),
              ),
              _buildBottomNavItem(
                index: 1,
                icon: LucideIcons.users,
                label: 'Users',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomNavItem({
    required int index,
    required IconData icon,
    required String label,
    int badgeCount = 0,
  }) {
    final isSelected = _tabController.index == index;

    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _tabController.animateTo(index)),
        borderRadius: BorderRadius.circular(12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3.5),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? AppTheme.accentOrange.withValues(alpha: 0.15)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    icon,
                    size: 20,
                    color: isSelected
                        ? AppTheme.accentOrange
                        : const Color(0xFF8E9BAE),
                  ),
                ),
                if (badgeCount > 0)
                  Positioned(
                    top: -2,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: AppTheme.accentOrange,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppTheme.headerDark, width: 1.5),
                      ),
                      constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                      child: Center(
                        child: Text(
                          badgeCount > 9 ? '9+' : '$badgeCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                            height: 1,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                color: isSelected
                    ? AppTheme.accentOrange
                    : const Color(0xFF8E9BAE),
                fontSize: 10,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
