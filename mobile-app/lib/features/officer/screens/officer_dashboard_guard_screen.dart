import 'package:flutter/material.dart';
import 'package:dmeas_mobile/app/routes.dart';
import 'package:dmeas_mobile/core/constants/app_strings.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_buttons.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_status_banner.dart';
import 'package:dmeas_mobile/core/widgets/responsive_form_scaffold.dart';

/// Protected route guard for the future Emergency Officer Dashboard.
///
/// Prevents unauthenticated or unapproved navigation during Phase 1 without
/// exposing any fake dashboard data.
class OfficerDashboardGuardScreen extends StatelessWidget {
  const OfficerDashboardGuardScreen({super.key});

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
            message: AppStrings.officerGuardMessage,
            tone: StatusBannerTone.warning,
            icon: Icons.shield_outlined,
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
