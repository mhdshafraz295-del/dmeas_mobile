import 'package:flutter/material.dart';
import 'package:dmeas_mobile/app/routes.dart';
import 'package:dmeas_mobile/core/constants/app_strings.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/core/utils/validators.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_buttons.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_logo.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_status_banner.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_text_field.dart';
import 'package:dmeas_mobile/core/widgets/responsive_form_scaffold.dart';
import 'package:dmeas_mobile/features/auth/models/auth_models.dart';
import 'package:dmeas_mobile/features/auth/models/user_role.dart';
import 'package:dmeas_mobile/features/auth/repositories/auth_repository.dart';

/// Common Mobile Login (Civilian & approved Emergency Officer).
///
/// Roles are strictly determined by the backend; no role selector is shown.
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.authRepository,
    this.initialNotice,
  });

  final AuthRepository authRepository;
  final String? initialNotice;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  bool _isSubmitting = false;
  String? _statusMessage;
  StatusBannerTone _statusTone = StatusBannerTone.error;

  @override
  void initState() {
    super.initState();
    if (widget.initialNotice != null) {
      _statusMessage = widget.initialNotice;
      _statusTone = StatusBannerTone.info;
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleSignIn() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() {
      _isSubmitting = true;
      _statusMessage = null;
    });

    final ServiceResult<AuthSession> result = await widget.authRepository
        .signIn(
          LoginRequest(
            email: _emailController.text.trim(),
            password: _passwordController.text,
          ),
        );

    if (!mounted) {
      return;
    }

    setState(() {
      _isSubmitting = false;
    });

    if (result.isSuccess && result.data != null) {
      final AuthSession session = result.data!;
      if (session.user.role == UserRole.civilian &&
          session.user.emailVerified) {
        Navigator.of(
          context,
        ).pushNamedAndRemoveUntil(AppRoutes.alerts, (_) => false);
        return;
      }
      if (session.user.role == UserRole.officer && session.user.emailVerified) {
        Navigator.of(
          context,
        ).pushNamedAndRemoveUntil(AppRoutes.officerHome, (_) => false);
        return;
      }
      setState(() {
        _statusMessage = session.user.role == UserRole.administrator
            ? 'Use the Admin Web Portal for administrator accounts.'
            : (!session.user.emailVerified
                  ? 'Verify your email before signing in.'
                  : 'This account cannot sign in to the mobile app.');
        _statusTone = StatusBannerTone.error;
      });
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
      actions: <Widget>[
        IconButton(
          tooltip: AppStrings.appearance,
          onPressed: () =>
              Navigator.of(context).pushNamed(AppRoutes.appearanceSettings),
          icon: const Icon(Icons.contrast_rounded, size: 20),
        ),
      ],
      body: Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Form(
            key: _formKey,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Center(child: DmeasLogo(emblemSize: 52)),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Welcome back',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  'Sign in to DMEAS',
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
                DmeasPasswordField(
                  controller: _passwordController,
                  label: 'Password',
                  hint: 'Enter password',
                  textInputAction: TextInputAction.done,
                  autofillHints: const <String>[AutofillHints.password],
                  validator: Validators.loginPassword,
                  enabled: !_isSubmitting,
                  onFieldSubmitted: (_) => _handleSignIn(),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _isSubmitting
                        ? null
                        : () => Navigator.of(
                            context,
                          ).pushNamed(AppRoutes.forgotPassword),
                    child: const Text('Forgot password?'),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                DmeasPrimaryButton(
                  label: 'Sign In',
                  isLoading: _isSubmitting,
                  onPressed: _handleSignIn,
                ),
                const SizedBox(height: AppSpacing.md),
                const Divider(),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      'New here?',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    TextButton(
                      onPressed: _isSubmitting
                          ? null
                          : () => Navigator.of(
                              context,
                            ).pushNamed(AppRoutes.civilianRegistration),
                      child: const Text('Create account'),
                    ),
                  ],
                ),
                Center(
                  child: TextButton(
                    onPressed: _isSubmitting
                        ? null
                        : () => Navigator.of(
                            context,
                          ).pushNamed(AppRoutes.officerApplication),
                    child: Text(
                      'Apply as Officer',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
