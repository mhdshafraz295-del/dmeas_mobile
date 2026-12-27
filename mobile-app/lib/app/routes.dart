/// Named route constants for the DMEAS mobile application.
abstract final class AppRoutes {
  static const String splash = '/';
  static const String welcome = '/welcome';
  static const String login = '/login';
  static const String civilianRegistration = '/register';
  static const String emailVerification = '/verify-email';
  static const String officerApplication = '/officer-application';
  static const String officerApplicationVerifyEmail =
      '/officer-application/verify-email';
  static const String officerApplicationStatus = '/officer-application/status';
  static const String officerActivation = '/officer-activation';
  static const String forgotPassword = '/forgot-password';
  static const String resetPassword = '/reset-password';
  static const String appearanceSettings = '/settings/appearance';

  static const String alerts = '/alerts';
  static const String officerHome = '/officer/home';

  // Future protected dashboard destinations (guarded against unauthenticated access)
  static const String civilianDashboard = '/civilian/dashboard';
  static const String officerDashboard = '/officer/dashboard';
}
