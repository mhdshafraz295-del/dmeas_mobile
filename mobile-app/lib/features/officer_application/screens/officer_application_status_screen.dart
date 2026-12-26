import 'package:flutter/material.dart';
import 'package:dmeas_mobile/app/routes.dart';
import 'package:dmeas_mobile/core/constants/app_strings.dart';
import 'package:dmeas_mobile/core/theme/app_colors.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_buttons.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_status_banner.dart';
import 'package:dmeas_mobile/core/widgets/responsive_form_scaffold.dart';
import 'package:dmeas_mobile/features/officer_application/models/officer_application_models.dart';

/// Screen 07 — Officer Application Status.
///
/// Supports backend-driven Pending, Approved, Rejected, and Correction states.
/// Displays an honest unavailable/empty state when no backend record exists.
class OfficerApplicationStatusScreen extends StatelessWidget {
  const OfficerApplicationStatusScreen({super.key, this.record});

  /// Null in Phase 1 live navigation (no fake application records are created).
  final OfficerApplicationRecord? record;

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final OfficerApplicationStatus status =
        record?.status ?? OfficerApplicationStatus.unavailable;

    final (
      IconData icon,
      Color accent,
      String title,
      String description,
    ) = switch (status) {
      OfficerApplicationStatus.pendingApproval => (
        Icons.hourglass_top_rounded,
        isDark ? AppColors.warningDark : AppColors.warningLight,
        AppStrings.statusPendingTitle,
        AppStrings.statusPendingBody,
      ),
      OfficerApplicationStatus.approved => (
        Icons.verified_user_outlined,
        isDark ? AppColors.successDark : AppColors.successLight,
        AppStrings.statusApprovedTitle,
        AppStrings.statusApprovedBody,
      ),
      OfficerApplicationStatus.rejected => (
        Icons.cancel_outlined,
        isDark ? AppColors.errorDark : AppColors.errorLight,
        AppStrings.statusRejectedTitle,
        AppStrings.statusRejectedBody,
      ),
      OfficerApplicationStatus.correctionRequired => (
        Icons.edit_note_rounded,
        isDark ? AppColors.orange : AppColors.orange,
        AppStrings.statusCorrectionTitle,
        AppStrings.statusCorrectionBody,
      ),
      OfficerApplicationStatus.unavailable => (
        Icons.cloud_off_rounded,
        isDark ? AppColors.warningDark : AppColors.warningLight,
        AppStrings.serviceUnavailableTitle,
        AppStrings.officerStatusServiceUnavailable,
      ),
    };

    final bool canReapply =
        status == OfficerApplicationStatus.rejected ||
        status == OfficerApplicationStatus.correctionRequired;

    return ResponsiveFormScaffold(
      title: AppStrings.officerStatusTitle,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Center(
            child: Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: isDark ? 0.16 : 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 42, color: accent),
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
            description,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (record?.reviewerRemarks != null &&
              record!.reviewerRemarks!.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            DmeasStatusBanner(
              title: 'Administrator Feedback',
              message: record!.reviewerRemarks!,
              tone: StatusBannerTone.info,
            ),
          ],
          const SizedBox(height: AppSpacing.xl),
          if (canReapply)
            DmeasPrimaryButton(
              label: AppStrings.correctAndReapply,
              onPressed: () => Navigator.of(
                context,
              ).pushReplacementNamed(AppRoutes.officerApplication),
            )
          else if (status == OfficerApplicationStatus.unavailable)
            DmeasPrimaryButton(
              label: AppStrings.startNewApplication,
              onPressed: () => Navigator.of(
                context,
              ).pushReplacementNamed(AppRoutes.officerApplication),
            )
          else if (status == OfficerApplicationStatus.approved)
            DmeasPrimaryButton(
              label: AppStrings.activateAccount,
              onPressed: () =>
                  Navigator.of(context).pushNamed(AppRoutes.officerActivation),
            ),
          const SizedBox(height: AppSpacing.sm),
          DmeasSecondaryButton(
            label: AppStrings.returnToSignIn,
            onPressed: () =>
                Navigator.of(context).pushReplacementNamed(AppRoutes.login),
          ),
        ],
      ),
    );
  }
}
