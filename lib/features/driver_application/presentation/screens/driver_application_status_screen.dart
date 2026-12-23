import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';
import 'package:ridex/core/widgets/status_chip.dart';

class DriverApplicationStatusScreen extends ConsumerStatefulWidget {
  const DriverApplicationStatusScreen({super.key});

  @override
  ConsumerState<DriverApplicationStatusScreen> createState() =>
      _DriverApplicationStatusScreenState();
}

class _DriverApplicationStatusScreenState
    extends ConsumerState<DriverApplicationStatusScreen> {
  bool _refreshing = false;
  bool _signingOut = false;

  Future<void> _refreshStatus(String errorMessage) async {
    if (_refreshing || _signingOut) return;
    setState(() => _refreshing = true);
    try {
      await ref.read(sessionControllerProvider.notifier).refreshSession();
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(errorMessage)));
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _signOut(String errorMessage) async {
    if (_signingOut || _refreshing) return;
    setState(() => _signingOut = true);
    try {
      await ref.read(sessionControllerProvider.notifier).signOut();
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(errorMessage)));
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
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
            isLoading: _refreshing,
            onPressed: _signingOut
                ? null
                : () => _refreshStatus(
                    tr('Could not refresh status.', 'تعذر تحديث الحالة.')),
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
              isLoading: _signingOut,
              onPressed: _refreshing
                  ? null
                  : () => _signOut(tr('Sign out could not be confirmed.',
                      'تعذر تأكيد تسجيل الخروج.')),
            ),
        ],
      ),
    );
  }
}
