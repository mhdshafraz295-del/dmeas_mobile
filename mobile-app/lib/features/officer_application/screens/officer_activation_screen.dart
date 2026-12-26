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
import 'package:dmeas_mobile/features/officer_application/services/officer_application_service.dart';

/// Screen 08 — Officer Account Activation.
///
/// Strictly requires a backend-verified activation token before enabling
/// password creation. Displays invalid, expired, and unavailable states.
class OfficerActivationScreen extends StatefulWidget {
  const OfficerActivationScreen({
    super.key,
    required this.service,
    this.token,
    this.tokenState = SecurityTokenState.unavailable,
  });

  final OfficerApplicationService service;
  final String? token;
  final SecurityTokenState tokenState;

  @override
  State<OfficerActivationScreen> createState() =>
      _OfficerActivationScreenState();
}

class _OfficerActivationScreenState extends State<OfficerActivationScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  bool _isSubmitting = false;
  String? _statusMessage;
  StatusBannerTone _statusTone = StatusBannerTone.warning;

  bool get _canActivate =>
      widget.tokenState == SecurityTokenState.valid &&
      widget.token != null &&
      widget.token!.trim().isNotEmpty;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _handleActivate() async {
    FocusScope.of(context).unfocus();
    if (!_canActivate) {
      setState(() {
        _statusMessage = AppStrings.officerActivationServiceUnavailable;
        _statusTone = StatusBannerTone.warning;
      });
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() {
      _isSubmitting = true;
      _statusMessage = null;
    });

    final ServiceResult<void> result = await widget.service
        .activateOfficerAccount(
          token: widget.token!.trim(),
          newPassword: _passwordController.text,
        );

    if (!mounted) {
      return;
    }

    setState(() {
      _isSubmitting = false;
      _statusMessage = result.message;
      _statusTone = result.isSuccess
          ? StatusBannerTone.success
          : (result.isUnavailable
                ? StatusBannerTone.warning
                : StatusBannerTone.error);
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;

    if (!_canActivate) {
      final (
        IconData icon,
        Color accent,
        String title,
        String body,
      ) = switch (widget.tokenState) {
        SecurityTokenState.expired => (
          Icons.timer_off_outlined,
          isDark ? AppColors.warningDark : AppColors.warningLight,
          AppStrings.activationExpiredTitle,
          AppStrings.activationExpiredBody,
        ),
        SecurityTokenState.invalid => (
          Icons.link_off_rounded,
          isDark ? AppColors.errorDark : AppColors.errorLight,
          AppStrings.activationInvalidTitle,
          AppStrings.activationInvalidBody,
        ),
        _ => (
          Icons.cloud_off_rounded,
          isDark ? AppColors.warningDark : AppColors.warningLight,
          AppStrings.serviceUnavailableTitle,
          AppStrings.officerActivationServiceUnavailable,
        ),
      };

      return ResponsiveFormScaffold(
        title: AppStrings.officerActivationTitle,
        body: Column(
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
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              body,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.lg),
            DmeasSecondaryButton(
              label: AppStrings.returnToSignIn,
              onPressed: () =>
                  Navigator.of(context).pushReplacementNamed(AppRoutes.login),
            ),
          ],
        ),
      );
    }

    return ResponsiveFormScaffold(
      title: AppStrings.officerActivationTitle,
      body: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              AppStrings.officerActivationSubtitle,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.lg),
            if (_statusMessage != null) ...<Widget>[
              DmeasStatusBanner(
                title: _statusTone == StatusBannerTone.warning
                    ? AppStrings.serviceUnavailableTitle
                    : null,
                message: _statusMessage!,
                tone: _statusTone,
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            DmeasPasswordField(
              controller: _passwordController,
              label: AppStrings.newPasswordLabel,
              hint: 'At least 8 characters with a letter and number',
              textInputAction: TextInputAction.next,
              autofillHints: const <String>[AutofillHints.newPassword],
              validator: Validators.newPassword,
              enabled: !_isSubmitting,
            ),
            const SizedBox(height: AppSpacing.md),
            DmeasPasswordField(
              controller: _confirmPasswordController,
              label: AppStrings.confirmPasswordLabel,
              textInputAction: TextInputAction.done,
              autofillHints: const <String>[AutofillHints.newPassword],
              validator: (String? value) =>
                  Validators.confirmPassword(value, _passwordController.text),
              enabled: !_isSubmitting,
              onFieldSubmitted: (_) => _handleActivate(),
            ),
            const SizedBox(height: AppSpacing.lg),
            DmeasPrimaryButton(
              label: AppStrings.activateAccount,
              isLoading: _isSubmitting,
              onPressed: _handleActivate,
            ),
          ],
        ),
      ),
    );
  }
}
