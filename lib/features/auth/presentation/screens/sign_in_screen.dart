import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_radii.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/utils/validators.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_text_field.dart';
import 'package:ridex/core/widgets/heritage_language_pill.dart';
import 'package:ridex/features/auth/presentation/screens/forgot_password_screen.dart';
import 'package:ridex/features/auth/presentation/screens/verify_otp_screen.dart';
import 'package:ridex/features/auth/presentation/widgets/auth_method_tabs.dart';
import 'package:ridex/features/auth/presentation/widgets/auth_shell.dart';
import 'package:ridex/features/auth/presentation/widgets/jordan_phone_field.dart';

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({
    super.key,
    this.backendConfigured,
  });

  final bool? backendConfigured;

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _emailFormKey = GlobalKey<FormState>();
  final _phoneFormKey = GlobalKey<FormState>();
  late final TextEditingController _emailController;
  late final TextEditingController _passwordController;
  final _phoneController = TextEditingController(text: '+962 ');
  AuthMethod _method = AuthMethod.email;
  String? _errorText;
  bool _submitting = false;

  bool get _mockMode =>
      !(widget.backendConfigured ?? EnvConfig.hasBackendConfig);

  @override
  void initState() {
    super.initState();
    _emailController =
        TextEditingController(text: _mockMode ? 'demo@ridex.app' : '');
    _passwordController =
        TextEditingController(text: _mockMode ? '123456' : '');
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final mockMode = _mockMode;

    return AuthShell(
      showBack: true,
      trailing: const HeritageLanguagePill(),
      title: l10n.signInTitle,
      subtitle: l10n.signInSubtitle,
      footer: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.newHerePrompt,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              ),
              onPressed: _submitting ? null : () => context.push('/sign-up'),
              child: Text(l10n.createAccount),
            ),
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AuthMethodTabs(
            selected: _method,
            phoneEnabled: mockMode,
            onSelected: (method) => setState(() {
              _method = method;
              _errorText = null;
            }),
          ),
          if (!mockMode) ...[
            const SizedBox(height: AppSpacing.sm),
            _InfoBanner(
              icon: Icons.info_outline_rounded,
              text: l10n.phoneUnavailableBanner,
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 160),
            child: _method == AuthMethod.email
                ? _buildEmailForm(context, mockMode)
                : _buildPhoneForm(context),
          ),
        ],
      ),
    );
  }

  Widget _buildEmailForm(BuildContext context, bool mockMode) {
    final l10n = context.l10n;
    return Form(
      key: _emailFormKey,
      child: Column(
        key: const ValueKey('email-form'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
          const SizedBox(height: AppSpacing.sm),
          AppTextField(
            controller: _passwordController,
            label: l10n.passwordLabel,
            hint: l10n.passwordHint,
            validator: passwordValidator,
            obscureText: true,
            autofillHints: const [AutofillHints.password],
            onFieldSubmitted: (_) => _submitEmail(),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              ),
              onPressed: _submitting
                  ? null
                  : () => showForgotPasswordBottomSheet(
                        context,
                        initialEmail: _emailController.text.trim(),
                        backendConfigured: widget.backendConfigured,
                      ),
              child: Text(l10n.forgotPasswordLink),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          AppButton(
            label: l10n.signIn,
            isLoading: _submitting,
            onPressed: _submitEmail,
          ),
          _buildError(context),
          if (mockMode) ...[
            const SizedBox(height: AppSpacing.sm),
            AppButton(
              label: l10n.continueAsDemoRider,
              icon: Icons.local_taxi_rounded,
              variant: AppButtonVariant.secondary,
              onPressed: _submitting ? null : _continueAsDemo,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPhoneForm(BuildContext context) {
    final l10n = context.l10n;
    return Form(
      key: _phoneFormKey,
      child: Column(
        key: const ValueKey('phone-form'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          JordanPhoneField(
            controller: _phoneController,
            onFieldSubmitted: (_) => _submitPhone(),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: l10n.continueWithPhone,
            trailing: Icons.arrow_forward_rounded,
            onPressed: _submitPhone,
          ),
          _buildError(context),
        ],
      ),
    );
  }

  Widget _buildError(BuildContext context) {
    if (_errorText == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Semantics(
        liveRegion: true,
        child: Text(
          _errorText!,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
        ),
      ),
    );
  }

  Future<void> _submitEmail() async {
    if (_submitting) return;
    setState(() => _errorText = null);
    if (!_emailFormKey.currentState!.validate()) return;
    setState(() => _submitting = true);
    final error = await ref.read(sessionControllerProvider.notifier).signIn(
          email: _emailController.text.trim(),
          password: _passwordController.text,
        );
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _errorText = error;
    });
  }

  void _submitPhone() {
    setState(() => _errorText = null);
    if (!_phoneFormKey.currentState!.validate()) return;
    final phone = JordanPhone.normalize(_phoneController.text);
    context.push('/verify-otp', extra: VerifyOtpExtra(phone));
  }

  Future<void> _continueAsDemo() async {
    if (_submitting) return;
    setState(() {
      _errorText = null;
      _submitting = true;
    });
    await ref.read(sessionControllerProvider.notifier).continueAsDemo();
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _errorText = ref.read(sessionControllerProvider).errorMessage;
    });
  }
}

class _InfoBanner extends StatelessWidget {
  const _InfoBanner({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: colors.outline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: colors.onSurfaceVariant),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
