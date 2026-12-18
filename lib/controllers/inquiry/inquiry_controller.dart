import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/pricing.dart';
import '../../core/shop.dart';
import '../../models/inquiry.dart';
import '../../models/tire.dart';
import '../auth_controller.dart';
import '../../core/toast.dart';

/// Orders (inquiries), chat and analytics for both customers and staff.
class InquiryController extends GetxController {
  static const String _prefInquiriesKey = 'treadly_local_inquiries_cache';
  static const String _prefRoleKey = 'treadly_active_role_portal';

  // Portal toggle: false = customer, true = staff.
  final RxBool isShopPortal = false.obs;

  // Inquiries collections
  final RxList<TireInquiry> inquiries = <TireInquiry>[].obs;
  final RxBool isLoading = false.obs;
  final RxString selectedFilter = 'All'.obs;

  // Analytics (orders only — excludes general open chats)

  Iterable<TireInquiry> get _orderInquiries =>
      inquiries.where((inq) => !inq.isOpenChat);

  /// Revenue from installed orders.
  double get totalRevenue => _orderInquiries
      .where((inq) => inq.status == InquiryStatus.completed)
      .fold(0.0, (acc, inq) => acc + inq.totalPrice);

  /// Number of tires installed.
  int get totalUnitsFitted => _orderInquiries
      .where((inq) => inq.status == InquiryStatus.completed)
      .fold(0, (acc, inq) => acc + inq.totalTiresCount);

  int get completedOrdersCount =>
      _orderInquiries.where((inq) => inq.status == InquiryStatus.completed).length;

  /// Orders that are not installed or cancelled yet.
  int get openOrdersCount => _orderInquiries
      .where((inq) =>
          inq.status == InquiryStatus.unpaid ||
          inq.status == InquiryStatus.submitted ||
          inq.status == InquiryStatus.responded)
      .length;

  /// Average value of an installed order.
  double get averageOrderValue {
    final installed = completedOrdersCount;
    if (installed == 0) return 0.0;
    return totalRevenue / installed;
  }

  /// Top 5 tires by units ordered.
  List<Map<String, dynamic>> get topSellingTiresAnalytics =>
      getTopSellingTiresWithSort(sortBy: 'units', timeframe: 'All Time').take(5).toList();

  List<TireInquiry> getInquiriesForTimeframe(String timeframe) =>
      getInquiriesInRange(timeframe: timeframe);

  /// getInquiriesForTimeframe leaves cancelled orders out, so they are counted here.
  int getTimeframeCancelledCount(String timeframe) =>
      getCancelledCountInRange(timeframe: timeframe);

  List<TireInquiry> getInquiriesInRange({
    String timeframe = 'All Time',
    DateTime? startDate,
    DateTime? endDate,
  }) =>
      _orderInquiries
          .where((i) =>
              i.status != InquiryStatus.cancelled &&
              _matchesPeriod(
                i.createdAt,
                timeframe: timeframe,
                startDate: startDate,
                endDate: endDate,
              ))
          .toList();

  int getCancelledCountInRange({
    String timeframe = 'All Time',
    DateTime? startDate,
    DateTime? endDate,
  }) =>
      _orderInquiries
          .where((i) =>
              i.status == InquiryStatus.cancelled &&
              _matchesPeriod(
                i.createdAt,
                timeframe: timeframe,
                startDate: startDate,
                endDate: endDate,
              ))
          .length;

  bool _matchesPeriod(
    DateTime time, {
    String timeframe = 'All Time',
    DateTime? startDate,
    DateTime? endDate,
  }) {
    if (startDate != null || endDate != null) {
      if (startDate != null) {
        final startBoundary = DateTime(startDate.year, startDate.month, startDate.day);
        if (time.isBefore(startBoundary)) return false;
      }
      if (endDate != null) {
        final endBoundary = DateTime(endDate.year, endDate.month, endDate.day, 23, 59, 59, 999);
        if (time.isAfter(endBoundary)) return false;
      }
      return true;
    }
    return _isInTimeframe(time, timeframe);
  }

  bool _isInTimeframe(DateTime time, String timeframe) {
    final now = DateTime.now();
    if (timeframe == 'Today') {
      return !time.isBefore(DateTime(now.year, now.month, now.day));
    } else if (timeframe == 'This Week') {
      final startOfWeek = now.subtract(Duration(days: now.weekday - 1));
      return !time.isBefore(DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day));
    } else if (timeframe == 'This Month') {
      return !time.isBefore(DateTime(now.year, now.month, 1));
    }
    return true;
  }

  double getTimeframeRevenue(String timeframe) =>
      getRevenueInRange(timeframe: timeframe);

  double getRevenueInRange({
    String timeframe = 'All Time',
    DateTime? startDate,
    DateTime? endDate,
  }) =>
      getInquiriesInRange(timeframe: timeframe, startDate: startDate, endDate: endDate)
          .where((inq) => inq.status == InquiryStatus.completed)
          .fold(0.0, (acc, inq) => acc + inq.totalPrice);

  double getServiceFeesInRange({
    String timeframe = 'All Time',
    DateTime? startDate,
    DateTime? endDate,
  }) =>
      getInquiriesInRange(timeframe: timeframe, startDate: startDate, endDate: endDate)
          .where((inq) => inq.status == InquiryStatus.completed)
          .fold(0.0, (acc, inq) => acc + inq.serviceFee);

  int getTimeframeUnitsFitted(String timeframe) =>
      getUnitsFittedInRange(timeframe: timeframe);

  int getUnitsFittedInRange({
    String timeframe = 'All Time',
    DateTime? startDate,
    DateTime? endDate,
  }) =>
      getInquiriesInRange(timeframe: timeframe, startDate: startDate, endDate: endDate)
          .where((inq) => inq.status == InquiryStatus.completed)
          .fold(0, (acc, inq) => acc + inq.totalTiresCount);

  int getTimeframeCompletedCount(String timeframe) =>
      getCompletedCountInRange(timeframe: timeframe);

  int getCompletedCountInRange({
    String timeframe = 'All Time',
    DateTime? startDate,
    DateTime? endDate,
  }) =>
      getInquiriesInRange(timeframe: timeframe, startDate: startDate, endDate: endDate)
          .where((i) => i.status == InquiryStatus.completed)
          .length;

  double getTimeframeAov(String timeframe) => getAovInRange(timeframe: timeframe);

  double getAovInRange({
    String timeframe = 'All Time',
    DateTime? startDate,
    DateTime? endDate,
  }) {
    final installed = getCompletedCountInRange(
      timeframe: timeframe,
      startDate: startDate,
      endDate: endDate,
    );
    if (installed == 0) return 0.0;
    return getRevenueInRange(
          timeframe: timeframe,
          startDate: startDate,
          endDate: endDate,
        ) /
        installed;
  }

  /// Conversion rate: completed / total non-cancelled orders
  double get conversionRate {
    final total = _orderInquiries.where((i) => i.status != InquiryStatus.cancelled).length;
    if (total == 0) return 0.0;
    return (completedOrdersCount / total) * 100.0;
  }

  double getConversionRateInRange({
    String timeframe = 'All Time',
    DateTime? startDate,
    DateTime? endDate,
  }) {
    final total = getInquiriesInRange(
      timeframe: timeframe,
      startDate: startDate,
      endDate: endDate,
    ).length;
    if (total == 0) return 0.0;
    final completed = getCompletedCountInRange(
      timeframe: timeframe,
      startDate: startDate,
      endDate: endDate,
    );
    return (completed / total) * 100.0;
  }

  /// Top-selling tires for a timeframe or custom range, sorted by units, revenue or brand.
  List<Map<String, dynamic>> getTopSellingTiresWithSort({
    String sortBy = 'units',
    String timeframe = 'All Time',
    DateTime? startDate,
    DateTime? endDate,
  }) {
    final inqs = getInquiriesInRange(
      timeframe: timeframe,
      startDate: startDate,
      endDate: endDate,
    );
    final Map<String, Map<String, dynamic>> aggregates = {};
    for (final inq in inqs) {
      final key = '${inq.tireBrand} ${inq.tireModel}';
      if (!aggregates.containsKey(key)) {
        aggregates[key] = {
          'name': key,
          'brand': inq.tireBrand,
          'model': inq.tireModel,
          'size': inq.tireSize,
          'unitsSold': 0,
          'revenue': 0.0,
        };
      }
      aggregates[key]!['unitsSold'] = (aggregates[key]!['unitsSold'] as int) + inq.totalTiresCount;
      aggregates[key]!['revenue'] = (aggregates[key]!['revenue'] as double) + inq.totalPrice;
    }

    final list = aggregates.values.toList();
    if (sortBy == 'revenue') {
      list.sort((a, b) => (b['revenue'] as double).compareTo(a['revenue'] as double));
    } else if (sortBy == 'brand') {
      list.sort((a, b) => (a['brand'] as String).compareTo(b['brand'] as String));
    } else {
      list.sort((a, b) => (b['unitsSold'] as int).compareTo(a['unitsSold'] as int));
    }
    return list;
  }

  String _csvCell(String value) {
    final escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }

  String _formatDateIso(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  String _resolvePeriodDisplay({
    required String timeframe,
    DateTime? startDate,
    DateTime? endDate,
    String? rangeLabel,
  }) {
    if (rangeLabel != null && rangeLabel.trim().isNotEmpty) {
      return rangeLabel.trim();
    }
    if (startDate != null && endDate != null) {
      final s = _formatDateIso(startDate);
      final e = _formatDateIso(endDate);
      return s == e ? s : '$s to $e';
    }
    if (startDate != null) return 'From ${_formatDateIso(startDate)}';
    if (endDate != null) return 'Up to ${_formatDateIso(endDate)}';
    return timeframe;
  }

  /// CSV export for the Analytics tab (supports All Time, Day, Month, or Custom Range).
  String generateCsvExport({
    String timeframe = 'All Time',
    DateTime? startDate,
    DateTime? endDate,
    String? rangeLabel,
  }) {
    final inqs = getInquiriesInRange(
      timeframe: timeframe,
      startDate: startDate,
      endDate: endDate,
    );
    final periodLabel = _resolvePeriodDisplay(
      timeframe: timeframe,
      startDate: startDate,
      endDate: endDate,
      rangeLabel: rangeLabel,
    );
    final revenue = getRevenueInRange(
      timeframe: timeframe,
      startDate: startDate,
      endDate: endDate,
    );
    final serviceFees = getServiceFeesInRange(
      timeframe: timeframe,
      startDate: startDate,
      endDate: endDate,
    );
    final completedCount = getCompletedCountInRange(
      timeframe: timeframe,
      startDate: startDate,
      endDate: endDate,
    );
    final unitsFitted = getUnitsFittedInRange(
      timeframe: timeframe,
      startDate: startDate,
      endDate: endDate,
    );
    final aov = getAovInRange(
      timeframe: timeframe,
      startDate: startDate,
      endDate: endDate,
    );
    final conv = getConversionRateInRange(
      timeframe: timeframe,
      startDate: startDate,
      endDate: endDate,
    );

    final buffer = StringBuffer();
    buffer.writeln('Treadly Auto & Tire Center - Workshop Sales Report');
    buffer.writeln('Generated,${DateTime.now().toLocal().toString().split('.').first}');
    buffer.writeln('Report Period,${_csvCell(periodLabel)}');
    if (startDate != null || endDate != null) {
      buffer.writeln('Start Date,${startDate != null ? _formatDateIso(startDate) : ''}');
      buffer.writeln('End Date,${endDate != null ? _formatDateIso(endDate) : ''}');
    }
    buffer.writeln('');
    buffer.writeln('=== EXECUTIVE METRICS ===');
    buffer.writeln('Metric,Value');
    buffer.writeln('Gross Revenue,PHP ${revenue.toStringAsFixed(2)}');
    buffer.writeln('Platform Service Fees,PHP ${serviceFees.toStringAsFixed(2)}');
    buffer.writeln('Completed Bay Fittings,$completedCount');
    buffer.writeln('Units Fitted,$unitsFitted');
    buffer.writeln('Average Order Value,PHP ${aov.toStringAsFixed(2)}');
    buffer.writeln('Order Conversion Rate,${conv.toStringAsFixed(1)}%');
    buffer.writeln('');
    buffer.writeln('=== TOP SELLING TIRES ===');
    buffer.writeln('Rank,Brand,Model,Size,Units Fitted,Revenue (PHP)');
    final top = getTopSellingTiresWithSort(
      sortBy: 'units',
      timeframe: timeframe,
      startDate: startDate,
      endDate: endDate,
    );
    for (int i = 0; i < top.length; i++) {
      final t = top[i];
      buffer.writeln(
        '${i + 1},${_csvCell('${t['brand']}')},${_csvCell('${t['model']}')},${_csvCell('${t['size']}')},${t['unitsSold']},${(t['revenue'] as double).toStringAsFixed(2)}',
      );
    }
    buffer.writeln('');
    buffer.writeln('=== ORDER TRANSACTIONS ===');
    buffer.writeln('Order Number,Customer Name,Contact,Tire Brand,Tire Model,Size,Units,Set of 4,Subtotal (PHP),Service Fee (PHP),Total (PHP),Status,Date');
    for (final inq in inqs) {
      buffer.writeln(
        '${_csvCell(inq.orderNumber)},${_csvCell(inq.customerName)},${_csvCell(inq.customerPhone)},${_csvCell(inq.tireBrand)},${_csvCell(inq.tireModel)},${_csvCell(inq.tireSize)},${inq.totalTiresCount},${inq.isSetOfFour},${inq.tiresSubtotal.toStringAsFixed(2)},${inq.serviceFee.toStringAsFixed(2)},${inq.totalPrice.toStringAsFixed(2)},${_csvCell(inq.status.label)},${_formatDateIso(inq.createdAt.toLocal())}',
      );
    }
    return buffer.toString();
  }

  /// Plain-text summary for pasting into a message or email.
  String generateExecutiveTextSummary({
    String timeframe = 'All Time',
    DateTime? startDate,
    DateTime? endDate,
    String? rangeLabel,
  }) {
    final periodLabel = _resolvePeriodDisplay(
      timeframe: timeframe,
      startDate: startDate,
      endDate: endDate,
      rangeLabel: rangeLabel,
    );
    final revenue = getRevenueInRange(
      timeframe: timeframe,
      startDate: startDate,
      endDate: endDate,
    );
    final serviceFees = getServiceFeesInRange(
      timeframe: timeframe,
      startDate: startDate,
      endDate: endDate,
    );
    final completedCount = getCompletedCountInRange(
      timeframe: timeframe,
      startDate: startDate,
      endDate: endDate,
    );
    final unitsFitted = getUnitsFittedInRange(
      timeframe: timeframe,
      startDate: startDate,
      endDate: endDate,
    );
    final aov = getAovInRange(
      timeframe: timeframe,
      startDate: startDate,
      endDate: endDate,
    );
    final conv = getConversionRateInRange(
      timeframe: timeframe,
      startDate: startDate,
      endDate: endDate,
    );

    final buffer = StringBuffer();
    buffer.writeln('TREADLY WORKSHOP SALES SUMMARY');
    buffer.writeln('Shop: ${Shop.name}');
    buffer.writeln('Generated: ${DateTime.now().toLocal().toString().split('.').first}');
    buffer.writeln('Report Period: $periodLabel');
    buffer.writeln('----------------------------------------');
    buffer.writeln('• Gross Revenue: ₱${revenue.toStringAsFixed(0)}');
    buffer.writeln('• Platform Service Fees: ₱${serviceFees.toStringAsFixed(0)}');
    buffer.writeln('• Completed Bay Fittings: $completedCount orders');
    buffer.writeln('• Total Tires Fitted: $unitsFitted units');
    buffer.writeln('• Open Orders: $openOrdersCount');
    buffer.writeln('• Average Order Ticket: ₱${aov.toStringAsFixed(0)}');
    buffer.writeln('• Conversion Rate: ${conv.toStringAsFixed(1)}%');
    buffer.writeln('----------------------------------------');
    buffer.writeln('Top Fitting Tires:');
    final top = getTopSellingTiresWithSort(
      sortBy: 'units',
      timeframe: timeframe,
      startDate: startDate,
      endDate: endDate,
    ).take(5).toList();
    if (top.isEmpty) {
      buffer.writeln('No tire orders recorded in this period.');
    } else {
      for (int i = 0; i < top.length; i++) {
        final t = top[i];
        buffer.writeln('${i + 1}. ${t['brand']} ${t['model']} (${t['size']}): ${t['unitsSold']} units • ₱${(t['revenue'] as double).toStringAsFixed(0)}');
      }
    }
    return buffer.toString();
  }

  // Staff names, keyed by staff id.
  final RxMap<String, String> staffNames = <String, String>{}.obs;
  final RxString activeStaffDisplayName = 'jhon'.obs;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _firestoreSubscription;

  @override
  void onInit() {
    super.onInit();
    _initInquiryController();
  }

  @override
  void onClose() {
    _firestoreSubscription?.cancel();
    super.onClose();
  }

  Future<void> _initInquiryController() async {
    await _loadPersistedRole();
    await _loadPersistedStaffName();
    fetchStaffDirectory();
    await _loadLocalInquiries();
    _startFirestoreInquiriesStream();

    try {
      if (Get.isRegistered<AuthController>()) {
        final auth = Get.find<AuthController>();
        ever(auth.userId, (_) => onUserSessionChanged());
        ever(auth.userEmail, (_) => onUserSessionChanged());
        ever(auth.userRole, (_) => onUserSessionChanged());
        ever(auth.isGuest, (isGuest) {
          if (isGuest) {
            clearOnSignOut();
          } else {
            onUserSessionChanged();
          }
        });
      }
    } catch (_) {}
  }

  /// Re-subscribe to Firestore when the signed-in user changes.
  void onUserSessionChanged() {
    fetchStaffDirectory();
    _startFirestoreInquiriesStream();
    refreshInquiries();
  }

  Future<void> _loadPersistedStaffName() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('latest_staff_name');
      if (saved != null && saved.trim().isNotEmpty && saved.trim().toLowerCase() != 'staff') {
        activeStaffDisplayName.value = saved.trim();
      }
    } catch (_) {}
  }

  /// Loads staff display names from the users collection (staff/admin only).
  Future<void> fetchStaffDirectory() async {
    try {
      if (!Get.isRegistered<AuthController>()) return;
      final auth = Get.find<AuthController>();
      if (auth.isGuest.value || (!auth.isStaff && !auth.isAdmin)) return;

      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .where('role', isEqualTo: 'staff')
          .get();
      for (final doc in snapshot.docs) {
        final data = doc.data();
        final email = (data['email'] as String? ?? '').toLowerCase();
        final role = (data['role'] as String? ?? '').trim().toLowerCase();
        final name = (data['name'] as String? ?? '').trim();
        final uid = (data['user_id'] as String? ?? doc.id).trim();
        if ((role == 'staff' || AuthController.isStaffEmail(email)) &&
            name.isNotEmpty) {
          if (uid.isNotEmpty) staffNames[uid] = name;
          if (email.isNotEmpty) staffNames[email] = name;
          if (name.toLowerCase() != 'staff') {
            activeStaffDisplayName.value = name;
            try {
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString('latest_staff_name', name);
            } catch (_) {}
          }
        }
      }
      sanitizeStaffData();
    } catch (e) {
      debugPrint('[InquiryController] Fetch staff directory note: $e');
    }
  }

  // Order lists and counts

  bool get _isStaffViewer {
    if (!Get.isRegistered<AuthController>()) return false;
    return Get.find<AuthController>().isStaff;
  }

  /// All active threads (orders + open chats) for the signed-in customer.
  List<TireInquiry> get customerAllChats {
    if (!Get.isRegistered<AuthController>()) return [];
    final auth = Get.find<AuthController>();
    if (auth.isGuest.value || auth.isStaff || auth.isAdmin) {
      return [];
    }

    final currentUid = auth.userId.value;
    final currentEmail = auth.userEmail.value;

    return inquiries.where((i) {
      if (i.status == InquiryStatus.cancelled) return false;
      if (currentUid.isNotEmpty && i.userId == currentUid) return true;
      if (currentEmail.isNotEmpty && i.userId == currentEmail) return true;
      return false;
    }).toList();
  }

  /// Orders of the signed-in customer (excludes open chats).
  List<TireInquiry> get customerInquiries =>
      customerAllChats.where((i) => !i.isOpenChat).toList();

  /// Open chats of the signed-in customer.
  List<TireInquiry> get customerOpenChats =>
      customerAllChats.where((i) => i.isOpenChat).toList();

  /// All active threads (orders + open chats) visible to the signed-in staff member.
  List<TireInquiry> get staffAllChats {
    String currentStaffId = '';
    String currentStaffEmail = '';
    String currentStaffName = '';
    if (Get.isRegistered<AuthController>()) {
      final auth = Get.find<AuthController>();
      if (auth.isStaff) {
        currentStaffId = auth.userId.value.isNotEmpty ? auth.userId.value : auth.userEmail.value;
        currentStaffEmail = auth.userEmail.value;
        currentStaffName = auth.displayName.value;
      }
    }

    final activeInquiries = inquiries.where((i) => i.status != InquiryStatus.cancelled);

    if (currentStaffId.isEmpty) {
      return activeInquiries.toList();
    }

    return activeInquiries.where((i) => i.isVisibleToStaff(
      currentStaffId,
      currentStaffEmail: currentStaffEmail,
      currentStaffName: currentStaffName,
    )).toList();
  }

  /// Orders visible to the signed-in staff member (excludes open chats).
  List<TireInquiry> get staffInquiries =>
      staffAllChats.where((i) => !i.isOpenChat).toList();

  /// Open chats visible to the signed-in staff member.
  List<TireInquiry> get staffOpenChats =>
      staffAllChats.where((i) => i.isOpenChat).toList();

  int get unpaidCount => _isStaffViewer
      ? staffInquiries.where((i) => i.status == InquiryStatus.unpaid).length
      : customerInquiries.where((i) => i.status == InquiryStatus.unpaid).length;

  int get inquiringCount => _isStaffViewer
      ? staffInquiries.where((i) => i.status == InquiryStatus.submitted).length
      : customerInquiries.where((i) => i.status == InquiryStatus.submitted).length;

  int get submittedCount => inquiringCount;

  int get respondedCount => _isStaffViewer
      ? staffInquiries.where((i) => i.status == InquiryStatus.responded).length
      : customerInquiries.where((i) => i.status == InquiryStatus.responded).length;

  int get completedCount => _isStaffViewer
      ? staffInquiries.where((i) => i.status == InquiryStatus.completed).length
      : customerInquiries.where((i) => i.status == InquiryStatus.completed).length;

  int get cancelledCount => _isStaffViewer
      ? staffInquiries.where((i) => i.status == InquiryStatus.cancelled).length
      : customerInquiries.where((i) => i.status == InquiryStatus.cancelled).length;

  // Unread badge counts
  int get unreadResponsesCount => customerAllChats
      .where((i) => i.status != InquiryStatus.cancelled && i.status != InquiryStatus.completed && i.hasCustomerUnread)
      .length;

  int get unreadCustomerMessagesCount => staffAllChats
      .where((i) => i.status != InquiryStatus.cancelled && i.status != InquiryStatus.completed && i.hasStaffUnread)
      .length;

  int get unreadOrderMessagesCount => staffInquiries
      .where((i) => i.status != InquiryStatus.cancelled && i.status != InquiryStatus.completed && i.hasStaffUnread)
      .length;

  int get unreadOpenChatMessagesCount => staffOpenChats
      .where((i) => i.status != InquiryStatus.cancelled && i.status != InquiryStatus.completed && i.hasStaffUnread)
      .length;

  /// Unread count for one filter chip.
  int getCategoryUnreadCount(
    String category, {
    required bool isStaff,
    bool includeOpenChats = true,
  }) {
    final baseList = includeOpenChats
        ? (isStaff ? staffAllChats : customerAllChats)
        : (isStaff ? staffInquiries : customerInquiries);
    final active = baseList.where((i) => i.status != InquiryStatus.cancelled && i.status != InquiryStatus.completed);
    if (category == 'All') {
      return active.where((i) => isStaff ? i.hasStaffUnread : i.hasCustomerUnread).length;
    }
    if (category == 'Open Chats') {
      return active
          .where((i) => i.isOpenChat && (isStaff ? i.hasStaffUnread : i.hasCustomerUnread))
          .length;
    }
    if (category == 'Unpaid') {
      return active
          .where((i) => !i.isOpenChat && i.status == InquiryStatus.unpaid && (isStaff ? i.hasStaffUnread : i.hasCustomerUnread))
          .length;
    }
    if (category == 'Placed' || category == 'Inquired' || category == 'Submitted') {
      return active
          .where((i) => !i.isOpenChat && i.status == InquiryStatus.submitted && (isStaff ? i.hasStaffUnread : i.hasCustomerUnread))
          .length;
    }
    if (category == 'Confirmed' || category == 'Responded') {
      return active
          .where((i) => !i.isOpenChat && i.status == InquiryStatus.responded && (isStaff ? i.hasStaffUnread : i.hasCustomerUnread))
          .length;
    }
    if (category == 'Installed' || category == 'Completed') {
      return 0; // Completed conversations are done; no badge number
    }
    return 0;
  }

  int get placedCount => inquiringCount;
  int get confirmedCount => respondedCount;
  int get installedCount => completedCount;

  /// Unpaid, Placed and Confirmed orders (not yet installed or cancelled).
  List<TireInquiry> get activeInquiries => (_isStaffViewer ? staffInquiries : customerInquiries)
      .where((i) =>
          i.status == InquiryStatus.unpaid ||
          i.status == InquiryStatus.submitted ||
          i.status == InquiryStatus.responded)
      .toList();

  List<TireInquiry> get historyInquiries => (_isStaffViewer ? staffInquiries : customerInquiries)
      .where((i) => i.status == InquiryStatus.cancelled)
      .toList();

  // Portal switch

  void togglePortal() async {
    isShopPortal.value = !isShopPortal.value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefRoleKey, isShopPortal.value);
    } catch (_) {}
  }

  Future<void> _loadPersistedRole() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      isShopPortal.value = prefs.getBool(_prefRoleKey) ?? false;
    } catch (_) {}
  }

  // Creating orders

  Future<TireInquiry> createInquiry({
    required Tire tire,
    required int quantity,
    required bool isSetOfFour,
    String notes = '',
  }) async {
    String userId = 'guest';
    String userName = 'Driver Guest';
    String userPhone = '';

    try {
      if (Get.isRegistered<AuthController>()) {
        final auth = Get.find<AuthController>();
        if (!auth.isGuest.value && auth.userId.value.isNotEmpty) {
          userId = auth.userId.value;
          userName = auth.displayName.value;
          userPhone = auth.userEmail.value;
        }
      }
    } catch (_) {}

    final inquiryId = 'ORD-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';
    final totalTires = isSetOfFour ? quantity * 4 : quantity;
    final quote = TirePriceQuote.compute(
      unitListPrice: tire.priceInPhp,
      tireCount: totalTires,
      isSetOfFour: isSetOfFour,
    );
    // Stored per-tire price (discounted for sets) for backward compatibility.
    final unitPrice = isSetOfFour
        ? quote.unitListPrice * (1 - TirePriceQuote.setOfFourDiscountRate)
        : quote.unitListPrice;
    final double serviceFee = quote.serviceFee;
    final formattedTotal = TirePriceQuote.format(quote.total);
    final formattedSubtotal = TirePriceQuote.format(quote.discountedSubtotal);

    final startingBuffer = StringBuffer();
    startingBuffer.writeln('Treadly Order Details:');
    startingBuffer.writeln('• Order ID: $inquiryId');
    startingBuffer.writeln('• Product: ${tire.brand} ${tire.model} (${tire.size})');
    final qtyText = isSetOfFour
        ? 'Set of 4 (${quantity * 4} pcs)'
        : '$quantity Tire${quantity > 1 ? 's' : ''}';
    startingBuffer.writeln('• Quantity: $qtyText');
    startingBuffer.writeln('• Tires Subtotal: $formattedSubtotal');
    startingBuffer.writeln('• Platform Service Fee: ${TirePriceQuote.format(serviceFee)}');
    startingBuffer.writeln('• Total Amount: $formattedTotal');
    startingBuffer.writeln('• Workshop: ${Shop.name}');
    startingBuffer.writeln('• Bay Service: Drive-in Installation & Wheel Balancing');
    startingBuffer.writeln('• Status: Unpaid (Pending Payment)');
    if (notes.trim().isNotEmpty) {
      startingBuffer.writeln('\nCustomer Note: ${notes.trim()}');
    }

    final initialMessages = <InquiryMessage>[
      InquiryMessage(
        id: 'MSG-${DateTime.now().millisecondsSinceEpoch}',
        senderId: userId,
        senderName: userName,
        senderRole: 'customer',
        text: startingBuffer.toString().trim(),
        timestamp: DateTime.now(),
        isRead: false,
      ),
    ];

    final newInquiry = TireInquiry(
      id: inquiryId,
      userId: userId,
      customerName: userName,
      customerPhone: userPhone,
      tireId: tire.id,
      tireBrand: tire.brand,
      tireModel: tire.model,
      tireSize: tire.size,
      tireImage: tire.imageAsset,
      unitPrice: unitPrice,
      quantity: quantity,
      isSetOfFour: isSetOfFour,
      serviceFee: serviceFee,
      branchName: Shop.name,
      notes: notes.trim(),
      status: InquiryStatus.unpaid, // Initial status is UNPAID until Pay Now is completed
      messages: initialMessages,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    inquiries.insert(0, newInquiry);
    await _persistLocalInquiries();
    await _syncInquiryToFirestore(newInquiry);

    return newInquiry;
  }

  /// Creates an open pre-purchase inquiry chat without needing an order.
  Future<TireInquiry> createOpenChat({
    String topic = 'General Question',
    required String initialMessage,
  }) async {
    String userId = 'guest';
    String userName = 'Driver Guest';
    String userPhone = '';

    try {
      if (Get.isRegistered<AuthController>()) {
        final auth = Get.find<AuthController>();
        if (!auth.isGuest.value && auth.userId.value.isNotEmpty) {
          userId = auth.userId.value;
          userName = auth.displayName.value;
          userPhone = auth.userEmail.value;
        }
      }
    } catch (_) {}

    final now = DateTime.now();
    final chatId = 'CHAT-${now.millisecondsSinceEpoch.toString().substring(7)}';
    final cleanTopic = topic.trim().isEmpty ? 'General Question' : topic.trim();
    final cleanMessage = initialMessage.trim().isEmpty
        ? 'Hello! I have a question about $cleanTopic.'
        : initialMessage.trim();

    final initialMessages = <InquiryMessage>[
      InquiryMessage(
        id: 'MSG-${now.millisecondsSinceEpoch}',
        senderId: userId,
        senderName: userName,
        senderRole: 'customer',
        text: cleanMessage,
        timestamp: now,
        isRead: false,
      ),
    ];

    final newChat = TireInquiry(
      id: chatId,
      threadType: InquiryType.openChat,
      userId: userId,
      customerName: userName,
      customerPhone: userPhone,
      tireId: '',
      tireBrand: 'Open Chat',
      tireModel: cleanTopic,
      tireSize: '',
      tireImage: '',
      unitPrice: 0.0,
      quantity: 0,
      isSetOfFour: false,
      serviceFee: 0.0,
      branchName: Shop.name,
      notes: cleanMessage,
      status: InquiryStatus.submitted,
      messages: initialMessages,
      isCustomerViewed: true,
      isStaffViewed: false,
      createdAt: now,
      updatedAt: now,
    );

    inquiries.insert(0, newChat);
    await _persistLocalInquiries();
    await _syncInquiryToFirestore(newChat);

    return newChat;
  }

  /// Records a simulated payment (or counter payment choice) and moves the order to Placed.
  Future<void> markOrderAsPaid(String inquiryId, {String paymentMethod = 'GCash'}) async {
    final idx = inquiries.indexWhere((i) => i.id == inquiryId);
    if (idx == -1) return;

    final existing = inquiries[idx];
    final updatedMessages = List<InquiryMessage>.from(existing.effectiveMessages);
    final formattedTotal = existing.formattedTotalPrice;
    final isCounter = paymentMethod.toLowerCase().contains('counter');
    final receiptText = isCounter
        ? 'Counter Payment Selected: $formattedTotal to be paid at the workshop counter.\nOrder status is now Placed and queued for workshop confirmation.'
        : 'Payment Confirmed (Simulated): $formattedTotal recorded via $paymentMethod.\nOrder status is now Placed and queued for workshop confirmation.';
    updatedMessages.add(
      InquiryMessage(
        id: 'MSG-${DateTime.now().millisecondsSinceEpoch}',
        senderId: existing.userId,
        senderName: existing.customerName,
        senderRole: 'customer',
        text: receiptText,
        timestamp: DateTime.now(),
        isRead: false,
      ),
    );

    final now = DateTime.now();
    final updated = existing.copyWith(
      status: InquiryStatus.submitted, // Transition to Placed
      messages: updatedMessages,
      updatedAt: now,
    );

    inquiries[idx] = updated;
    inquiries.refresh();
    await _persistLocalInquiries();
    try {
      await FirebaseFirestore.instance.collection('inquiries').doc(inquiryId).set(
        {
          'status': InquiryStatus.submitted.value,
          'messages': updatedMessages.map((m) => m.toJson()).toList(),
          'updated_at': now.toIso8601String(),
        },
        SetOptions(merge: true),
      );
    } catch (e) {
      debugPrint('[InquiryController] Error recording payment in Firestore: $e');
    }
  }

  // Chat

  /// Sends a chat message. A staff reply to a Placed order confirms it.
  Future<void> sendInquiryMessage({
    required String inquiryId,
    required String text,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    final index = inquiries.indexWhere((i) => i.id == inquiryId);
    if (index < 0) return;

    final currentInquiry = inquiries[index];

    String senderId = 'guest';
    String senderName = 'Customer';
    bool isStaffSender = false;
    String currentStaffId = '';

    try {
      if (Get.isRegistered<AuthController>()) {
        final auth = Get.find<AuthController>();
        if (auth.isAdmin) return;
        if (auth.userId.value.isNotEmpty) {
          senderId = auth.userId.value;
        } else if (auth.userEmail.value.isNotEmpty) {
          senderId = auth.userEmail.value;
        }
        if (auth.displayName.value.isNotEmpty) {
          senderName = auth.displayName.value;
        }
        isStaffSender = auth.isStaff;
        if (isStaffSender) {
          currentStaffId = senderId;
          if (senderName.isNotEmpty && senderName.toLowerCase() != 'staff') {
            activeStaffDisplayName.value = senderName;
          }
        }
      }
    } catch (_) {}

    final resolvedSenderName = isStaffSender
        ? (senderName.isNotEmpty && senderName.toLowerCase() != 'staff'
            ? senderName
            : (activeStaffDisplayName.value.isNotEmpty ? activeStaffDisplayName.value : 'jhon'))
        : senderName;

    final message = InquiryMessage(
      id: 'MSG-${DateTime.now().millisecondsSinceEpoch}',
      senderId: senderId,
      senderName: resolvedSenderName,
      senderRole: isStaffSender ? 'staff' : 'customer',
      text: trimmed,
      timestamp: DateTime.now(),
      isRead: false,
    );

    final updatedMessages = List<InquiryMessage>.from(currentInquiry.effectiveMessages)..add(message);

    // First staff reply moves a Placed order to Confirmed.
    InquiryStatus newStatus = currentInquiry.status;
    if (isStaffSender && currentInquiry.status == InquiryStatus.submitted) {
      newStatus = InquiryStatus.responded;
    }

    // The staff member who replies first claims the order.
    String? assignedId = currentInquiry.assignedStaffId;
    String? assignedName = currentInquiry.assignedStaffName;
    if (isStaffSender) {
      if (assignedId == null || assignedId.isEmpty || assignedId == 'staff') {
        assignedId = currentStaffId.isNotEmpty ? currentStaffId : 'staff';
        assignedName = resolvedSenderName;
      } else {
        // Keep name fresh if staff renamed
        assignedName = resolvedSenderName;
      }
    }

    final updatedInquiry = currentInquiry.copyWith(
      messages: updatedMessages,
      status: newStatus,
      assignedStaffId: assignedId,
      assignedStaffName: assignedName,
      isCustomerViewed: isStaffSender ? false : true,
      isStaffViewed: isStaffSender ? true : false,
      updatedAt: DateTime.now(),
    );

    inquiries[index] = updatedInquiry;
    inquiries.refresh();
    await _persistLocalInquiries();

    try {
      final payload = <String, dynamic>{
        'messages': updatedMessages.map((m) => m.toJson()).toList(),
        'is_customer_viewed': isStaffSender ? false : true,
        'is_staff_viewed': isStaffSender ? true : false,
        'updated_at': DateTime.now().toIso8601String(),
      };
      if (isStaffSender) {
        payload['status'] = newStatus.value;
        payload['assigned_staff_id'] = assignedId;
        payload['assigned_staff_name'] = assignedName;
      }
      await FirebaseFirestore.instance.collection('inquiries').doc(inquiryId).set(
        payload,
        SetOptions(merge: true),
      );
    } catch (e) {
      debugPrint('[InquiryController] Error sending message to Firestore: $e');
    }
  }

  /// Marks the other side's messages as read.
  Future<void> markMessagesAsRead(String inquiryId, {required bool isStaffViewer}) async {
    final index = inquiries.indexWhere((i) => i.id == inquiryId);
    if (index < 0) return;

    final currentInquiry = inquiries[index];
    bool hasChanges = false;

    bool updatedCustomerViewed = currentInquiry.isCustomerViewed;
    bool updatedStaffViewed = currentInquiry.isStaffViewed;

    if (!isStaffViewer && !currentInquiry.isCustomerViewed) {
      updatedCustomerViewed = true;
      hasChanges = true;
    }
    if (isStaffViewer && !currentInquiry.isStaffViewed) {
      updatedStaffViewed = true;
      hasChanges = true;
    }

    final updatedMessages = currentInquiry.effectiveMessages.map((m) {
      // If customer is viewing, mark staff messages as read
      if (!isStaffViewer && m.isStaff && !m.isRead) {
        hasChanges = true;
        return m.copyWith(isRead: true);
      }
      // If staff is viewing, mark customer messages as read
      if (isStaffViewer && !m.isStaff && !m.isRead) {
        hasChanges = true;
        return m.copyWith(isRead: true);
      }
      return m;
    }).toList();

    if (hasChanges) {
      final updatedInquiry = currentInquiry.copyWith(
        messages: updatedMessages,
        isCustomerViewed: updatedCustomerViewed,
        isStaffViewed: updatedStaffViewed,
      );
      inquiries[index] = updatedInquiry;
      inquiries.refresh();
      await _persistLocalInquiries();

      try {
        await FirebaseFirestore.instance.collection('inquiries').doc(inquiryId).set(
          {
            'messages': updatedMessages.map((m) => m.toJson()).toList(),
            'is_customer_viewed': updatedCustomerViewed,
            'is_staff_viewed': updatedStaffViewed,
          },
          SetOptions(merge: true),
        );
      } catch (e) {
        debugPrint('[InquiryController] Error marking read in Firestore: $e');
      }
    }
  }

  // Status changes

  Future<void> updateInquiryStatus(String inquiryId, InquiryStatus newStatus) async {
    final index = inquiries.indexWhere((i) => i.id == inquiryId);
    if (index >= 0) {
      final inq = inquiries[index];

      // Installed orders cannot be cancelled.
      if (inq.status == InquiryStatus.completed && newStatus == InquiryStatus.cancelled) {
        debugPrint('[InquiryController] Blocked attempt to cancel completed inquiry #$inquiryId');
        return;
      }

      String? assignedId = inq.assignedStaffId;
      String? assignedName = inq.assignedStaffName;
      bool isStaffActor = false;
      if (Get.isRegistered<AuthController>()) {
        final auth = Get.find<AuthController>();
        isStaffActor = auth.isStaff || auth.isAdmin;
        if (auth.isStaff && (assignedId == null || assignedId.isEmpty)) {
          assignedId = auth.userId.value.isNotEmpty ? auth.userId.value : auth.userEmail.value;
          assignedName = auth.displayName.value;
        }
      }

      final isCompleted = newStatus == InquiryStatus.completed;
      final updatedMessages = isCompleted
          ? inq.messages.map((m) => m.copyWith(isRead: true)).toList()
          : inq.messages;

      final updated = inq.copyWith(
        status: newStatus,
        assignedStaffId: assignedId,
        assignedStaffName: assignedName,
        messages: updatedMessages,
        isCustomerViewed: true,
        isStaffViewed: true,
        updatedAt: DateTime.now(),
      );
      inquiries[index] = updated;
      inquiries.refresh();
      await _persistLocalInquiries();

      try {
        final payload = <String, dynamic>{
          'status': newStatus.value,
          'messages': updatedMessages.map((m) => m.toJson()).toList(),
          'is_customer_viewed': true,
          'is_staff_viewed': true,
          'updated_at': DateTime.now().toIso8601String(),
        };
        if (isStaffActor) {
          payload['assigned_staff_id'] = assignedId;
          payload['assigned_staff_name'] = assignedName;
        }
        await FirebaseFirestore.instance.collection('inquiries').doc(inquiryId).set(
          payload,
          SetOptions(merge: true),
        );
      } catch (e) {
        debugPrint('[InquiryController] Error updating status in Firestore: $e');
      }
    }
  }

  /// Renames a staff member in every chat they took part in.
  Future<void> updateStaffDisplayName({required String staffId, required String newDisplayName}) async {
    final cleanName = newDisplayName.trim();
    if (cleanName.isEmpty) return;

    activeStaffDisplayName.value = cleanName;
    staffNames[staffId] = cleanName;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('latest_staff_name', cleanName);
    } catch (_) {}

    bool hasAnyUpdates = false;
    for (int i = 0; i < inquiries.length; i++) {
      final inq = inquiries[i];
      bool inqUpdated = false;

      String? updatedAssignedId = inq.assignedStaffId;
      String? updatedAssignedName = inq.assignedStaffName;

      final hasStaffMsgs = inq.messages.any((m) => m.isStaff);
      final isAssignedToThisStaff = inq.assignedStaffId == staffId ||
          (inq.assignedStaffId == null || inq.assignedStaffId!.isEmpty || inq.assignedStaffId == 'staff');

      if (hasStaffMsgs && isAssignedToThisStaff) {
        updatedAssignedId = staffId;
        updatedAssignedName = cleanName;
        inqUpdated = true;
      }

      final updatedMessages = inq.messages.map((m) {
        if (m.isStaff) {
          final cleanPrev = m.senderName.replaceAll(RegExp(r'\s*\(Staff\)', caseSensitive: false), '').trim();
          if (m.senderId == staffId ||
              m.senderId == 'staff' ||
              m.senderId == 'guest' ||
              cleanPrev.toLowerCase() == 'staff' ||
              cleanPrev.isEmpty ||
              m.senderRole == 'staff') {
            inqUpdated = true;
            return m.copyWith(senderName: cleanName, senderId: staffId);
          }
        }
        return m;
      }).toList();

      if (inqUpdated) {
        hasAnyUpdates = true;
        final updatedInq = inq.copyWith(
          assignedStaffId: updatedAssignedId,
          assignedStaffName: updatedAssignedName,
          messages: updatedMessages,
          updatedAt: DateTime.now(),
        );
        inquiries[i] = updatedInq;
        _syncInquiryToFirestore(updatedInq);
      }
    }

    if (hasAnyUpdates) {
      inquiries.refresh();
      await _persistLocalInquiries();
    }
  }

  /// Fixes old data: strips ' (Staff)' suffixes and replaces the generic 'staff' name
  /// with the real staff name, then saves the fix to Firestore.
  void sanitizeStaffData() {
    String resolvedStaffName = activeStaffDisplayName.value.trim();
    if (resolvedStaffName.isEmpty || resolvedStaffName.toLowerCase() == 'staff') {
      resolvedStaffName = 'jhon';
    }

    String currentStaffId = 'staff';
    bool canSyncRepairsToFirestore = false;
    if (Get.isRegistered<AuthController>()) {
      final auth = Get.find<AuthController>();
      if (auth.isStaff) {
        canSyncRepairsToFirestore = true;
        if (auth.displayName.value.isNotEmpty && auth.displayName.value.toLowerCase() != 'staff') {
          resolvedStaffName = auth.displayName.value.trim();
          activeStaffDisplayName.value = resolvedStaffName;
        }
        if (auth.userId.value.isNotEmpty) {
          currentStaffId = auth.userId.value;
        } else if (auth.userEmail.value.isNotEmpty) {
          currentStaffId = auth.userEmail.value;
        }
      }
    }

    bool modified = false;
    for (int i = 0; i < inquiries.length; i++) {
      final inq = inquiries[i];
      bool inqChanged = false;
      String? assignedId = inq.assignedStaffId;
      String? assignedName = inq.assignedStaffName;

      // Fill in a missing or generic assignedStaffName.
      if (assignedName == null || assignedName.trim().isEmpty || assignedName.trim().toLowerCase() == 'staff') {
        if (inq.messages.any((m) => m.isStaff)) {
          assignedName = resolvedStaffName;
          inqChanged = true;
        }
      }

      final updatedMessages = inq.messages.map((m) {
        if (m.isStaff) {
          final cleanPrev = m.senderName.replaceAll(RegExp(r'\s*\(Staff\)', caseSensitive: false), '').trim();
          if (m.senderName.contains('(Staff)') ||
              cleanPrev.isEmpty ||
              cleanPrev.toLowerCase() == 'staff' ||
              cleanPrev.toLowerCase() == 'guest') {
            inqChanged = true;
            final targetName = (assignedName != null && assignedName.isNotEmpty && assignedName.toLowerCase() != 'staff')
                ? assignedName
                : resolvedStaffName;
            return m.copyWith(
              senderName: targetName,
              senderId: (m.senderId == 'staff' || m.senderId == 'guest' || m.senderId.isEmpty) ? currentStaffId : m.senderId,
            );
          }
        }
        return m;
      }).toList();

      if (inq.messages.any((m) => m.isStaff) && (assignedId == null || assignedId.isEmpty || assignedId == 'staff')) {
        assignedId = currentStaffId;
        assignedName = resolvedStaffName;
        inqChanged = true;
      }

      if (inqChanged) {
        modified = true;
        final repairedInquiry = inq.copyWith(
          messages: updatedMessages,
          assignedStaffId: assignedId,
          assignedStaffName: assignedName,
        );
        inquiries[i] = repairedInquiry;
        if (canSyncRepairsToFirestore &&
            (assignedId == null ||
                assignedId.isEmpty ||
                assignedId == 'staff' ||
                assignedId == currentStaffId)) {
          _syncInquiryToFirestore(repairedInquiry);
        }
      }
    }

    if (modified) {
      inquiries.refresh();
      _persistLocalInquiries();
    }
  }

  Future<void> cancelInquiry(String inquiryId) async {
    final inq = inquiries.firstWhereOrNull((i) => i.id == inquiryId);
    if (inq != null && inq.status == InquiryStatus.completed) {
      showToast('Completed inquiries cannot be cancelled.');
      return;
    }
    await updateInquiryStatus(inquiryId, InquiryStatus.cancelled);
  }

  // Firestore sync

  Future<void> _syncInquiryToFirestore(TireInquiry inquiry) async {
    try {
      await FirebaseFirestore.instance
          .collection('inquiries')
          .doc(inquiry.id)
          .set(inquiry.toJson(), SetOptions(merge: true));
    } catch (e) {
      debugPrint('[InquiryController] Firestore push note: $e');
    }
  }

  void _startFirestoreInquiriesStream() {
    try {
      _firestoreSubscription?.cancel();

      if (!Get.isRegistered<AuthController>()) {
        inquiries.clear();
        return;
      }
      final auth = Get.find<AuthController>();

      // Guests have no orders; clear anything left from a previous user.
      if (auth.isGuest.value) {
        inquiries.clear();
        _clearLocalCache();
        return;
      }

      Query<Map<String, dynamic>> query = FirebaseFirestore.instance.collection('inquiries');

      if (auth.isStaff || auth.isAdmin) {
        // Staff & Admin: the 100 newest orders & open chats.
        query = query.orderBy('created_at', descending: true).limit(100);
      } else {
        // Customer: only their own orders.
        final uid = auth.userId.value;
        final email = auth.userEmail.value;
        query = query.where('user_id', isEqualTo: uid.isNotEmpty ? uid : email);
      }

      _firestoreSubscription = query.snapshots().listen(
        (snapshot) {
          final cloudList = snapshot.docs
              .map((doc) => TireInquiry.fromJson(doc.data()))
              .toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

          inquiries.assignAll(cloudList);
          sanitizeStaffData();
          _persistLocalInquiries();
        },
        onError: (err) {
          debugPrint('[InquiryController] Firestore stream note: $err');
        },
      );
    } catch (e) {
      debugPrint('[InquiryController] Firestore init note: $e');
    }
  }

  /// Fetches orders once (pull to refresh).
  Future<void> refreshInquiries() async {
    try {
      if (!Get.isRegistered<AuthController>()) return;
      final auth = Get.find<AuthController>();
      if (auth.isGuest.value) {
        inquiries.clear();
        return;
      }

      Query<Map<String, dynamic>> query = FirebaseFirestore.instance.collection('inquiries');
      if (auth.isStaff || auth.isAdmin) {
        query = query.orderBy('created_at', descending: true).limit(100);
      } else {
        final uid = auth.userId.value;
        final email = auth.userEmail.value;
        query = query.where('user_id', isEqualTo: uid.isNotEmpty ? uid : email);
      }

      final snapshot = await query.get();

      final cloudList = snapshot.docs
          .map((doc) => TireInquiry.fromJson(doc.data()))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

      inquiries.assignAll(cloudList);
      sanitizeStaffData();
      await _persistLocalInquiries();
    } catch (e) {
      debugPrint('[InquiryController] Manual refresh error: $e');
    }
  }

  Future<void> deleteInquiry(String inquiryId) async {
    inquiries.removeWhere((i) => i.id == inquiryId);
    await _persistLocalInquiries();

    try {
      await FirebaseFirestore.instance.collection('inquiries').doc(inquiryId).delete();
    } catch (e) {
      debugPrint('[InquiryController] Error deleting from Firestore: $e');
    }
  }

  // Local cache

  /// Clears orders on sign-out.
  Future<void> clearOnSignOut() async {
    _firestoreSubscription?.cancel();
    _firestoreSubscription = null;
    inquiries.clear();
    await _clearLocalCache();
  }

  Future<void> _clearLocalCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefInquiriesKey);
    } catch (e) {
      debugPrint('[InquiryController] Clear cache note: $e');
    }
  }

  Future<void> _persistLocalInquiries() async {
    try {
      if (Get.isRegistered<AuthController>()) {
        final auth = Get.find<AuthController>();
        if (auth.isGuest.value) {
          return; // Never persist inquiries for guest / logged out sessions
        }
      }
      final prefs = await SharedPreferences.getInstance();
      final jsonList = inquiries.map((i) => i.toJson()).toList();
      await prefs.setString(_prefInquiriesKey, jsonEncode(jsonList));
    } catch (e) {
      debugPrint('[InquiryController] Local persist note: $e');
    }
  }

  Future<void> _loadLocalInquiries() async {
    try {
      if (Get.isRegistered<AuthController>()) {
        final auth = Get.find<AuthController>();
        if (auth.isGuest.value) {
          inquiries.clear();
          return;
        }
      }
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefInquiriesKey);
      if (raw != null && raw.isNotEmpty) {
        final List<dynamic> decoded = jsonDecode(raw) as List<dynamic>;
        final loaded = decoded
            .map((item) => TireInquiry.fromJson(item as Map<String, dynamic>))
            .toList();
        inquiries.assignAll(loaded);
        sanitizeStaffData();
      } else {
        inquiries.clear();
      }
    } catch (e) {
      debugPrint('[InquiryController] Local load note: $e');
      inquiries.clear();
    }
  }
}
