import 'package:flutter/material.dart';
import 'package:dmeas_mobile/app/routes.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/core/utils/validators.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_buttons.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_logo.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_status_banner.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_text_field.dart';
import 'package:dmeas_mobile/core/widgets/responsive_form_scaffold.dart';
import 'package:dmeas_mobile/features/auth/models/auth_models.dart';
import 'package:dmeas_mobile/features/auth/repositories/auth_repository.dart';

/// Civilian public registration screen (`POST /api/auth/register`).
///
/// Collects strictly the fields required by the backend (`fullName`, `email`,
/// `phone`, `password`). Role assignment is server-controlled.
class CivilianRegistrationScreen extends StatefulWidget {
  const CivilianRegistrationScreen({super.key, required this.authRepository});

  final AuthRepository authRepository;

  @override
  State<CivilianRegistrationScreen> createState() =>
      _CivilianRegistrationScreenState();
}

class _CivilianRegistrationScreenState
    extends State<CivilianRegistrationScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _fullNameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  bool _isSubmitting = false;
  String? _statusMessage;
  StatusBannerTone _statusTone = StatusBannerTone.error;

  @override
  void dispose() {
    _fullNameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _handleRegister() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() {
      _isSubmitting = true;
      _statusMessage = null;
    });

    final ServiceResult<void> result = await widget.authRepository
        .registerCivilian(
          CivilianRegistrationRequest(
            fullName: _fullNameController.text.trim(),
            email: _emailController.text.trim(),
            phoneNumber: _phoneController.text.trim(),
            password: _passwordController.text,
          ),
        );

    if (!mounted) {
      return;
    }

    setState(() {
      _isSubmitting = false;
    });

    if (result.isSuccess) {
      Navigator.of(context).pushReplacementNamed(
        AppRoutes.emailVerification,
        arguments: <String, Object?>{
          'email': _emailController.text.trim(),
          'state': EmailVerificationState.pending,
        },
      );
      return;
    }

    setState(() {
      _statusMessage = result.message;
      _statusTone = result.isUnavailable
          ? StatusBannerTone.warning
          : StatusBannerTone.error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return ResponsiveFormScaffold(
      title: '',
      body: Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Form(
            key: _formKey,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Center(child: DmeasLogo(emblemSize: 48)),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Create account',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  'Verify your email after signing up.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                if (_statusMessage != null) ...<Widget>[
                  DmeasStatusBanner(
                    message: _statusMessage!,
                    tone: _statusTone,
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                DmeasTextField(
                  controller: _fullNameController,
                  label: 'Full Name',
                  prefixIcon: Icons.person_outline_rounded,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  autofillHints: const <String>[AutofillHints.name],
                  validator: Validators.fullName,
                  enabled: !_isSubmitting,
                ),
                const SizedBox(height: AppSpacing.md),
                DmeasTextField(
                  controller: _emailController,
                  label: 'Email',
                  hint: 'name@example.com',
                  prefixIcon: Icons.email_outlined,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const <String>[AutofillHints.email],
                  validator: Validators.email,
                  enabled: !_isSubmitting,
                ),
                const SizedBox(height: AppSpacing.md),
                DmeasTextField(
                  controller: _phoneController,
                  label: 'Phone',
                  hint: '+94 77 123 4567',
                  prefixIcon: Icons.phone_outlined,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  autofillHints: const <String>[AutofillHints.telephoneNumber],
                  validator: Validators.phoneNumber,
                  enabled: !_isSubmitting,
                ),
                const SizedBox(height: AppSpacing.md),
                DmeasPasswordField(
                  controller: _passwordController,
                  label: 'Password',
                  hint: 'Min 8 characters',
                  textInputAction: TextInputAction.next,
                  autofillHints: const <String>[AutofillHints.newPassword],
                  validator: Validators.newPassword,
                  enabled: !_isSubmitting,
                ),
                const SizedBox(height: AppSpacing.md),
                DmeasPasswordField(
                  controller: _confirmPasswordController,
                  label: 'Confirm Password',
                  hint: 'Re-enter password',
                  textInputAction: TextInputAction.done,
                  autofillHints: const <String>[AutofillHints.newPassword],
                  validator: (String? value) => Validators.confirmPassword(
                    value,
                    _passwordController.text,
                  ),
                  enabled: !_isSubmitting,
                  onFieldSubmitted: (_) => _handleRegister(),
                ),
                const SizedBox(height: AppSpacing.lg),
                DmeasPrimaryButton(
                  label: 'Create Account',
                  isLoading: _isSubmitting,
                  onPressed: _handleRegister,
                ),
                const SizedBox(height: AppSpacing.md),
                const Divider(),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      'Already have an account?',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    TextButton(
                      onPressed: _isSubmitting
                          ? null
                          : () => Navigator.of(
                              context,
                            ).pushReplacementNamed(AppRoutes.login),
                      child: const Text('Sign In'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
