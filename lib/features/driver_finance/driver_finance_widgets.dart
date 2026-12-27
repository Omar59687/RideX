import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

String driverText(BuildContext context, String en, String ar) =>
    Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

String driverCashLabel(BuildContext context, int fils) {
  // Retain all canonical fils while displaying the common two-digit form.
  final locale = Localizations.localeOf(context).languageCode;
  final format = NumberFormat.decimalPattern(locale)
    ..minimumFractionDigits = 2
    ..maximumFractionDigits = 3;
  return '${format.format(fils / 1000)} ${driverText(context, 'JOD', 'د.أ')}';
}

String driverTripStatus(
        BuildContext context, DriverTripLifecycleStatus status) =>
    switch (status) {
      DriverTripLifecycleStatus.completed =>
        driverText(context, 'Completed', 'مكتملة'),
      DriverTripLifecycleStatus.cancelledByRider ||
      DriverTripLifecycleStatus.cancelledByDriver ||
      DriverTripLifecycleStatus.cancelledByAdmin =>
        driverText(context, 'Cancelled', 'ملغاة'),
      DriverTripLifecycleStatus.failed => driverText(context, 'Failed', 'فشلت'),
      DriverTripLifecycleStatus.accepted =>
        driverText(context, 'Accepted', 'مقبولة'),
      DriverTripLifecycleStatus.driverArriving =>
        driverText(context, 'Driver arriving', 'السائق في الطريق'),
      DriverTripLifecycleStatus.driverArrived =>
        driverText(context, 'Driver arrived', 'وصل السائق'),
      DriverTripLifecycleStatus.inProgress =>
        driverText(context, 'In progress', 'جارية'),
    };

class DriverFinanceNavigation extends StatelessWidget {
  const DriverFinanceNavigation({required this.index, super.key});
  final int index;

  static const _routes = [
    '/driver/home',
    '/driver/earnings',
    '/history',
    '/driver/profile',
  ];

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border(top: BorderSide(color: palette.line)),
      ),
      child: NavigationBar(
        backgroundColor: palette.surface,
        selectedIndex: index,
        onDestinationSelected: (selected) {
          if (selected == index) return;
          context.go(_routes[selected]);
        },
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home, color: palette.iris),
            label: driverText(context, 'Home', 'الرئيسية'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.account_balance_wallet_outlined),
            selectedIcon:
                Icon(Icons.account_balance_wallet, color: palette.iris),
            label: driverText(context, 'Earnings', 'الأرباح'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.history),
            selectedIcon: Icon(Icons.history, color: palette.iris),
            label: driverText(context, 'Activity', 'النشاط'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person, color: palette.iris),
            label: driverText(context, 'Account', 'الحساب'),
          ),
        ],
      ),
    );
  }
}

class DriverFinanceCard extends StatelessWidget {
  const DriverFinanceCard({required this.child, this.onTap, super.key});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: palette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: palette.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(14), child: child),
        ),
      ),
    );
  }
}
