import 'package:flutter/material.dart';
import 'package:dmeas_mobile/app/routes.dart';
import 'package:dmeas_mobile/core/constants/app_strings.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_buttons.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_status_banner.dart';
import 'package:dmeas_mobile/core/widgets/responsive_form_scaffold.dart';

/// Protected route guard for the future Civilian Dashboard.
///
/// Prevents unauthenticated navigation during Phase 1 and redirects users to
/// Sign In without exposing any fake dashboard data.
class CivilianDashboardGuardScreen extends StatelessWidget {
  const CivilianDashboardGuardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ResponsiveFormScaffold(
      title: AppStrings.authRequiredTitle,
      showBackButton: false,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const DmeasStatusBanner(
            title: AppStrings.authRequiredTitle,
            message: AppStrings.civilianGuardMessage,
            tone: StatusBannerTone.warning,
            icon: Icons.lock_outline_rounded,
          ),
          const SizedBox(height: AppSpacing.lg),
          DmeasPrimaryButton(
            label: AppStrings.returnToSignIn,
            onPressed: () => Navigator.of(
              context,
            ).pushNamedAndRemoveUntil(AppRoutes.login, (_) => false),
          ),
        ],
      ),
    );
  }
}
