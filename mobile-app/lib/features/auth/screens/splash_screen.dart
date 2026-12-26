import 'package:flutter/material.dart';
import 'package:dmeas_mobile/app/routes.dart';
import 'package:dmeas_mobile/core/constants/app_strings.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_logo.dart';
import 'package:dmeas_mobile/core/widgets/radar_backdrop.dart';
import 'package:dmeas_mobile/features/auth/models/auth_models.dart';
import 'package:dmeas_mobile/features/auth/models/user_role.dart';
import 'package:dmeas_mobile/features/auth/repositories/auth_repository.dart';
import 'package:dmeas_mobile/features/settings/services/theme_service.dart';

/// Screen 01 — Splash / Startup Screen.
///
/// Displays a genuine initialization state matching the approved Splash visual
/// reference and navigates immediately once theme and session checks complete.
class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    required this.authRepository,
    this.autoNavigate = true,
  });

  final AuthRepository authRepository;
  final bool autoNavigate;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  bool _startedInit = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_startedInit) {
      _startedInit = true;
      if (widget.autoNavigate) {
        _initializeAndNavigate();
      }
    }
  }

  Future<void> _initializeAndNavigate() async {
    final ThemeService themeService = ThemeScope.of(context);
    await themeService.initialize();
    final AuthSession? session = await widget.authRepository
        .checkCurrentSession();

    if (!mounted) {
      return;
    }

    final String destination = _resolveDestination(session);
    Navigator.of(context).pushReplacementNamed(destination);
  }

  String _resolveDestination(AuthSession? session) {
    if (session == null || session.isExpired || !session.user.isActive) {
      return AppRoutes.welcome;
    }
    if (session.user.role == UserRole.civilian && session.user.emailVerified) {
      return AppRoutes.alerts;
    }
    if (session.user.role == UserRole.officer && session.user.emailVerified) {
      return AppRoutes.officerHome;
    }
    return AppRoutes.welcome;
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    final Color trackColor = colorScheme.outline;
    final Color statusTextColor = colorScheme.onSurfaceVariant;

    return Scaffold(
      body: RadarBackdrop(
        ringCenterYFraction: 0.44,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.xl,
            ),
            child: Column(
              children: <Widget>[
                const Spacer(flex: 5),
                const DmeasLogo(
                  emblemSize: 124,
                  showWordmark: true,
                  showFullName: true,
                  wordmarkFontSize: 40,
                ),
                const Spacer(flex: 4),
                SizedBox(
                  width: 36,
                  height: 36,
                  child: CircularProgressIndicator(
                    strokeWidth: 3.4,
                    value: reduceMotion ? 0.35 : null,
                    backgroundColor: trackColor,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      colorScheme.primary,
                    ),
                    strokeCap: StrokeCap.round,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  AppStrings.startingDmeas,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: statusTextColor,
                  ),
                ),
                const Spacer(flex: 2),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
