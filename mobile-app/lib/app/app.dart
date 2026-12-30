import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:dmeas_mobile/app/routes.dart';
import 'package:dmeas_mobile/core/constants/app_strings.dart';
import 'package:dmeas_mobile/core/theme/app_theme.dart';
import 'package:dmeas_mobile/features/alerts/services/http_alert_service.dart';
import 'package:dmeas_mobile/features/auth/models/auth_models.dart';
import 'package:dmeas_mobile/features/auth/repositories/auth_repository.dart';
import 'package:dmeas_mobile/features/auth/screens/civilian_registration_screen.dart';
import 'package:dmeas_mobile/features/auth/screens/email_verification_screen.dart';
import 'package:dmeas_mobile/features/auth/screens/forgot_password_screen.dart';
import 'package:dmeas_mobile/features/auth/screens/login_screen.dart';
import 'package:dmeas_mobile/features/auth/screens/reset_password_screen.dart';
import 'package:dmeas_mobile/features/auth/screens/splash_screen.dart';
import 'package:dmeas_mobile/features/auth/screens/welcome_screen.dart';
import 'package:dmeas_mobile/features/auth/services/http_auth_service.dart';
import 'package:dmeas_mobile/features/civilian/screens/civilian_dashboard_guard_screen.dart';
import 'package:dmeas_mobile/features/civilian/screens/civilian_shell.dart';
import 'package:dmeas_mobile/features/incidents/services/http_incident_service.dart';
import 'package:dmeas_mobile/features/gis/services/http_gis_service.dart';
import 'package:dmeas_mobile/features/officer/screens/officer_dashboard_guard_screen.dart';
import 'package:dmeas_mobile/features/officer/screens/officer_home_screen.dart';
import 'package:dmeas_mobile/features/officer/services/http_authority_dispatch_service.dart';
import 'package:dmeas_mobile/features/officer_application/models/officer_application_models.dart';
import 'package:dmeas_mobile/features/officer_application/screens/officer_activation_screen.dart';
import 'package:dmeas_mobile/features/officer_application/screens/officer_application_screen.dart';
import 'package:dmeas_mobile/features/officer_application/screens/officer_application_status_screen.dart';
import 'package:dmeas_mobile/features/officer_application/services/http_officer_application_service.dart';
import 'package:dmeas_mobile/features/officer_application/services/officer_application_service.dart';
import 'package:dmeas_mobile/features/settings/screens/appearance_settings_screen.dart';
import 'package:dmeas_mobile/features/settings/services/theme_service.dart';

/// Root widget of the DMEAS mobile application.
class DmeasApp extends StatefulWidget {
  const DmeasApp({
    super.key,
    this.themeService,
    this.authRepository,
    this.alertService,
    this.incidentService,
    this.officerApplicationService,
    this.initialRoute = AppRoutes.splash,
  });

  final ThemeService? themeService;
  final AuthRepository? authRepository;
  final AlertService? alertService;
  final IncidentService? incidentService;
  final OfficerApplicationService? officerApplicationService;
  final String initialRoute;

  @override
  State<DmeasApp> createState() => _DmeasAppState();
}

class _DmeasAppState extends State<DmeasApp> {
  late final ThemeService _themeService;
  late final bool _ownsThemeService;
  late final AuthRepository _authRepository;
  late final AlertService _alertService;
  late final IncidentService _incidentService;
  late final HttpAuthorityDispatchService _authorityDispatchService;
  late final HttpGisService _gisService;
  late final OfficerApplicationService _officerApplicationService;

  @override
  void initState() {
    super.initState();
    _ownsThemeService = widget.themeService == null;
    _themeService = widget.themeService ?? ThemeService();
    _authRepository =
        widget.authRepository ??
        AuthRepository(authService: HttpAuthService());
    _alertService =
        widget.alertService ??
        HttpAlertService(authRepository: _authRepository);
    _incidentService =
        widget.incidentService ??
        HttpIncidentService(authRepository: _authRepository);
    _authorityDispatchService = HttpAuthorityDispatchService(authRepository: _authRepository);
    _gisService = HttpGisService(authRepository: _authRepository);
    _officerApplicationService =
        widget.officerApplicationService ?? HttpOfficerApplicationService();
  }

  @override
  void dispose() {
    if (_ownsThemeService) {
      _themeService.dispose();
    }
    super.dispose();
  }

  Route<dynamic> _onGenerateRoute(RouteSettings settings) {
    final String routeName = settings.name ?? AppRoutes.splash;
    final Uri uri = Uri.parse(routeName);
    final String path = uri.path.isEmpty ? AppRoutes.splash : uri.path;
    final Object? args = settings.arguments;

    Widget page;
    switch (path) {
      case AppRoutes.splash:
        page = SplashScreen(authRepository: _authRepository);
      case AppRoutes.welcome:
        page = const WelcomeScreen();
      case AppRoutes.login:
        final String? notice = args is String ? args : null;
        page = LoginScreen(
          authRepository: _authRepository,
          initialNotice: notice,
        );
      case AppRoutes.civilianRegistration:
        page = CivilianRegistrationScreen(authRepository: _authRepository);
      case AppRoutes.emailVerification:
        String? email;
        String? token = uri.queryParameters['token'];
        if ((token == null || token.trim().isEmpty) && kIsWeb) {
          token = _extractTokenFromWebFragment();
        }
        EmailVerificationState verificationState =
            EmailVerificationState.pending;
        if (args is Map<String, Object?>) {
          email = args['email'] as String?;
          final Object? stateArg = args['state'];
          if (stateArg is EmailVerificationState) {
            verificationState = stateArg;
          }
        }
        page = EmailVerificationScreen(
          authRepository: _authRepository,
          email: email,
          token: token,
          initialState: verificationState,
        );
      case AppRoutes.officerApplication:
        page = OfficerApplicationScreen(service: _officerApplicationService);
      case AppRoutes.officerApplicationVerifyEmail:
        String? token = uri.queryParameters['token'];
        if ((token == null || token.trim().isEmpty) && kIsWeb) {
          token = _extractTokenFromWebFragment();
        }
        page = OfficerApplicationScreen(
          service: _officerApplicationService,
          verificationToken: token,
        );
      case AppRoutes.officerApplicationStatus:
        final OfficerApplicationRecord? record =
            args is OfficerApplicationRecord ? args : null;
        page = OfficerApplicationStatusScreen(record: record);
      case AppRoutes.officerActivation:
        String? token = uri.queryParameters['token'];
        if ((token == null || token.trim().isEmpty) && kIsWeb) {
          token = _extractTokenFromWebFragment();
        }
        page = OfficerActivationScreen(
          service: _officerApplicationService,
          token: token,
          tokenState: (token != null && token.trim().isNotEmpty)
              ? SecurityTokenState.valid
              : SecurityTokenState.unavailable,
        );
      case AppRoutes.forgotPassword:
        page = ForgotPasswordScreen(authRepository: _authRepository);
      case AppRoutes.resetPassword:
        final String? token = uri.queryParameters['token'];
        page = ResetPasswordScreen(
          authRepository: _authRepository,
          token: token,
          tokenState: SecurityTokenState.unavailable,
        );
      case AppRoutes.appearanceSettings:
        page = const AppearanceSettingsScreen();
      case AppRoutes.alerts:
        page = CivilianShell(
          authRepository: _authRepository,
          alertService: _alertService,
          incidentService: _incidentService,
          gisService: _gisService,
        );
      case AppRoutes.officerHome:
        page = OfficerHomeScreen(
          authRepository: _authRepository,
          alertService: _alertService,
          incidentService: _incidentService,
          gisService: _gisService,
          authorityDispatchService: _authorityDispatchService,
        );
      case AppRoutes.civilianDashboard:
        page = const CivilianDashboardGuardScreen();
      case AppRoutes.officerDashboard:
        page = const OfficerDashboardGuardScreen();
      default:
        page = const WelcomeScreen();
    }

    return MaterialPageRoute<dynamic>(
      settings: settings,
      builder: (BuildContext _) => page,
    );
  }

  String? _extractTokenFromWebFragment() {
    final String fragment = Uri.base.fragment;
    if (fragment.isEmpty) return null;
    try {
      final Uri fragUri = Uri.parse(fragment);
      final String? t = fragUri.queryParameters['token'];
      return (t != null && t.trim().isNotEmpty) ? t.trim() : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ThemeScope(
      themeService: _themeService,
      child: ListenableBuilder(
        listenable: _themeService,
        builder: (BuildContext context, Widget? _) {
          return MaterialApp(
            title: AppStrings.appName,
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: _themeService.themeMode,
            // Localization delegates prepared for future English, Tamil, and Sinhala support.
            supportedLocales: const <Locale>[
              Locale('en'),
              Locale('ta'),
              Locale('si'),
            ],
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            initialRoute: widget.initialRoute,
            onGenerateInitialRoutes: (String initialRouteName) {
              return <Route<dynamic>>[
                _onGenerateRoute(RouteSettings(name: initialRouteName)),
              ];
            },
            onGenerateRoute: _onGenerateRoute,
          );
        },
      ),
    );
  }
}
