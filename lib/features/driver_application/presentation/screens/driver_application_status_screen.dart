import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';
import 'package:ridex/core/widgets/status_chip.dart';

class DriverApplicationStatusScreen extends ConsumerWidget {
  const DriverApplicationStatusScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionControllerProvider);
    final approvalStatus = session.user?.driverApprovalStatus;
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    String tr(String en, String ar) => isAr ? ar : en;

    final (title, subtitle, chipLabel) = switch (approvalStatus) {
      DriverApprovalStatus.approved => (
          tr('Approved for driver access', 'تمت الموافقة على حساب السائق'),
          tr(
            'Your RideX driver account can access the full driver flow.',
            'يمكن لحساب السائق الخاص بك الوصول إلى جميع ميزات القيادة في RideX.',
          ),
          tr('Approved', 'مقبول'),
        ),
      DriverApprovalStatus.rejected => (
          tr('Application rejected', 'تم رفض الطلب'),
          tr(
            'Your driver account needs review before you can go online.',
            'يحتاج حساب السائق الخاص بك إلى مراجعة قبل أن تتمكن من الاتصال.',
          ),
          tr('Rejected', 'مرفوض'),
        ),
      _ => (
          tr('Application pending review', 'الطلب قيد المراجعة'),
          tr(
            'Your account is waiting for manual approval before driver access is unlocked.',
            'حسابك بانتظار الموافقة اليدوية قبل تفعيل صلاحية السائق.',
          ),
          tr('Pending', 'قيد الانتظار'),
        ),
    };

    return AppScaffold(
      title: tr('Driver application', 'طلب السائق'),
      body: ListView(
        children: [
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.headlineLarge,
                ),
              ),
              StatusChip(label: chipLabel),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Card(
            child: ListTile(
              title: Text(tr('Driver account status', 'حالة حساب السائق')),
              subtitle: Text(subtitle),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          AppButton(
            label: tr('Refresh status', 'تحديث الحالة'),
            variant: AppButtonVariant.secondary,
            onPressed: () =>
                ref.read(sessionControllerProvider.notifier).refreshSession(),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (approvalStatus == DriverApprovalStatus.approved)
            AppButton(
              label: tr('Back to driver home', 'العودة إلى رئيسية السائق'),
              onPressed: () => context.go('/driver/home'),
            ),
          if (approvalStatus != DriverApprovalStatus.approved)
            AppButton(
              label: tr('Sign out', 'تسجيل الخروج'),
              variant: AppButtonVariant.secondary,
              onPressed: () =>
                  ref.read(sessionControllerProvider.notifier).signOut(),
            ),
        ],
      ),
    );
  }
}
