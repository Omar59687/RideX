import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/supabase/password_recovery_service.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_text_field.dart';
import 'package:ridex/features/auth/presentation/widgets/auth_shell.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

/// Password recovery landing & set-new-password screen (`/reset-password`).
///
/// Reached strictly with a verified [VerifiedPasswordRecoveryContext] from
/// `AuthChangeEvent.passwordRecovery`. Never updates a replacement session,
/// never fabricates success, and terminates the recovery session before
/// returning to `/sign-in`.
class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key});

  @override
  ConsumerState<ResetPasswordScreen> createState() =>
      _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _submitting = false;
  String? _errorText;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() => _errorText = null);
    if (!_formKey.currentState!.validate()) return;

    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final expectedContext = ref
        .read(passwordRecoveryAuthorityProvider.notifier)
        .activeValidContext();
    if (expectedContext == null) {
      setState(() {
        _errorText = isArabic
            ? 'جلسة استعادة كلمة المرور غير صالحة أو منتهية الصلاحية. اطلب رابطاً جديداً.'
            : 'Your password recovery session is missing or expired. Request a new reset link.';
      });
      return;
    }

    setState(() => _submitting = true);
    final result =
        await ref.read(passwordRecoveryUpdaterProvider).updatePassword(
              _passwordController.text,
              expectedContext: expectedContext,
            );
    if (!mounted) return;
    final authority = ref.read(passwordRecoveryAuthorityProvider);
    if (result is! PasswordRecoveryUpdateSuccess &&
        authority != null &&
        !identical(authority, expectedContext)) {
      setState(() => _submitting = false);
      return;
    }

    switch (result) {
      case PasswordRecoveryUpdateSuccess():
        setState(() => _submitting = false);
        if (authority != null && !identical(authority, expectedContext)) {
          return;
        }
        final session = ref.read(sessionControllerProvider);
        if (session.status == SessionStatus.authenticated &&
            session.user?.id != expectedContext.userId) {
          return;
        }
        if (identical(authority, expectedContext)) {
          ref.read(passwordRecoveryAuthorityProvider.notifier).invalidate();
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isArabic
                  ? 'تم تحديث كلمة المرور بنجاح. يمكنك الآن تسجيل الدخول.'
                  : 'Your password has been updated. You can now sign in.',
            ),
          ),
        );
        context.go('/sign-in');
      case PasswordRecoverySessionInvalid():
        if (identical(authority, expectedContext)) {
          ref.read(passwordRecoveryAuthorityProvider.notifier).invalidate();
        }
        setState(() {
          _submitting = false;
          _errorText = isArabic
              ? 'جلسة استعادة كلمة المرور غير صالحة أو منتهية الصلاحية. اطلب رابطاً جديداً.'
              : 'Your password recovery session is invalid or expired. Request a new reset link.';
        });
      case PasswordRecoveryUpdateFailed(:final message):
        setState(() {
          _submitting = false;
          _errorText = message ??
              (isArabic
                  ? 'تعذر تحديث كلمة المرور. يرجى المحاولة مرة أخرى.'
                  : 'Unable to update your password right now. Please try again.');
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final palette = HeritageHomePalette.of(context);
    final activeContext = ref.watch(passwordRecoveryAuthorityProvider);
    final hasValidContext = activeContext != null &&
        ref
                .read(passwordRecoveryAuthorityProvider.notifier)
                .activeValidContext() !=
            null;

    return AuthShell(
      title: isArabic ? 'تعيين كلمة مرور جديدة' : 'Set a new password',
      subtitle: isArabic
          ? 'أدخل كلمة مرور قوية لحساب RideX الخاص بك.'
          : 'Enter a strong new password for your RideX account.',
      child: !hasValidContext
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isArabic
                      ? 'جلسة استعادة كلمة المرور غير صالحة أو منتهية الصلاحية. اطلب رابطاً جديداً.'
                      : 'Your password recovery session is missing or expired. Request a new reset link.',
                  key: const ValueKey('reset-password-error'),
                  style: TextStyle(
                    color: palette.coral,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                AppButton(
                  key: const ValueKey('reset-password-back-signin'),
                  label: isArabic ? 'العودة لتسجيل الدخول' : 'Back to sign in',
                  onPressed: () => context.go('/sign-in'),
                ),
              ],
            )
          : Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppTextField(
                    key: const ValueKey('reset-password-field'),
                    controller: _passwordController,
                    label: isArabic ? 'كلمة المرور الجديدة' : 'New password',
                    obscureText: true,
                    validator: (value) {
                      if (value == null || value.length < 6) {
                        return isArabic
                            ? 'يجب أن تتكون كلمة المرور من 6 أحرف على الأقل.'
                            : 'Password must be at least 6 characters.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppTextField(
                    key: const ValueKey('reset-password-confirm-field'),
                    controller: _confirmController,
                    label: isArabic
                        ? 'تأكيد كلمة المرور الجديدة'
                        : 'Confirm new password',
                    obscureText: true,
                    validator: (value) {
                      if (value != _passwordController.text) {
                        return isArabic
                            ? 'كلمتا المرور غير متطابقتين.'
                            : 'Passwords do not match.';
                      }
                      return null;
                    },
                  ),
                  if (_errorText != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      _errorText!,
                      key: const ValueKey('reset-password-error'),
                      style: TextStyle(
                        color: palette.coral,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  AppButton(
                    key: const ValueKey('reset-password-submit'),
                    label: _submitting
                        ? (isArabic ? 'جارٍ التحديث...' : 'Updating...')
                        : (isArabic ? 'تحديث كلمة المرور' : 'Update password'),
                    onPressed: _submitting ? null : _submit,
                  ),
                ],
              ),
            ),
    );
  }
}
