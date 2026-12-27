import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/locale_provider.dart';
import 'package:ridex/app/theme/appearance_theme_mode_provider.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/admin_console_provider.dart';
import 'package:ridex/core/providers/session_providers.dart';

import 'package:ridex/features/admin_console/admin_console_widgets.dart';
import 'package:ridex/features/admin_directory/admin_heritage_shell.dart';
import 'package:ridex/features/admin_directory/admin_heritage_icon.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

Future<bool> _confirm(
  BuildContext context,
  String title,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(acText(dialog, 'Cancel', 'إلغاء')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(action),
          ),
        ],
      ),
    ) ==
    true;

Future<void> _signOut(
  BuildContext context,
  WidgetRef ref, {
  ValueChanged<bool>? onBusyChanged,
}) async {
  final session = ref.read(sessionControllerProvider);
  if (!await _confirm(
    context,
    acText(context, 'Sign out?', 'تسجيل الخروج؟'),
    acText(context, 'Sign out', 'تسجيل الخروج'),
  )) {
    return;
  }
  if (!context.mounted ||
      !identical(ref.read(sessionControllerProvider), session)) {
    return;
  }
  onBusyChanged?.call(true);
  try {
    await ref.read(sessionControllerProvider.notifier).signOut();
  } on Object {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            acText(
              context,
              'Sign-out could not be confirmed.',
              'تعذر تأكيد تسجيل الخروج.',
            ),
          ),
        ),
      );
    }
  } finally {
    if (context.mounted) onBusyChanged?.call(false);
  }
}

class AdminAccountScreen extends ConsumerStatefulWidget {
  const AdminAccountScreen({super.key});
  @override
  ConsumerState<AdminAccountScreen> createState() => _AdminAccountScreenState();
}

class _AdminAccountScreenState extends ConsumerState<AdminAccountScreen> {
  bool _busy = false;

  Future<void> _editName() async {
    final session = ref.read(sessionControllerProvider);
    final gateway = ref.read(adminConsoleGatewayProvider);
    final user = session.user;
    if (_busy || gateway == null || !gateway.isCurrent || user == null) return;
    var value = user.name;
    final chosen = await showDialog<String>(
      context: context,
      builder: (dialog) {
        var popped = false;
        void finish([String? result]) {
          if (popped) return;
          popped = true;
          Navigator.pop(dialog, result);
        }

        return StatefulBuilder(
          builder: (dialog, setDialogState) {
            final isValid = value.trim().length >= 2;
            return AlertDialog(
              title: Text(
                  acText(dialog, 'Edit display name', 'تعديل الاسم المعروض')),
              content: SingleChildScrollView(
                child: TextFormField(
                  initialValue: value,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  maxLength: 80,
                  onChanged: (s) => setDialogState(() => value = s),
                  onFieldSubmitted: (_) {
                    if (isValid) finish(value.trim());
                  },
                  decoration: InputDecoration(
                    labelText: acText(dialog, 'Display name', 'الاسم المعروض'),
                    errorText: isValid
                        ? null
                        : acText(
                            dialog,
                            'Enter at least 2 characters',
                            'أدخل حرفين على الأقل',
                          ),
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => finish(),
                  child: Text(acText(dialog, 'Cancel', 'إلغاء')),
                ),
                FilledButton(
                  onPressed: isValid ? () => finish(value.trim()) : null,
                  child: Text(acText(dialog, 'Save', 'حفظ')),
                ),
              ],
            );
          },
        );
      },
    );
    if (!mounted ||
        chosen == null ||
        !gateway.isCurrent ||
        !identical(ref.read(sessionControllerProvider), session)) {
      return;
    }
    if (chosen == user.name.trim()) return;
    setState(() => _busy = true);
    try {
      await gateway.updateName(user.name, chosen);
      if (!mounted || !gateway.isCurrent) return;
      await ref.read(sessionControllerProvider.notifier).refreshSession();
      if (mounted && gateway.isCurrent) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              acText(
                context,
                'Display name updated.',
                'تم تحديث الاسم المعروض.',
              ),
            ),
          ),
        );
      }
    } on Object catch (e) {
      if (mounted && gateway.isCurrent) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(acFailure(context, e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _password() async {
    final session = ref.read(sessionControllerProvider);
    final user = session.user;
    final gateway = ref.read(adminConsoleGatewayProvider);
    if (_busy ||
        gateway == null ||
        !gateway.isCurrent ||
        user == null ||
        user.role != RideRole.admin ||
        user.isBlocked) {
      return;
    }
    if (!await _confirm(
      context,
      acText(
        context,
        'Send a password reset link to your email?',
        'إرسال رابط إعادة تعيين كلمة المرور إلى بريدك؟',
      ),
      acText(context, 'Send link', 'إرسال الرابط'),
    )) {
      return;
    }
    if (!mounted ||
        !gateway.isCurrent ||
        !identical(ref.read(sessionControllerProvider), session)) {
      return;
    }
    setState(() => _busy = true);
    try {
      final error = await ref
          .read(sessionControllerProvider.notifier)
          .requestPasswordReset(email: user.email);
      if (mounted && identical(ref.read(sessionControllerProvider), session)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error == null
                  ? acText(
                      context,
                      'Reset link requested.',
                      'تم طلب رابط إعادة التعيين.',
                    )
                  : acText(
                      context,
                      'Could not request a reset link.',
                      'تعذر طلب رابط إعادة التعيين.',
                    ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionControllerProvider);
    final gateway = ref.watch(adminConsoleGatewayProvider);
    final user = session.user;
    final p = HeritageHomePalette.of(context);
    String t(String en, String ar) => acText(context, en, ar);
    if (session.status != SessionStatus.authenticated ||
        session.role != RideRole.admin ||
        user == null ||
        user.isBlocked) {
      return const AdminConsoleUnavailable(back: false, navIndex: 3);
    }
    return AdminHeritagePage(
      back: false,
      navIndex: 3,
      children: [
        Row(
          children: [
            Text(
              'RideX',
              style: TextStyle(
                color: p.ink,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              t('ADMIN', 'مشرف'),
              style: TextStyle(color: p.iris, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        const SizedBox(height: 12),
        AdminPageTitle(
          t('Account', 'الحساب'),
          t('Manage your administrator profile.', 'إدارة ملف المشرف.'),
        ),
        if (_busy)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: LinearProgressIndicator(),
          ),
        AdminConsoleHero(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: p.iris,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const AdminHeritageIcon(
                      'user',
                      color: Colors.white,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.name,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          user.email,
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(fontSize: 13),
                        ),
                        Text(
                          t('Administrator', 'مشرف'),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const Divider(color: Color(0x33ffffff), height: 24),
              Row(
                children: [
                  Expanded(
                    child: Text(t('Account information', 'معلومات الحساب')),
                  ),
                  TextButton(
                    onPressed:
                        !_busy && gateway?.isCurrent == true ? _editName : null,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          t('Edit profile', 'تعديل الملف'),
                          style: const TextStyle(color: Colors.white),
                        ),
                        Icon(
                          Localizations.localeOf(context).languageCode == 'ar'
                              ? Icons.chevron_left_rounded
                              : Icons.chevron_right_rounded,
                          size: 16,
                          color: Colors.white,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        AdminConsoleHeading(t('Personal', 'شخصي')),
        AdminConsoleRow(
          t('Personal information', 'المعلومات الشخصية'),
          t('Display name and contact details', 'الاسم ومعلومات التواصل'),
          'user',
          onTap: !_busy && gateway?.isCurrent == true ? _editName : null,
        ),
        AdminConsoleRow(
          t('Security', 'الأمان'),
          t(
            'Request a password reset link',
            'طلب رابط إعادة تعيين كلمة المرور',
          ),
          'security',
          onTap: _busy || gateway?.isCurrent != true ? null : _password,
        ),
        AdminConsoleRow(
          t('App preferences', 'تفضيلات التطبيق'),
          t('Appearance and language', 'المظهر واللغة'),
          'settings',
          onTap: () => context.push('/admin/settings'),
        ),
        AdminConsoleHeading(t('Administration', 'الإدارة')),
        AdminConsoleRow(
          t('Audit log', 'سجل التدقيق'),
          t('Administrative actions and history', 'الإجراءات الإدارية وسجلها'),
          'audit',
          onTap: () => context.push('/admin/audit'),
        ),
        AdminConsoleRow(
          t('Platform information', 'معلومات المنصة'),
          t('RideX Admin console', 'لوحة إدارة RideX'),
          'info',
          onTap: () => showDialog<void>(
            context: context,
            builder: (dialog) => AlertDialog(
              title: Text(
                acText(dialog, 'Platform information', 'معلومات المنصة'),
              ),
              content: const Text('RideX Admin'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: Text(acText(dialog, 'Close', 'إغلاق')),
                ),
              ],
            ),
          ),
        ),
        OutlinedButton(
          onPressed: _busy
              ? null
              : () => _signOut(
                    context,
                    ref,
                    onBusyChanged: (busy) {
                      if (mounted) setState(() => _busy = busy);
                    },
                  ),
          child: Text(t('Sign out', 'تسجيل الخروج')),
        ),
      ],
    );
  }
}

class AdminSettingsScreen extends ConsumerWidget {
  const AdminSettingsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(appearanceThemeModeProvider);
    final locale = ref.watch(appLocaleProvider);
    final p = HeritageHomePalette.of(context);
    String t(String en, String ar) => acText(context, en, ar);
    return AdminHeritagePage(
      backPath: '/admin/account',
      navIndex: 3,
      children: [
        AdminPageTitle(
          t('Settings', 'الإعدادات'),
          t('Personalize your Admin experience.', 'خصص تجربة إدارة RideX.'),
        ),
        AdminConsoleHeading(t('Appearance', 'المظهر')),
        AdminConsoleCard(
          child: Row(
            children: [
              for (final (value, label) in [
                (ThemeMode.light, t('Light', 'فاتح')),
                (ThemeMode.dark, t('Dark', 'داكن')),
                (ThemeMode.system, t('System', 'النظام')),
              ])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Semantics(
                      selected: mode == value,
                      button: true,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(15),
                        onTap: () => ref
                            .read(appearanceThemeModeProvider.notifier)
                            .setThemeMode(value)
                            .catchError((Object _) {
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                t(
                                  'Could not update appearance.',
                                  'تعذر تحديث المظهر.',
                                ),
                              ),
                            ),
                          );
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: 12,
                            horizontal: 5,
                          ),
                          decoration: BoxDecoration(
                            color: mode == value ? p.soft : p.bg,
                            borderRadius: BorderRadius.circular(15),
                            border: Border.all(
                              color: mode == value ? p.iris : p.line,
                            ),
                          ),
                          child: Column(
                            children: [
                              Container(
                                width: 36,
                                height: 44,
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  color: value == ThemeMode.light
                                      ? Colors.white
                                      : const Color(0xff1d1a2e),
                                  gradient: value == ThemeMode.system
                                      ? const LinearGradient(
                                          colors: [
                                            Colors.white,
                                            Color(0xff1d1a2e),
                                          ],
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                        )
                                      : null,
                                  border: Border.all(color: p.line),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      height: 6,
                                      color: p.iris,
                                    ),
                                    const SizedBox(height: 4),
                                    Container(
                                      height: 4,
                                      width: 17,
                                      color: Colors.grey,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 7),
                              Text(
                                label,
                                style: TextStyle(
                                  color: mode == value ? p.iris : p.ink,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        AdminConsoleHeading(t('Language', 'اللغة')),
        AdminConsoleRow(
          t('App language', 'لغة التطبيق'),
          locale.languageCode == 'ar' ? 'العربية' : 'English',
          'settings',
          onTap: () async {
            final selected = await showDialog<Locale>(
              context: context,
              builder: (dialog) => SimpleDialog(
                title: Text(acText(dialog, 'App language', 'لغة التطبيق')),
                children: [
                  for (final (value, label) in [
                    (const Locale('en'), 'English'),
                    (const Locale('ar'), 'العربية'),
                  ])
                    SimpleDialogOption(
                      onPressed: () => Navigator.pop(dialog, value),
                      child: Row(
                        children: [
                          Expanded(child: Text(label)),
                          if (locale.languageCode == value.languageCode)
                            Icon(Icons.check, color: p.iris, size: 18),
                        ],
                      ),
                    ),
                ],
              ),
            );
            if (context.mounted && selected != null) {
              await ref.read(appLocaleProvider.notifier).setLocale(selected);
            }
          },
        ),
        AdminConsoleHeading(t('Notifications', 'الإشعارات')),
        AdminConsoleStateMessage(
          message: t(
            'Admin notification delivery is not available in this version.',
            'إشعارات المشرف غير متاحة في هذا الإصدار.',
          ),
        ),
        AdminConsoleHeading(t('Security & privacy', 'الأمان والخصوصية')),
        AdminConsoleRow(
          t('Account security', 'أمان الحساب'),
          t('Manage password from your account', 'إدارة كلمة المرور من الحساب'),
          'security',
          onTap: () => context.go('/admin/account'),
        ),
      ],
    );
  }
}
