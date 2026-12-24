import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/driver_finance/driver_finance_widgets.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

class DriverAccountPage extends StatelessWidget {
  const DriverAccountPage(
      {super.key,
      required this.title,
      required this.children,
      this.backPath,
      this.accountTab = false});
  final String title;
  final List<Widget> children;
  final String? backPath;
  final bool accountTab;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    return Scaffold(
      backgroundColor: palette.bg,
      appBar: AppBar(
        title: Text(title),
        automaticallyImplyLeading: false,
        leading: backPath == null
            ? null
            : BackButton(
                onPressed: () =>
                    context.canPop() ? context.pop() : context.go(backPath!),
              ),
      ),
      bottomNavigationBar:
          accountTab ? const DriverFinanceNavigation(index: 3) : null,
      body: SafeArea(
        child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: children),
      ),
    );
  }
}

class DriverAccountRow extends StatelessWidget {
  const DriverAccountRow(this.title, this.icon,
      {super.key, this.subtitle, this.onTap});
  final String title;
  final IconData icon;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
          backgroundColor: palette.chipBg,
          foregroundColor: palette.iris,
          child: Icon(icon, size: 20)),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: onTap == null
          ? null
          : Icon(Directionality.of(context) == TextDirection.rtl
              ? Icons.chevron_left
              : Icons.chevron_right),
      onTap: onTap,
    );
  }
}

Future<void> confirmDriverSignOut(BuildContext context, WidgetRef ref) async {
  final owner = ref.read(sessionControllerProvider);
  var popped = false;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(driverText(dialog, 'Sign out?', 'تسجيل الخروج؟')),
      actions: [
        TextButton(
            onPressed: () {
              if (popped) return;
              popped = true;
              Navigator.pop(dialog, false);
            },
            child: Text(driverText(dialog, 'Cancel', 'إلغاء'))),
        FilledButton(
            onPressed: () {
              if (popped) return;
              popped = true;
              Navigator.pop(dialog, true);
            },
            child: Text(driverText(dialog, 'Sign out', 'تسجيل الخروج'))),
      ],
    ),
  );
  if (!context.mounted ||
      confirmed != true ||
      !identical(ref.read(sessionControllerProvider), owner)) {
    return;
  }
  try {
    await ref.read(sessionControllerProvider.notifier).signOut();
    // The production router reacts to the current authentication state.
  } on Object {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
      driverText(context, 'Sign out could not be confirmed.',
          'تعذر تأكيد تسجيل الخروج.'),
    )));
  }
}
