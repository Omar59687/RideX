import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/app/theme/ridex_theme.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';
import 'package:ridex/core/widgets/ride_x_bottom_navigation.dart';

class DriverProfileScreen extends ConsumerWidget {
  const DriverProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionControllerProvider).user;
    final approval = user?.driverApprovalStatus;
    final approvalLabel = switch (approval) {
      DriverApprovalStatus.approved => 'Approved',
      DriverApprovalStatus.pending => 'Pending review',
      DriverApprovalStatus.rejected => 'Not approved',
      null => 'Unavailable',
    };

    return AppScaffold(
      title: 'Driver profile',
      bottomNavigationBar: const RideXBottomNavigation(
        currentIndex: 2,
        role: RideRole.driver,
      ),
      body: ListView(
        children: [
          const SizedBox(height: AppSpacing.md),
          Container(
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              color: context.rideXTheme.brandedPanel,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(
              children: [
                CircleAvatar(
                  radius: 38,
                  backgroundColor: Colors.white24,
                  child: Icon(
                    Icons.drive_eta_rounded,
                    size: 34,
                    color: context.rideXTheme.brandedPanelForeground,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  user?.name ?? 'Driver profile unavailable',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                        color: context.rideXTheme.brandedPanelForeground,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  user?.email ?? '',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: context.rideXTheme.brandedPanelMuted,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Card(
            child: ListTile(
              leading: const Icon(Icons.verified_user_outlined),
              title: const Text('Driver approval'),
              subtitle: Text(approvalLabel),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.directions_car_outlined),
              title: const Text('Vehicle and application'),
              subtitle: const Text('View verified details in Driver workspace'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.push('/driver/admin'),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Profile editing unavailable'),
              subtitle: const Text(
                'Profile changes are unavailable until an authorized Driver edit service is configured.',
              ),
              enabled: false,
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.star_outline_rounded),
              title: const Text('Trip ratings'),
              subtitle: const Text('View ratings from completed Trips'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.push('/driver/ratings'),
            ),
          ),
          const SizedBox(height: 92),
        ],
      ),
    );
  }
}
