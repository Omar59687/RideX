import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:ridex/core/providers/admin_operations_provider.dart';
import 'package:ridex/features/admin_operations/admin_operations_contract.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

import 'admin_heritage_icon.dart';

String adminText(BuildContext context, String en, String ar) =>
    Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

class AdminHeritageNav extends StatelessWidget {
  const AdminHeritageNav({super.key, required this.index});
  final int index;
  @override
  Widget build(BuildContext context) {
    final p = HeritageHomePalette.of(context);
    final destinations = [
      ('grid', adminText(context, 'Home', 'الرئيسية'), '/admin'),
      (
        'pulse',
        adminText(context, 'Operations', 'العمليات'),
        '/admin/operations',
      ),
      ('users', adminText(context, 'Manage', 'الإدارة'), '/admin/manage'),
      ('user', adminText(context, 'Account', 'الحساب'), '/admin/account'),
    ];
    return Material(
      color: p.surface,
      child: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: p.line)),
          ),
          padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
          child: Row(
            children: [
              for (var i = 0; i < destinations.length; i++)
                Expanded(
                  child: Semantics(
                    selected: index == i,
                    button: true,
                    child: InkWell(
                      onTap: () {
                        if (index != i) context.go(destinations[i].$3);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AdminHeritageIcon(
                              destinations[i].$1,
                              color: index == i ? p.iris : p.secondary,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              destinations[i].$2,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: index == i
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                                color: index == i ? p.iris : p.secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class AdminHeritagePage extends StatelessWidget {
  const AdminHeritagePage({
    super.key,
    required this.children,
    this.back = true,
  });
  final List<Widget> children;
  final bool back;
  @override
  Widget build(BuildContext context) {
    final p = HeritageHomePalette.of(context);
    return Scaffold(
      backgroundColor: p.bg,
      bottomNavigationBar: const AdminHeritageNav(index: 2),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            if (back) ...[
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: IconButton(
                  tooltip: adminText(context, 'Back', 'رجوع'),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 38,
                    height: 38,
                  ),
                  onPressed: () => context.go('/admin/manage'),
                  icon: AdminHeritageIcon('arrow', color: p.ink, mirror: true),
                ),
              ),
              const SizedBox(height: 10),
            ],
            ...children,
          ],
        ),
      ),
    );
  }
}

class AdminPageTitle extends StatelessWidget {
  const AdminPageTitle(this.title, this.subtitle, {super.key});
  final String title, subtitle;
  @override
  Widget build(BuildContext context) {
    final p = HeritageHomePalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: p.ink,
            fontSize: 28,
            height: 1.15,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.84,
          ),
        ),
        const SizedBox(height: 4),
        Text(subtitle, style: TextStyle(color: p.secondary, fontSize: 14.5)),
        const SizedBox(height: 14),
      ],
    );
  }
}

final _manageCountsProvider =
    FutureProvider.autoDispose<Map<AdminCount, int>?>((ref) async {
  final reader = ref.watch(adminOperationsReaderProvider);
  if (reader == null || !reader.isCurrent) return null;
  final snapshot = await reader.read(operations: false);
  return reader.isCurrent ? snapshot.counts : null;
});

class AdminManageScreen extends ConsumerWidget {
  const AdminManageScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = HeritageHomePalette.of(context);
    String t(String en, String ar) => adminText(context, en, ar);
    final counts = ref.watch(_manageCountsProvider);
    final values =
        counts.isLoading || counts.hasError ? null : counts.valueOrNull;
    String detail(String? path) {
      if (path == '/admin/trips') return t('Review trips', 'مراجعة الرحلات');
      if (path == '/admin/finances') return t('Cash activity', 'النشاط النقدي');
      final (key, en, ar) = switch (path) {
        '/admin/riders' => (AdminCount.riders, 'Registered', 'مسجلون'),
        '/admin/drivers' => (AdminCount.approved, 'Approved', 'معتمدون'),
        '/admin/applications' => (AdminCount.pending, 'Pending', 'معلق'),
        _ => (null, '', ''),
      };
      if (key == null) return t('Planned', 'قيد التخطيط');
      final count = values?[key];
      if (count == null) return t('Unavailable', 'غير متاح');
      return '${NumberFormat.decimalPattern(Localizations.localeOf(context).languageCode).format(count)} ${t(en, ar)}';
    }

    final tiles = [
      ('user', t('Riders', 'الركاب'), '/admin/riders'),
      ('car', t('Drivers', 'السائقون'), '/admin/drivers'),
      (
        'fileText',
        t('Driver applications', 'طلبات السائقين'),
        '/admin/applications',
      ),
      ('routeLine', t('Trips', 'الرحلات'), '/admin/trips'),
      ('wallet', t('Finances', 'المالية'), '/admin/finances'),
      ('chat', t('Support requests', 'طلبات الدعم'), null),
      ('pulse', t('Reports & analytics', 'التقارير والتحليلات'), null),
    ];
    return AdminHeritagePage(
      back: false,
      children: [
        AdminPageTitle(
          t('Manage', 'الإدارة'),
          t('Manage RideX operations', 'إدارة عمليات RideX'),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth < 330 ? 1 : 2;
            return Wrap(
              spacing: 11,
              runSpacing: 11,
              children: [
                for (final (icon, label, path) in tiles)
                  SizedBox(
                    width:
                        (constraints.maxWidth - (columns - 1) * 11) / columns,
                    child: Material(
                      color: p.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(color: p.line),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: path == null ? null : () => context.go(path),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: p.soft,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Center(
                                  child: AdminHeritageIcon(icon, color: p.iris),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                label,
                                style: TextStyle(
                                  color: p.ink,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(detail(path),
                                  style: TextStyle(
                                      color: p.secondary, fontSize: 12.5)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class AdminAccountScreen extends ConsumerWidget {
  const AdminAccountScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(sessionControllerProvider);
    final p = HeritageHomePalette.of(context);
    String t(String en, String ar) => adminText(context, en, ar);
    return Scaffold(
      backgroundColor: p.bg,
      bottomNavigationBar: const AdminHeritageNav(index: 3),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            AdminPageTitle(
              t('Account', 'الحساب'),
              t('Administrator account', 'حساب المشرف'),
            ),
            if (state.user case final user?) ...[
              Text(
                user.name,
                style: TextStyle(
                  color: p.ink,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(user.email, style: TextStyle(color: p.secondary)),
              const SizedBox(height: 20),
              OutlinedButton(
                onPressed: () async {
                  try {
                    await ref
                        .read(sessionControllerProvider.notifier)
                        .signOut();
                  } on Object {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            t(
                              'Sign-out could not be confirmed.',
                              'تعذر تأكيد تسجيل الخروج.',
                            ),
                          ),
                        ),
                      );
                    }
                  }
                },
                child: Text(t('Sign out', 'تسجيل الخروج')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
