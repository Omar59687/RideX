import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:ridex/features/admin_console/admin_console_contract.dart';
import 'package:ridex/features/admin_directory/admin_heritage_shell.dart';
import 'package:ridex/features/admin_directory/admin_heritage_icon.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

String acText(BuildContext c, String en, String ar) => adminText(c, en, ar);
String acNumber(BuildContext c, num value) => NumberFormat.decimalPattern(
      Localizations.localeOf(c).languageCode,
    ).format(value);
String acDate(BuildContext c, DateTime utc) => DateFormat(
      'd MMM y, HH:mm',
      Localizations.localeOf(c).languageCode,
    ).format(utc.toUtc().add(const Duration(hours: 3)));
String acShortId(String id) => id.length > 8 ? id.substring(0, 8) : id;

String acFailure(BuildContext c, Object error) {
  final f = error is AdminConsoleException
      ? error.failure
      : AdminConsoleFailure.unavailable;
  return switch (f) {
    AdminConsoleFailure.denied || AdminConsoleFailure.expired => acText(
        c,
        'Your Admin session is no longer authorized.',
        'لم تعد جلسة المشرف مخولة.',
      ),
    AdminConsoleFailure.conflict => acText(
        c,
        'This record changed. Refresh before trying again.',
        'تغير السجل. حدّثه قبل المحاولة مجدداً.',
      ),
    AdminConsoleFailure.invalid => acText(
        c,
        'Check the entered information.',
        'تحقق من المعلومات المدخلة.',
      ),
    AdminConsoleFailure.unavailable => acText(
        c,
        'Unable to confirm the result. Refresh before retrying.',
        'تعذر تأكيد النتيجة. حدّث البيانات قبل إعادة المحاولة.',
      ),
  };
}

class AdminConsoleCard extends StatelessWidget {
  const AdminConsoleCard({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final p = HeritageHomePalette.of(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: p.line),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: p.surface,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: child,
          ),
        ),
      ),
    );
  }
}

class AdminConsoleHero extends StatelessWidget {
  const AdminConsoleHero({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final p = HeritageHomePalette.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.dark
            ? const Color(0xff252142)
            : const Color(0xff242233),
        borderRadius: BorderRadius.circular(22),
        border: Theme.of(context).brightness == Brightness.dark
            ? Border.all(color: p.line)
            : null,
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Color(0xfff8f5f0), fontSize: 14),
        child: child,
      ),
    );
  }
}

class AdminConsoleHeading extends StatelessWidget {
  const AdminConsoleHeading(this.title, {super.key});
  final String title;
  @override
  Widget build(BuildContext context) {
    final p = HeritageHomePalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 10),
      child: Text(
        title,
        style: TextStyle(
          color: p.ink,
          fontWeight: FontWeight.w700,
          fontSize: 16,
        ),
      ),
    );
  }
}

class AdminConsoleStateMessage extends StatelessWidget {
  const AdminConsoleStateMessage({
    super.key,
    required this.message,
    this.retry,
  });
  final String message;
  final VoidCallback? retry;
  @override
  Widget build(BuildContext context) => AdminConsoleCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message),
            if (retry != null)
              TextButton(
                onPressed: retry,
                child: Text(acText(context, 'Refresh', 'تحديث')),
              ),
          ],
        ),
      );
}

class AdminConsoleRow extends StatelessWidget {
  const AdminConsoleRow(
    this.title,
    this.subtitle,
    this.icon, {
    super.key,
    this.onTap,
  });
  final String title, subtitle;
  final String icon;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final p = HeritageHomePalette.of(context);
    return AdminConsoleCard(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: p.soft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Center(child: _icon(p.iris)),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: p.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(color: p.secondary, fontSize: 12.5),
                ),
              ],
            ),
          ),
          if (onTap != null)
            Icon(
              Directionality.of(context) == ui.TextDirection.rtl
                  ? Icons.chevron_left
                  : Icons.chevron_right,
              color: p.secondary,
            ),
        ],
      ),
    );
  }

  Widget _icon(Color color) => AdminHeritageIcon(
        switch (icon) {
          'user' => 'user',
          'security' => 'shieldCheck',
          'settings' => 'target',
          'audit' => 'fileText',
          'info' => 'info',
          _ => 'grid',
        },
        color: color,
        size: 22,
      );
}

class AdminConsoleUnavailable extends StatelessWidget {
  const AdminConsoleUnavailable({
    super.key,
    this.back = true,
    this.backPath = '/admin/manage',
    this.navIndex = 2,
  });
  final bool back;
  final String backPath;
  final int navIndex;
  @override
  Widget build(BuildContext context) => AdminHeritagePage(
        back: back,
        backPath: backPath,
        navIndex: navIndex,
        children: [
          AdminConsoleStateMessage(
            message: acText(
              context,
              'An authorized Admin connection is required.',
              'يلزم اتصال بجلسة مشرف مخولة.',
            ),
          ),
        ],
      );
}
