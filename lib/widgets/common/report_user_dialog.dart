import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../controllers/admin/admin_controller.dart';
import '../../core/app_theme.dart';
import '../../core/toast.dart';
import '../../models/inquiry.dart';

/// Shared dialog allowing shop staff to report a trolling or abusive customer
/// to the Admin Portal for review, blocking, or account termination.
Future<void> showReportUserDialog(
  BuildContext context, {
  required TireInquiry inquiry,
}) async {
  if (inquiry.userId.trim().isEmpty || inquiry.userId == 'guest') {
    showToast('Guest sessions cannot be reported.');
    return;
  }

  const reasons = [
    'Trolling / Wasting time',
    'Spam / Fake inquiries',
    'Abusive or rude language',
    'Other',
  ];

  String selectedReason = reasons.first;
  final detailsCtrl = TextEditingController();

  final adminCtrl = Get.isRegistered<AdminController>()
      ? Get.find<AdminController>()
      : Get.put(AdminController(), permanent: true);

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (context, setModalState) {
        return AlertDialog(
          backgroundColor: AppTheme.surfaceDark,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Row(
            children: [
              const Icon(LucideIcons.flag, color: AppTheme.statusCancelled, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Report ${inquiry.customerName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Send a report for #${inquiry.orderId} so an Admin can review, block, or terminate this user.',
                  style: const TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Reason',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: reasons.map((reason) {
                    final isSelected = selectedReason == reason;
                    return ChoiceChip(
                      label: Text(
                        reason,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isSelected ? Colors.white : AppTheme.textPrimary,
                        ),
                      ),
                      selected: isSelected,
                      selectedColor: AppTheme.statusCancelled,
                      backgroundColor: AppTheme.inputBg,
                      side: BorderSide(
                        color: isSelected ? AppTheme.statusCancelled : AppTheme.borderDark,
                      ),
                      onSelected: (_) => setModalState(() => selectedReason = reason),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: detailsCtrl,
                  maxLines: 3,
                  style: const TextStyle(fontSize: 13, color: AppTheme.textPrimary),
                  decoration: InputDecoration(
                    hintText: 'Add details for Admin (optional)...',
                    hintStyle: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                    filled: true,
                    fillColor: AppTheme.inputBg,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: AppTheme.borderDark),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: AppTheme.borderDark),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel', style: TextStyle(color: AppTheme.textSecondary)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.statusCancelled,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () async {
                final details = detailsCtrl.text.trim();
                Navigator.of(ctx).pop();
                await adminCtrl.submitReport(
                  reportedUserId: inquiry.userId,
                  reportedUserName: inquiry.customerName,
                  reportedUserEmail: inquiry.customerPhone,
                  inquiryId: inquiry.id,
                  reason: selectedReason,
                  details: details,
                );
              },
              child: const Text('Send Report', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    ),
  );
}
