import 'package:flutter_test/flutter_test.dart';
import 'package:treadly/controllers/admin/admin_controller.dart';
import 'package:treadly/controllers/auth_controller.dart';
import 'package:treadly/controllers/inquiry/inquiry_controller.dart';
import 'package:treadly/models/app_user_record.dart';
import 'package:treadly/models/inquiry.dart';
import 'package:treadly/models/user_report.dart';

TireInquiry _datedOrder(
  String id,
  InquiryStatus status,
  DateTime createdAt, {
  int qty = 1,
  double price = 10000,
  bool set = false,
}) {
  return TireInquiry(
    id: id,
    userId: 'u1',
    customerName: 'Driver One',
    customerPhone: 'driver@example.com',
    tireId: 't1',
    tireBrand: 'Michelin',
    tireModel: 'Pilot Sport 5',
    tireSize: '225/45 R18',
    tireImage: '',
    unitPrice: set ? price * 0.90 : price,
    quantity: qty,
    isSetOfFour: set,
    branchName: 'Treadly Auto & Tire Center',
    status: status,
    createdAt: createdAt,
    updatedAt: createdAt,
  );
}

TireInquiry _openChat(String id, DateTime createdAt, {InquiryStatus status = InquiryStatus.submitted}) {
  return TireInquiry(
    id: id,
    threadType: InquiryType.openChat,
    userId: 'u1',
    customerName: 'Driver One',
    customerPhone: 'driver@example.com',
    tireId: '',
    tireBrand: 'Open Chat',
    tireModel: 'Tire Fitment Advice',
    tireSize: '',
    tireImage: '',
    unitPrice: 0,
    quantity: 0,
    serviceFee: 0,
    branchName: 'Treadly Auto & Tire Center',
    notes: 'Do these fit a 2022 Civic?',
    status: status,
    createdAt: createdAt,
    updatedAt: createdAt,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Admin & Staff role separation', () {
    test('admin@treadly.com is recognized as admin and not staff', () {
      final auth = AuthController();
      auth.userEmail.value = ' Admin@Treadly.com ';
      expect(auth.isAdmin, isTrue);
      expect(auth.isStaff, isFalse);
    });

    test('role=admin grants admin access regardless of email', () {
      final auth = AuthController();
      auth.userEmail.value = 'owner@gmail.com';
      auth.userRole.value = 'admin';
      expect(auth.isAdmin, isTrue);
      expect(auth.isStaff, isFalse);
    });

    test('regular @treadly.com staff remains staff and not admin', () {
      final auth = AuthController();
      auth.userEmail.value = 'tech@treadly.com';
      expect(auth.isStaff, isTrue);
      expect(auth.isAdmin, isFalse);
    });

    test('Firebase custom claims override email domain checks when verified', () {
      expect(AuthController.roleFromClaims({'role': 'admin'}), 'admin');
      expect(AuthController.roleFromClaims({'role': 'staff'}), 'staff');
      expect(AuthController.roleFromClaims({'admin': true}), 'admin');
      expect(AuthController.roleFromClaims({'staff': true}), 'staff');
      expect(AuthController.roleFromClaims({}), isNull);

      final auth = AuthController();
      auth.hasTokenClaims.value = true;
      auth.userEmail.value = 'admin@treadly.com';
      auth.userRole.value = 'customer';
      expect(auth.isAdmin, isFalse);
      expect(auth.isStaff, isFalse);

      auth.userEmail.value = 'owner@gmail.com';
      auth.userRole.value = 'staff';
      expect(auth.isStaff, isTrue);
      expect(auth.isAdmin, isFalse);
    });
  });

  group('UserReport, AppUserRecord & AdminController moderation', () {
    test('UserReport JSON round-trip preserves fields and status', () {
      final now = DateTime(2026, 11, 15, 10, 30);
      final report = UserReport(
        id: 'RPT-1001',
        reportedUserId: 'usr-99',
        reportedUserName: 'Troll Driver',
        reportedUserEmail: 'troll@example.com',
        reportedByStaffId: 'staff-1',
        reportedByStaffName: 'jhon',
        inquiryId: 'CHAT-500',
        reason: 'Trolling / Wasting time',
        details: 'Repeated spam messages',
        status: ReportStatus.pending,
        createdAt: now,
        updatedAt: now,
      );

      final parsed = UserReport.fromJson(report.toJson());
      expect(parsed.id, 'RPT-1001');
      expect(parsed.reportedUserId, 'usr-99');
      expect(parsed.reportedUserEmail, 'troll@example.com');
      expect(parsed.status, ReportStatus.pending);
      expect(parsed.reason, 'Trolling / Wasting time');
    });

    test('AppUserRecord role & status flags work accurately', () {
      final admin = AppUserRecord.fromJson({
        'user_id': 'a1',
        'email': 'admin@treadly.com',
        'name': 'Admin',
      });
      expect(admin.isAdmin, isTrue);
      expect(admin.isStaff, isFalse);
      expect(admin.isActive, isTrue);

      final blocked = AppUserRecord.fromJson({
        'user_id': 'u2',
        'email': 'bad@example.com',
        'name': 'Bad User',
        'status': 'blocked',
        'status_reason': 'Spam',
      });
      expect(blocked.isBlocked, isTrue);
      expect(blocked.isActive, isFalse);
      expect(blocked.statusLabel, 'Blocked');
    });

    test('AdminController blocks, unblocks, and terminates users and resolves reports', () async {
      final adminCtrl = AdminController();
      adminCtrl.users.addAll([
        const AppUserRecord(
          uid: 'usr-1',
          name: 'Troll User',
          email: 'troll@example.com',
          role: 'customer',
          status: 'active',
        ),
        const AppUserRecord(
          uid: 'adm-1',
          name: 'Shop Admin',
          email: 'admin@treadly.com',
          role: 'admin',
          status: 'active',
        ),
      ]);

      final report = await adminCtrl.submitReport(
        reportedUserId: 'usr-1',
        reportedUserName: 'Troll User',
        reportedUserEmail: 'troll@example.com',
        inquiryId: 'CHAT-101',
        reason: 'Trolling / Wasting time',
      );
      expect(adminCtrl.pendingReportsCount, 1);

      // Admin cannot be blocked or terminated
      final blockedAdmin = await adminCtrl.blockUser(userId: 'adm-1');
      expect(blockedAdmin, isFalse);

      // Block user and verify report resolves
      final blockedOk = await adminCtrl.blockUser(
        userId: 'usr-1',
        reason: 'Spamming chat',
        reportId: report.id,
      );
      expect(blockedOk, isTrue);
      expect(adminCtrl.users.first.isBlocked, isTrue);
      expect(adminCtrl.pendingReportsCount, 0);
      expect(adminCtrl.reports.first.status, ReportStatus.resolved);
      expect(adminCtrl.reports.first.resolutionAction, 'blocked');

      // Unblock restores blocked user
      final unblockOk = await adminCtrl.unblockUser(userId: 'usr-1');
      expect(unblockOk, isTrue);
      expect(adminCtrl.users.first.isActive, isTrue);

      // Terminate user permanently
      final termOk = await adminCtrl.terminateUser(
        userId: 'usr-1',
        reason: 'Repeated trolling',
      );
      expect(termOk, isTrue);
      expect(adminCtrl.users.first.isTerminated, isTrue);

      // Terminated user cannot be unblocked
      final restoreTerm = await adminCtrl.unblockUser(userId: 'usr-1');
      expect(restoreTerm, isFalse);
      expect(adminCtrl.users.first.isTerminated, isTrue);
    });
  });

  group('Open Chat & Date-Range Sales Export', () {
    test('Open Chats never pollute order metrics or add ₱150 service fee', () async {
      final ctrl = InquiryController();
      ctrl.inquiries.clear();

      final chat = await ctrl.createOpenChat(
        topic: 'Tire Fitment Advice',
        initialMessage: 'Will 225/45 R18 fit a Civic?',
      );
      expect(chat.isOpenChat, isTrue);
      expect(chat.id.startsWith('CHAT-'), isTrue);
      expect(chat.serviceFee, 0.0);
      expect(chat.totalPrice, 0.0);
      expect(chat.orderId, chat.id);

      // Completing an open chat should NOT count as an installed order or revenue
      await ctrl.updateInquiryStatus(chat.id, InquiryStatus.completed);
      expect(ctrl.completedOrdersCount, 0);
      expect(ctrl.totalRevenue, 0.0);
      expect(ctrl.openOrdersCount, 0);

      // JSON round-trip preserves openChat type and 0 service fee
      final roundTrip = TireInquiry.fromJson(chat.toJson());
      expect(roundTrip.isOpenChat, isTrue);
      expect(roundTrip.serviceFee, 0.0);
    });

    test('Sales report filtering and export support Day, Month, and Custom Range', () {
      final ctrl = InquiryController();
      ctrl.inquiries.clear();
      ctrl.inquiries.addAll([
        _datedOrder('ORD-OCT', InquiryStatus.completed, DateTime(2026, 10, 15, 14, 0), qty: 1, price: 8000),
        _datedOrder('ORD-NOV1', InquiryStatus.completed, DateTime(2026, 11, 2, 9, 0), qty: 2, price: 10000),
        _datedOrder('ORD-NOV2', InquiryStatus.completed, DateTime(2026, 11, 20, 16, 30), qty: 1, price: 5000),
        _datedOrder('ORD-DEC1', InquiryStatus.submitted, DateTime(2026, 12, 1, 11, 0), qty: 1, price: 7000),
        _openChat('CHAT-NOV', DateTime(2026, 11, 20, 17, 0), status: InquiryStatus.completed),
      ]);

      // By Month: November 2026
      final novStart = DateTime(2026, 11, 1);
      final novEnd = DateTime(2026, 11, 30);
      expect(ctrl.getInquiriesInRange(startDate: novStart, endDate: novEnd).length, 2);
      expect(ctrl.getCompletedCountInRange(startDate: novStart, endDate: novEnd), 2);
      // (2*10000 + 150) + (5000 + 150) = 25,300
      expect(ctrl.getRevenueInRange(startDate: novStart, endDate: novEnd), 25300);
      expect(ctrl.getServiceFeesInRange(startDate: novStart, endDate: novEnd), 300);

      // By Day: Nov 20, 2026 (excludes the open chat on that same day)
      final dayNov20 = DateTime(2026, 11, 20);
      expect(ctrl.getInquiriesInRange(startDate: dayNov20, endDate: dayNov20).length, 1);
      expect(ctrl.getRevenueInRange(startDate: dayNov20, endDate: dayNov20), 5150);

      // Custom Range: Oct 15 to Nov 5
      final rangeStart = DateTime(2026, 10, 15);
      final rangeEnd = DateTime(2026, 11, 5);
      expect(ctrl.getInquiriesInRange(startDate: rangeStart, endDate: rangeEnd).length, 2);
      // (8000 + 150) + (20000 + 150) = 28,300
      expect(ctrl.getRevenueInRange(startDate: rangeStart, endDate: rangeEnd), 28300);

      // CSV & Executive summary reflect the exact chosen range
      final csv = ctrl.generateCsvExport(
        startDate: novStart,
        endDate: novEnd,
        rangeLabel: 'Month: November 2026',
      );
      expect(csv, contains('Month: November 2026'));
      expect(csv, contains('Start Date,2026-11-01'));
      expect(csv, contains('End Date,2026-11-30'));
      expect(csv, contains('Gross Revenue,PHP 25300.00'));
      expect(csv, contains('Platform Service Fees,PHP 300.00'));
      expect(csv, contains('TRD-DNOV1'));
      expect(csv, contains('TRD-DNOV2'));
      expect(csv, isNot(contains('2026-10-15')));
      expect(csv, isNot(contains('CHAT-NOV')));

      final summary = ctrl.generateExecutiveTextSummary(
        startDate: dayNov20,
        endDate: dayNov20,
        rangeLabel: 'Day: Nov 20, 2026',
      );
      expect(summary, contains('Report Period: Day: Nov 20, 2026'));
      expect(summary, contains('Gross Revenue: ₱5150'));
    });
  });
}
