import 'package:dmeas_mobile/features/auth/models/user_role.dart';

/// Authenticated user profile contract aligned with `users` and `roles` tables.
class UserProfile {
  const UserProfile({
    required this.id,
    required this.fullName,
    required this.email,
    required this.phoneNumber,
    required this.role,
    required this.emailVerified,
    required this.isActive,
  });

  final String id;
  final String fullName;
  final String email;
  final String phoneNumber;
  final UserRole role;
  final bool emailVerified;
  final bool isActive;
}

/// Active authenticated session contract aligned with `auth_sessions`.
class AuthSession {
  const AuthSession({
    required this.user,
    required this.accessToken,
    required this.expiresAt,
  });

  final UserProfile user;
  final String accessToken;
  final DateTime expiresAt;

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

/// Login request payload for `POST /api/auth/login`.
class LoginRequest {
  const LoginRequest({required this.email, required this.password});

  final String email;
  final String password;
}

/// Public civilian registration payload for `POST /api/auth/register`.
/// No role field is transmitted; the backend enforces Civilian role assignment.
class CivilianRegistrationRequest {
  const CivilianRegistrationRequest({
    required this.fullName,
    required this.email,
    required this.phoneNumber,
    required this.password,
  });

  final String fullName;
  final String email;
  final String phoneNumber;
  final String password;
}

/// Backend-driven states for Screen 05 (Email Verification).
enum EmailVerificationState { unavailable, pending, invalid, expired }

/// Backend-driven token states for Screen 08 (Officer Account Activation) and
/// Screen 10 (Reset Password).
enum SecurityTokenState { unavailable, valid, invalid, expired }
