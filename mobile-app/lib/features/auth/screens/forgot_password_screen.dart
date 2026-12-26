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
import 'package:dmeas_mobile/features/auth/repositories/auth_repository.dart';

/// Screen 09 — Forgot Password.
///
/// Uses non-enumerating guidance and never claims an email was sent when no
/// backend service is connected.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, required this.authRepository});

  final AuthRepository authRepository;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _emailController = TextEditingController();

  bool _isSubmitting = false;
  String? _statusMessage;
  StatusBannerTone _statusTone = StatusBannerTone.warning;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _handleResetRequest() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() {
      _isSubmitting = true;
      _statusMessage = null;
    });

    final ServiceResult<void> result = await widget.authRepository
        .requestPasswordReset(_emailController.text.trim());

    if (!mounted) {
      return;
    }

    setState(() {
      _isSubmitting = false;
      _statusMessage = result.message;
      _statusTone = result.isSuccess
          ? StatusBannerTone.info
          : (result.isUnavailable
                ? StatusBannerTone.warning
                : StatusBannerTone.error);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveFormScaffold(
      title: AppStrings.forgotPasswordTitle,
      body: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Center(child: DmeasLogo(emblemSize: 68)),
            const SizedBox(height: AppSpacing.md),
            Text(
              AppStrings.forgotPasswordSubtitle,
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
            DmeasTextField(
              controller: _emailController,
              label: AppStrings.emailLabel,
              hint: AppStrings.emailHint,
              prefixIcon: Icons.email_outlined,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.done,
              autofillHints: const <String>[AutofillHints.email],
              validator: Validators.email,
              enabled: !_isSubmitting,
              onFieldSubmitted: (_) => _handleResetRequest(),
            ),
            const SizedBox(height: AppSpacing.lg),
            DmeasPrimaryButton(
              label: AppStrings.requestPasswordReset,
              isLoading: _isSubmitting,
              onPressed: _handleResetRequest,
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
