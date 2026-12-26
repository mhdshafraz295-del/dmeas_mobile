import 'package:flutter/material.dart';
import 'package:dmeas_mobile/app/routes.dart';
import 'package:dmeas_mobile/core/constants/app_strings.dart';
import 'package:dmeas_mobile/core/theme/app_colors.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/core/utils/validators.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_buttons.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_status_banner.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_text_field.dart';
import 'package:dmeas_mobile/core/widgets/responsive_form_scaffold.dart';
import 'package:dmeas_mobile/features/auth/models/auth_models.dart';
import 'package:dmeas_mobile/features/auth/repositories/auth_repository.dart';

/// Screen 05 — Civilian Email Verification.
///
/// Automatically verifies a non-empty [token] query parameter with the backend
/// on load, or displays the resend-verification form when opened without a token.
class EmailVerificationScreen extends StatefulWidget {
  const EmailVerificationScreen({
    super.key,
    required this.authRepository,
    this.initialState = EmailVerificationState.pending,
    this.email,
    this.token,
  });

  final AuthRepository authRepository;
  final EmailVerificationState initialState;
  final String? email;
  final String? token;

  @override
  State<EmailVerificationScreen> createState() =>
      _EmailVerificationScreenState();
}

class _EmailVerificationScreenState extends State<EmailVerificationScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _emailController;

  bool _isVerifyingToken = false;
  bool _isVerified = false;
  late EmailVerificationState _displayState;
  bool _isResending = false;
  String? _actionMessage;
  StatusBannerTone _actionTone = StatusBannerTone.warning;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.email ?? '');
    _displayState = widget.initialState;

    final String? rawToken = widget.token?.trim();
    if (rawToken != null && rawToken.isNotEmpty) {
      _isVerifyingToken = true;
      _verifyToken(rawToken);
    }
  }

  @override
  void didUpdateWidget(covariant EmailVerificationScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialState != widget.initialState) {
      _displayState = widget.initialState;
    }
    final String? nextToken = widget.token?.trim();
    if (oldWidget.token?.trim() != nextToken &&
        nextToken != null &&
        nextToken.isNotEmpty) {
      _isVerifyingToken = true;
      _isVerified = false;
      _verifyToken(nextToken);
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _verifyToken(String token) async {
    final ServiceResult<void> result = await widget.authRepository.verifyEmail(
      token,
    );

    if (!mounted) {
      return;
    }

    if (result.isSuccess) {
      setState(() {
        _isVerifyingToken = false;
        _isVerified = true;
        _actionMessage = null;
      });
      return;
    }

    setState(() {
      _isVerifyingToken = false;
      _isVerified = false;
      _displayState =
          result.status == ServiceResultStatus.invalidOrExpiredToken
          ? EmailVerificationState.invalid
          : EmailVerificationState.invalid;
      _actionMessage = result.message;
      _actionTone = result.isUnavailable
          ? StatusBannerTone.warning
          : StatusBannerTone.error;
    });
  }

  Future<void> _handleResend() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() {
      _isResending = true;
      _actionMessage = null;
    });

    final ServiceResult<void> result = await widget.authRepository
        .resendVerification(_emailController.text.trim());

    if (!mounted) {
      return;
    }

    setState(() {
      _isResending = false;
      _actionMessage = result.message;
      _actionTone = result.isSuccess
          ? StatusBannerTone.success
          : (result.isUnavailable
                ? StatusBannerTone.warning
                : StatusBannerTone.error);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool isDark = theme.brightness == Brightness.dark;

    if (_isVerifyingToken) {
      return ResponsiveFormScaffold(
        title: AppStrings.emailVerificationTitle,
        body: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              const SizedBox(
                width: 36,
                height: 36,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                'Verifying your email...',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_isVerified) {
      final Color successColor = isDark
          ? AppColors.successDark
          : AppColors.successLight;
      return ResponsiveFormScaffold(
        title: AppStrings.emailVerificationTitle,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: successColor.withValues(alpha: isDark ? 0.16 : 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.check_circle_outline_rounded,
                  size: 42,
                  color: successColor,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Email verified!',
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Email verified! You can now sign in.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            DmeasPrimaryButton(
              label: AppStrings.signIn,
              onPressed: () => Navigator.of(
                context,
              ).pushNamedAndRemoveUntil(AppRoutes.login, (_) => false),
            ),
          ],
        ),
      );
    }

    final (
      IconData icon,
      Color accent,
      String title,
      String description,
    ) = switch (_displayState) {
      EmailVerificationState.pending => (
        Icons.mark_email_unread_outlined,
        colorScheme.onSurface,
        AppStrings.emailVerificationPendingTitle,
        AppStrings.emailVerificationPendingBody,
      ),
      EmailVerificationState.invalid => (
        Icons.link_off_rounded,
        isDark ? AppColors.errorDark : AppColors.errorLight,
        AppStrings.emailVerificationInvalidTitle,
        AppStrings.emailVerificationInvalidBody,
      ),
      EmailVerificationState.expired => (
        Icons.timer_off_outlined,
        isDark ? AppColors.warningDark : AppColors.warningLight,
        AppStrings.emailVerificationExpiredTitle,
        AppStrings.emailVerificationExpiredBody,
      ),
      EmailVerificationState.unavailable => (
        Icons.mark_email_unread_outlined,
        colorScheme.onSurface,
        AppStrings.emailVerificationPendingTitle,
        AppStrings.emailVerificationPendingBody,
      ),
    };

    return ResponsiveFormScaffold(
      title: AppStrings.emailVerificationTitle,
      body: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isDark ? 0.16 : 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 40, color: accent),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              description,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            if (widget.email != null && widget.email!.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              Text(
                widget.email!,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleSmall,
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            if (_actionMessage != null) ...<Widget>[
              DmeasStatusBanner(
                title: _actionTone == StatusBannerTone.warning
                    ? AppStrings.serviceUnavailableTitle
                    : null,
                message: _actionMessage!,
                tone: _actionTone,
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            DmeasTextField(
              controller: _emailController,
              label: AppStrings.emailLabel,
              hint: AppStrings.emailHint,
              prefixIcon: Icons.email_outlined,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.done,
              validator: Validators.email,
              enabled: !_isResending,
              onFieldSubmitted: (_) => _handleResend(),
            ),
            const SizedBox(height: AppSpacing.md),
            DmeasPrimaryButton(
              label: AppStrings.resendVerification,
              isLoading: _isResending,
              onPressed: _handleResend,
            ),
            const SizedBox(height: AppSpacing.sm),
            DmeasSecondaryButton(
              label: AppStrings.returnToSignIn,
              onPressed: () =>
                  Navigator.of(context).pushReplacementNamed(AppRoutes.login),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
        ),
      ),
    );
  }
}
