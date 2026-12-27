import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/utils/validators.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_text_field.dart';
import 'package:ridex/features/auth/presentation/widgets/auth_shell.dart';
import 'package:ridex/features/auth/presentation/widgets/jordan_phone_field.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

/// Approved Heritage Registration — Option B (Two-Step Rider Registration).
/// Preserves form values between steps, enforces password confirmation and
/// strength guidance, and always creates a Rider account.
class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({super.key});

  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen> {
  final _step1Key = GlobalKey<FormState>();
  final _step2Key = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  int _step = 0;
  String? _errorText;
  bool _submitting = false;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  int _passwordStrength(String value) {
    if (value.isEmpty) return 0;
    var score = 0;
    if (value.length >= 6) score++;
    if (RegExp(r'[A-Za-z]').hasMatch(value) &&
        RegExp(r'\d').hasMatch(value) &&
        value.length >= 8) {
      score++;
    }
    if (value.length >= 10 && RegExp(r'[^A-Za-z0-9]').hasMatch(value)) {
      score++;
    }
    return score.clamp(1, 3);
  }

  void _handleBack() {
    if (_submitting) return;
    if (_step == 1) {
      setState(() {
        _step = 0;
        _errorText = null;
      });
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      if (router.canPop()) {
        router.pop();
      } else {
        router.go('/sign-in');
      }
      return;
    }
    Navigator.maybePop(context);
  }

  void _continueToStep2() {
    setState(() => _errorText = null);
    if (!_step1Key.currentState!.validate()) return;
    setState(() => _step = 1);
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() => _errorText = null);
    if (!_step2Key.currentState!.validate()) return;
    setState(() => _submitting = true);
    final normalizedPhone = JordanPhone.normalize(_phoneController.text.trim());
    final error = await ref.read(sessionControllerProvider.notifier).signUp(
          name: _nameController.text.trim(),
          email: _emailController.text.trim(),
          password: _passwordController.text,
          phone: normalizedPhone,
        );
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _errorText = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;

    return AuthShell(
      onBack: _handleBack,
      topBanner: _RegistrationStepBars(step: _step),
      overline:
          _step == 0 ? l10n.registerStep1Overline : l10n.registerStep2Overline,
      title: _step == 0 ? l10n.registerStep1Title : l10n.registerStep2Title,
      subtitle:
          _step == 0 ? l10n.registerStep1Subtitle : l10n.registerStep2Subtitle,
      footer: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            l10n.alreadyRegisteredPrompt,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          AppButton(
            label: l10n.signIn,
            isExpanded: false,
            variant: AppButtonVariant.text,
            onPressed: _submitting ? null : () => context.go('/sign-in'),
          ),
        ],
      ),
      child: _step == 0 ? _buildStep1(context) : _buildStep2(context, colors),
    );
  }

  Widget _buildStep1(BuildContext context) {
    final l10n = context.l10n;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    return Form(
      key: _step1Key,
      child: Column(
        key: const ValueKey('signup-step-1'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppTextField(
            controller: _nameController,
            label: l10n.fullNameLabel,
            hint: l10n.fullNameHint,
            validator: (value) => requiredField(value, label: 'Name'),
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.name],
          ),
          const SizedBox(height: AppSpacing.md),
          AppTextField(
            controller: _emailController,
            label: l10n.emailLabel,
            hint: l10n.emailHint,
            validator: emailValidator,
            keyboardType: TextInputType.emailAddress,
            textDirection: TextDirection.ltr,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.email],
          ),
          const SizedBox(height: AppSpacing.md),
          AppTextField(
            controller: _phoneController,
            label: isArabic ? 'رقم الهاتف' : 'Phone number',
            hint: '+962 7X XXX XXXX',
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.telephoneNumber],
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return isArabic
                    ? 'يرجى إدخال رقم هاتفك الأردني'
                    : 'Please enter your Jordan mobile number';
              }
              if (!JordanPhone.isValid(value)) {
                return isArabic
                    ? 'أدخل رقم هاتف أردني صحيح (مثل 079 123 4567)'
                    : 'Enter a valid Jordan number (e.g. 079 123 4567)';
              }
              return null;
            },
            onFieldSubmitted: (_) => _continueToStep2(),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: l10n.continueAction,
            onPressed: _continueToStep2,
          ),
        ],
      ),
    );
  }

  Widget _buildStep2(BuildContext context, ColorScheme colors) {
    final l10n = context.l10n;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final palette = HeritageHomePalette.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final strength = _passwordStrength(_passwordController.text);
    final strengthColor = switch (strength) {
      3 => palette.aqua,
      2 => isDark ? const Color(0xFFF5C942) : const Color(0xFFD99A26),
      1 => palette.coral,
      _ => colors.outline,
    };
    final strengthLabel = switch (strength) {
      3 => l10n.passwordStrong,
      2 => l10n.passwordFair,
      1 => l10n.passwordWeak,
      _ => '',
    };

    return Form(
      key: _step2Key,
      child: Column(
        key: const ValueKey('signup-step-2'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppTextField(
            controller: _passwordController,
            label: l10n.passwordLabel,
            hint: l10n.passwordMinHint,
            validator: passwordValidator,
            obscureText: true,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.newPassword],
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.md),
          AppTextField(
            controller: _confirmController,
            label: l10n.confirmPasswordLabel,
            hint: l10n.confirmPasswordHint,
            obscureText: true,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.newPassword],
            validator: (value) {
              if (value == null || value.isEmpty) {
                return l10n.passwordsDoNotMatch;
              }
              if (value != _passwordController.text) {
                return l10n.passwordsDoNotMatch;
              }
              return null;
            },
            onFieldSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: AppSpacing.md),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: strength / 3,
              minHeight: 5,
              backgroundColor: colors.outline.withValues(alpha: 0.45),
              valueColor: AlwaysStoppedAnimation<Color>(strengthColor),
            ),
          ),
          if (strengthLabel.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              strengthLabel,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: strengthColor,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ],
          if (_errorText != null) ...[
            const SizedBox(height: AppSpacing.md),
            if (_errorText!
                .startsWith('Account created. Please confirm your email'))
              Semantics(
                liveRegion: true,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: palette.aqua.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: palette.aqua.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.mark_email_read_outlined,
                            color: palette.aqua,
                            size: 20,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Expanded(
                            child: Text(
                              isArabic
                                  ? 'تم إنشاء الحساب. يرجى تأكيد بريدك الإلكتروني قبل تسجيل الدخول.'
                                  : _errorText!,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(color: colors.onSurface),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      AppButton(
                        label: l10n.signIn,
                        isExpanded: false,
                        variant: AppButtonVariant.text,
                        onPressed:
                            _submitting ? null : () => context.go('/sign-in'),
                      ),
                    ],
                  ),
                ),
              )
            else
              Semantics(
                liveRegion: true,
                child: Text(
                  _errorText!,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colors.error,
                      ),
                ),
              ),
          ],
          const SizedBox(height: AppSpacing.xl),
          AppButton(
            label: l10n.createAccount,
            isLoading: _submitting,
            onPressed: _submit,
          ),
        ],
      ),
    );
  }
}

class _RegistrationStepBars extends StatelessWidget {
  const _RegistrationStepBars({required this.step});

  final int step;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Container(
            height: 4,
            decoration: BoxDecoration(
              color: colors.primary,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Container(
            height: 4,
            decoration: BoxDecoration(
              color: step >= 1
                  ? colors.primary
                  : colors.outline.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(99),
            ),
          ),
        ),
      ],
    );
  }
}
