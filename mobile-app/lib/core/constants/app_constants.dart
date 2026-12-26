/// Application-wide constants, asset paths, and documented future API contracts.
///
/// No credentials, tokens, environment URLs, or privileged defaults are stored here.
abstract final class AppConstants {
  // Brand assets
  static const String logoLightAsset = 'assets/branding/logo_light.png';
  static const String logoDarkAsset = 'assets/branding/logo_dark.png';

  // Supported employment proof document constraints (frontend preparation;
  // final server-side constraints will be enforced by the backend).
  static const List<String> allowedDocumentExtensions = <String>[
    'pdf',
    'jpg',
    'jpeg',
    'png',
  ];
  static const int maxDocumentSizeBytes = 5 * 1024 * 1024; // 5 MB
  static const String maxDocumentSizeLabel = '5 MB';

  // Password policy constants (frontend validation; backend enforces authoritative rules)
  static const int minPasswordLength = 8;

  // Responsive layout bounds
  static const double maxFormWidth = 480;
  static const double maxContentWidth = 560;

  // 25 Official Districts of Sri Lanka (alphabetical)
  static const List<String> sriLankaDistricts = <String>[
    'Ampara',
    'Anuradhapura',
    'Badulla',
    'Batticaloa',
    'Colombo',
    'Galle',
    'Gampaha',
    'Hambantota',
    'Jaffna',
    'Kalutara',
    'Kandy',
    'Kegalle',
    'Kilinochchi',
    'Kurunegala',
    'Mannar',
    'Matale',
    'Matara',
    'Monaragala',
    'Mullaitivu',
    'Nuwara Eliya',
    'Polonnaruwa',
    'Puttalam',
    'Ratnapura',
    'Trincomalee',
    'Vavuniya',
  ];
}

/// Approved future REST API endpoint paths (Phase 1 defines contracts only;
/// no network calls or base URLs are wired in this frontend-only phase).
abstract final class ApiEndpoints {
  // Authentication & profile
  static const String register = '/api/auth/register';
  static const String verifyEmail = '/api/auth/verify-email';
  static const String resendVerification = '/api/auth/resend-verification';
  static const String login = '/api/auth/login';
  static const String forgotPassword = '/api/auth/forgot-password';
  static const String resetPassword = '/api/auth/reset-password';
  static const String refresh = '/api/auth/refresh';
  static const String logout = '/api/auth/logout';
  static const String currentUser = '/api/users/me';

  // Officer application & activation
  static const String officerApplications = '/api/officer-applications';
  static const String activateOfficer = '/api/auth/activate-officer';

  // Unresolved contracts documented for future backend finalization:
  // - Officer applicant email verification request & verify endpoints
  // - Secure employment proof document upload endpoint
  // - Applicant-facing officer application status lookup endpoint
}
