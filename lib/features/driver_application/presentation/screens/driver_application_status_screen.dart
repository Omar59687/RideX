import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
  Timer? _refreshTimer;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _refresh(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_refreshing || !mounted) return;
    _refreshing = true;
    try {
      await ref.read(sessionControllerProvider.notifier).refreshSession();
    } finally {
      _refreshing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionControllerProvider);
    final approvalStatus = session.user?.driverApprovalStatus;

    final (title, subtitle, chipLabel) = switch (approvalStatus) {
      DriverApprovalStatus.approved => (
          'Approved for driver access',
          'Your RideX driver account can access the full driver flow.',
          'Approved'
        ),
      DriverApprovalStatus.rejected => (
          'Application rejected',
          'Your driver account needs review before you can go online.',
          'Rejected'
        ),
      _ => (
          'Application pending review',
          'Your account is waiting for manual approval before driver access is unlocked.',
          'Pending'
        ),
    };

    return AppScaffold(
      title: 'Driver application',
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
              title: const Text('Driver account status'),
              subtitle: Text(subtitle),
            ),
          ),
          TextButton.icon(
            onPressed: _refreshing ? null : _refresh,
            icon: const Icon(Icons.refresh),
            label: const Text('Refresh application status'),
          ),
          const SizedBox(height: AppSpacing.md),
          if (approvalStatus == DriverApprovalStatus.approved)
            AppButton(
              label: 'Back to driver home',
              onPressed: () => Navigator.of(context).pop(),
            ),
          if (approvalStatus != DriverApprovalStatus.approved)
            AppButton(
              label: 'Sign out',
              variant: AppButtonVariant.secondary,
              onPressed: () =>
                  ref.read(sessionControllerProvider.notifier).signOut(),
            ),
        ],
      ),
    );
  }
}
