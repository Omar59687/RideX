import 'package:intl/intl.dart';
import 'package:ridex/core/services/supabase/rider_avatar_repository.dart';
import 'package:ridex/core/services/supabase/rider_completed_ride_count.dart';
import 'package:ridex/features/profile/presentation/widgets/rider_avatar_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/app_error_view.dart';
import 'package:ridex/core/widgets/app_loading.dart';
import 'package:ridex/core/widgets/ride_x_bottom_navigation.dart';
import 'package:ridex/features/p9_backend/p9_integration_providers.dart';
import 'package:ridex/features/p9_rider/rider_profile_help_contract.dart';
import 'package:ridex/features/profile/presentation/widgets/heritage_account_icons.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_saved_place_icons.dart';

/// Approved RideX Heritage Rider Account — Option B (Iris Hero Card).
///
/// Consumes [currentProfileProvider], [riderTripHistoryControllerProvider], and
/// [p9RiderProfileRepositoryProvider]. Never fabricates completed-ride counts,
/// phone numbers, or account statistics.
class RiderProfileScreen extends ConsumerStatefulWidget {
  const RiderProfileScreen({super.key});

  @override
  ConsumerState<RiderProfileScreen> createState() => _RiderProfileScreenState();
}

class _RiderProfileScreenState extends ConsumerState<RiderProfileScreen> {
  var _isSigningOut = false;
  Future<void> _confirmAndSignOut() async {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: palette.surface,
        title: Text(
          isArabic ? 'تسجيل الخروج؟' : 'Sign out?',
          style: TextStyle(color: palette.ink, fontWeight: FontWeight.w800),
        ),
        content: Text(
          isArabic
              ? 'ستحتاج إلى تسجيل الدخول مرة أخرى لطلب الرحلات والوصول إلى حسابك.'
              : 'You will need to sign in again to book rides and access your account.',
          style: TextStyle(color: palette.secondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(isArabic ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            key: const ValueKey('profile-confirm-sign-out'),
            style: FilledButton.styleFrom(
              backgroundColor: palette.coral,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(isArabic ? 'تسجيل الخروج' : 'Sign out'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isSigningOut = true);
    try {
      await ref.read(sessionControllerProvider.notifier).signOut();
      if (mounted) context.go('/sign-in');
    } catch (_) {
      if (!mounted) return;
      setState(() => _isSigningOut = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic
                ? 'تعذر إكمال تسجيل الخروج. يرجى المحاولة مرة أخرى.'
                : 'Sign out could not be completed. Try again.',
          ),
        ),
      );
    }
  }

  Future<void> _openEditProfileSheet(AppUser user) async {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final p9Repo = ref.read(p9RiderProfileRepositoryProvider);
    final nameController = TextEditingController(text: user.name);
    String? errorText;
    var saving = false;
    ModalRoute<dynamic>? sheetRoute;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      backgroundColor: palette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        sheetRoute = ModalRoute.of(sheetContext);
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            Future<void> submit() async {
              final trimmed = nameController.text.trim();
              if (trimmed.length < 2 || trimmed.length > 80) {
                setSheetState(() {
                  errorText = isArabic
                      ? 'يجب أن يكون الاسم بين 2 و 80 حرفاً.'
                      : 'Name must be between 2 and 80 characters.';
                });
                return;
              }
              if (p9Repo == null) {
                setSheetState(() {
                  errorText = isArabic
                      ? 'تحديث الملف الشخصي يتطلب جلسة موثّقة نشطة.'
                      : 'Updating your profile requires an active authenticated session.';
                });
                return;
              }

              setSheetState(() {
                saving = true;
                errorText = null;
              });

              final result = await p9Repo.editProfile(
                user.id,
                RiderProfileEdit(name: trimmed),
              );

              if (!sheetContext.mounted) return;

              if (result is RiderSuccess<AppUser>) {
                ref.invalidate(currentProfileProvider);
                await ref
                    .read(sessionControllerProvider.notifier)
                    .refreshSession();
                if (!sheetContext.mounted) return;
                Navigator.of(sheetContext).pop();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        isArabic
                            ? 'تم تحديث اسم الملف الشخصي.'
                            : 'Profile name updated.',
                      ),
                    ),
                  );
                }
              } else if (result is RiderFailure<AppUser>) {
                setSheetState(() {
                  saving = false;
                  errorText = _profileEditFailureMessage(
                    result.reason,
                    isArabic: isArabic,
                  );
                });
              } else {
                setSheetState(() {
                  saving = false;
                  errorText = isArabic
                      ? 'تعذر حفظ التغييرات. يرجى المحاولة مرة أخرى.'
                      : 'Unable to save profile changes. Please try again.';
                });
              }
            }

            return SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  14,
                  20,
                  MediaQuery.viewInsetsOf(sheetContext).bottom + 24,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: palette.line,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        isArabic ? 'المعلومات الشخصية' : 'Personal information',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: palette.ink,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        isArabic
                            ? 'يمكنك تعديل اسمك الظاهر. البريد الإلكتروني مرتبط بهوية حسابك.'
                            : 'Update your display name. Email is bound to your authentication identity.',
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.4,
                          color: palette.secondary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        key: const ValueKey('account-edit-name-field'),
                        controller: nameController,
                        enabled: !saving,
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          labelText: isArabic ? 'الاسم الكامل' : 'Full name',
                          filled: true,
                          fillColor: palette.bg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: palette.line),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        enabled: false,
                        initialValue: user.email,
                        decoration: InputDecoration(
                          labelText: isArabic
                              ? 'البريد الإلكتروني (للقراءة فقط)'
                              : 'Email (read-only)',
                          filled: true,
                          fillColor: palette.soft,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: palette.line),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      RiderAvatarEditor(
                        key: ValueKey(user.id),
                        owner: user.id,
                        isArabic: isArabic,
                        hasLegacyPhoto: user.avatarUrl != null,
                      ),
                      if (errorText != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          errorText!,
                          key: const ValueKey('account-edit-error'),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: palette.coral,
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      FilledButton(
                        key: const ValueKey('account-edit-save-button'),
                        onPressed: saving ? null : submit,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(double.infinity, 52),
                          backgroundColor: const Color(0xFF625BF6),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: saving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(
                                isArabic ? 'حفظ التغييرات' : 'Save changes',
                                style: const TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
    await sheetRoute?.completed;
    nameController.dispose();
  }

  String _profileEditFailureMessage(
    RiderFeatureFailure reason, {
    required bool isArabic,
  }) =>
      switch (reason) {
        RiderFeatureFailure.expired => isArabic
            ? 'انتهت صلاحية جلستك. يرجى تسجيل الدخول مرة أخرى والمحاولة.'
            : 'Your session has expired. Please sign in again and retry.',
        RiderFeatureFailure.unauthorized => isArabic
            ? 'ليس لديك صلاحية لتعديل هذا الملف الشخصي.'
            : 'You do not have permission to update this profile.',
        RiderFeatureFailure.validation => isArabic
            ? 'يرجى إدخال اسم صالح بين 2 و 80 حرفاً.'
            : 'Please enter a valid name between 2 and 80 characters.',
        RiderFeatureFailure.duplicate => isArabic
            ? 'تم تسجيل هذا التحديث مسبقاً. يرجى المحاولة مرة أخرى.'
            : 'This update conflicted with an existing change. Please try again.',
        RiderFeatureFailure.unavailable => isArabic
            ? 'خدمة الملف الشخصي غير متاحة حالياً. يرجى المحاولة لاحقاً.'
            : 'Profile service is currently unavailable. Please try again later.',
      };

  void _showBecomeDriverSheet(AppUser user) {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      backgroundColor: palette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.line,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                isArabic ? 'كن سائقاً مع RideX' : 'Become a RideX driver',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                isArabic
                    ? 'التقديم للقيادة غير متاح حالياً. ستتمكن من التقديم بحسابك الحالي (${user.email}) مع الاحتفاظ بوصول الراكب أثناء المراجعة. تفعيل تقديم طلبات السائقين والوثائق يتم ضمن مرحلة ربط الأدوار القادمة.'
                    : 'Driver applications are not open yet. When available, they will prefill your account (${user.email}) and preserve Rider access during review. Driver document submission and admin promotion are scheduled for the cross-role backend phase.',
                style: TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: palette.secondary,
                ),
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: () => Navigator.of(sheetContext).pop(),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(double.infinity, 50),
                  backgroundColor: const Color(0xFF625BF6),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: Text(
                  isArabic ? 'حسناً' : 'Got it',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final profile = ref.watch(currentProfileProvider);

    final count = ref.watch(riderCompletedRideCountProvider);
    final completedRidesCount =
        count.isLoading || count.hasError ? null : count.valueOrNull;

    return Scaffold(
      backgroundColor: palette.bg,
      bottomNavigationBar: const RideXBottomNavigation(currentIndex: 3),
      body: profile.when(
        loading: () => SafeArea(
          child: AppLoading(
            key: const Key('profile-loading'),
            label: isArabic
                ? 'جارٍ تحميل ملفك الشخصي...'
                : 'Loading your profile...',
          ),
        ),
        error: (_, __) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: AppErrorView(
              title: isArabic
                  ? 'تعذر تحميل الملف الشخصي'
                  : 'Profile could not be loaded',
              message: isArabic
                  ? 'تحقق من اتصالك وحاول مرة أخرى.'
                  : 'Check your connection and try again.',
              onRetry: () => ref.invalidate(currentProfileProvider),
            ),
          ),
        ),
        data: (user) => SafeArea(
          bottom: false,
          child: ListView(
            key: const Key('profile-content'),
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
            children: [
              Text(
                isArabic ? 'الحساب' : 'Account',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: isArabic ? 0 : -0.7,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: 16),

              // Approved Option B Iris Profile Hero Card
              _HeritageAccountHeroCard(
                user: user,
                completedRidesCount: completedRidesCount,
                isArabic: isArabic,
                onEditTap: () => _openEditProfileSheet(user),
              ),
              const SizedBox(height: 22),

              Text(
                isArabic ? 'حسابك' : 'Your account',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: 8),

              _HeritageAccountRow(
                key: const ValueKey('profile-open-personal-information'),
                icon: HeritageAccountIcon.user(size: 19, color: palette.iris),
                title: isArabic ? 'المعلومات الشخصية' : 'Personal information',
                palette: palette,
                onTap: () => _openEditProfileSheet(user),
              ),
              _HeritageAccountRow(
                key: const ValueKey('profile-open-payment-methods'),
                icon: HeritageAccountIcon.card(size: 19, color: palette.iris),
                title: isArabic ? 'طرق الدفع' : 'Payment methods',
                trailingLabel: isArabic ? 'نقداً فقط' : 'Cash only',
                palette: palette,
                enabled: false,
                onTap: null,
              ),
              _HeritageAccountRow(
                key: const ValueKey('profile-open-settings'),
                icon:
                    HeritageAccountIcon.settings(size: 19, color: palette.iris),
                title: isArabic ? 'الإعدادات' : 'Settings',
                palette: palette,
                onTap: () => context.push('/settings'),
              ),
              _HeritageAccountRow(
                key: const ValueKey('profile-open-help-support'),
                icon: HeritageAccountIcon.headphones(
                    size: 19, color: palette.iris),
                title: isArabic ? 'المساعدة والدعم' : 'Help & support',
                palette: palette,
                onTap: () => context.push('/rider/profile-help'),
              ),
              _HeritageAccountRow(
                key: const ValueKey('profile-open-become-driver'),
                icon: HeritageBatch6Icon.car(size: 19, color: palette.iris),
                title: isArabic ? 'كن سائقاً' : 'Become a driver',
                palette: palette,
                onTap: () => _showBecomeDriverSheet(user),
              ),
              _HeritageAccountRow(
                key: const ValueKey('profile-open-about'),
                icon: HeritageAccountIcon.info(size: 19, color: palette.iris),
                title: isArabic ? 'عن RideX' : 'About RideX',
                palette: palette,
                showDivider: false,
                onTap: () => showAboutDialog(
                  context: context,
                  applicationName: 'RideX',
                  applicationVersion: '1.0',
                ),
              ),

              const SizedBox(height: 12),
              Divider(height: 1, color: palette.line),
              const SizedBox(height: 6),

              // Sign out row (Coral)
              InkWell(
                key: const Key('profile-sign-out'),
                borderRadius: BorderRadius.circular(12),
                onTap: _isSigningOut ? null : _confirmAndSignOut,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Row(
                    children: [
                      if (_isSigningOut)
                        SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: palette.coral,
                          ),
                        )
                      else
                        HeritageAccountIcon.logout(
                          size: 20,
                          color: palette.coral,
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          isArabic ? 'تسجيل الخروج' : 'Sign out',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: palette.coral,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 14),
              Text(
                isArabic ? 'RideX · الإصدار 1.0' : 'RideX · Version 1.0',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: palette.secondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeritageAccountHeroCard extends ConsumerWidget {
  const _HeritageAccountHeroCard({
    required this.user,
    required this.completedRidesCount,
    required this.isArabic,
    required this.onEditTap,
  });

  final AppUser user;
  final int? completedRidesCount;
  final bool isArabic;
  final VoidCallback onEditTap;

  String _initials(String name) {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'RX';
    if (parts.length == 1) {
      return parts.first
          .substring(0, parts.first.length >= 2 ? 2 : 1)
          .toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Widget _avatar(String? url, Color color) {
    final fallback = Text(_initials(user.name),
        style: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w800,
          color: color,
        ));
    return url == null || url.isEmpty
        ? fallback
        : RiderAvatarImage(
            key: ValueKey((user.id, url)),
            url: url,
            fallback: fallback,
          );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = ref.watch(riderAvatarPathProvider);
    final signed = ref.watch(riderAvatarUrlProvider);
    final activeOwner =
        ref.watch(sessionControllerProvider.select((s) => s.user?.id));
    final url = path.isLoading || path.hasError || activeOwner != user.id
        ? null
        : signed.valueOrNull;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final createdAt = user.createdAt;
    final locale = Localizations.localeOf(context).languageCode;
    final memberSince = createdAt == null
        ? '—'
        : DateFormat.yMMM(locale).format(createdAt.toLocal());
    const avatarBg = Colors.white;
    const avatarText = Color(0xFF625BF6);

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      decoration: BoxDecoration(
        color: const Color(0xFF625BF6),
        borderRadius: BorderRadius.circular(22),
        boxShadow: isDark
            ? const []
            : const [
                BoxShadow(
                  color: Color(0x26625BF6),
                  blurRadius: 20,
                  offset: Offset(0, 8),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Avatar with approved initials fallback
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  color: avatarBg,
                  shape: BoxShape.circle,
                ),
                clipBehavior: Clip.antiAlias,
                alignment: Alignment.center,
                child: _avatar(url, avatarText),
              ),
              // Pencil edit button
              Material(
                color: Colors.white.withValues(alpha: 0.14),
                shape: const CircleBorder(),
                child: IconButton(
                  key: const Key('profile-edit'),
                  tooltip: isArabic
                      ? 'تعديل الملف الشخصي'
                      : 'Edit personal information',
                  onPressed: onEditTap,
                  icon: HeritageAccountIcon.pencil(
                    size: 18,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            user.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              height: 1.2,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            user.email,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: Colors.white.withValues(alpha: 0.85),
            ),
          ),
          const SizedBox(height: 16),
          Divider(height: 1, color: Colors.white.withValues(alpha: 0.18)),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isArabic ? 'الرحلات المكتملة' : 'Completed rides',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Colors.white.withValues(alpha: 0.8),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      completedRidesCount != null
                          ? '$completedRidesCount'
                          : '—',
                      key: const ValueKey('account-completed-rides-value'),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isArabic ? 'عضو منذ' : 'Member since',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Colors.white.withValues(alpha: 0.8),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      memberSince,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeritageAccountRow extends StatelessWidget {
  const _HeritageAccountRow({
    super.key,
    required this.icon,
    required this.title,
    required this.palette,
    required this.onTap,
    this.trailingLabel,
    this.enabled = true,
    this.showDivider = true,
  });

  final Widget icon;
  final String title;
  final HeritageHomePalette palette;
  final VoidCallback? onTap;
  final String? trailingLabel;
  final bool enabled;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Opacity(
          opacity: enabled ? 1.0 : 0.62,
          child: InkWell(
            onTap: enabled ? onTap : null,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 13),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: palette.chipBg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: icon,
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: palette.ink,
                      ),
                    ),
                  ),
                  if (trailingLabel != null) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        trailingLabel!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: palette.secondary,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 6),
                  HeritageAccountIcon.chevron(
                    size: 16,
                    color: palette.secondary.withValues(alpha: 0.7),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (showDivider) Divider(height: 1, color: palette.line),
      ],
    );
  }
}
