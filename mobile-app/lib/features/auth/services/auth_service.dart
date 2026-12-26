import 'package:dmeas_mobile/core/constants/app_strings.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/features/auth/models/auth_models.dart';

/// Service interface for DMEAS authentication endpoints.
///
/// Phase 1 provides an unconnected implementation that honestly reports
/// backend unavailability without fabricating authentication or emails.
abstract class AuthService {
  /// Checks for a valid persisted session. Returns `null` when unauthenticated.
  Future<AuthSession?> getActiveSession();

  Future<ServiceResult<AuthSession>> login(LoginRequest request);

  Future<ServiceResult<void>> registerCivilian(
    CivilianRegistrationRequest request,
  );

  Future<ServiceResult<void>> verifyEmail({required String token});

  Future<ServiceResult<void>> resendVerificationEmail({required String email});

  Future<ServiceResult<void>> requestPasswordReset({required String email});

  Future<ServiceResult<void>> resetPassword({
    required String token,
    required String newPassword,
  });

  Future<ServiceResult<void>> logout();
}

/// Phase 1 unconnected implementation of [AuthService].
///
/// Never simulates authentication, tokens, or email delivery.
class UnconnectedAuthService implements AuthService {
  const UnconnectedAuthService();

  @override
  Future<AuthSession?> getActiveSession() async {
    return null;
  }

  @override
  Future<ServiceResult<AuthSession>> login(LoginRequest request) async {
    return const ServiceResult<AuthSession>.unavailable(
      AppStrings.loginServiceUnavailable,
    );
  }

  @override
  Future<ServiceResult<void>> registerCivilian(
    CivilianRegistrationRequest request,
  ) async {
    return const ServiceResult<void>.unavailable(
      AppStrings.registerServiceUnavailable,
    );
  }

  @override
  Future<ServiceResult<void>> verifyEmail({required String token}) async {
    return const ServiceResult<void>.unavailable(
      AppStrings.verificationServiceUnavailable,
    );
  }

  @override
  Future<ServiceResult<void>> resendVerificationEmail({
    required String email,
  }) async {
    return const ServiceResult<void>.unavailable(
      AppStrings.verificationServiceUnavailable,
    );
  }

  @override
  Future<ServiceResult<void>> requestPasswordReset({
    required String email,
  }) async {
    return const ServiceResult<void>.unavailable(
      AppStrings.forgotPasswordServiceUnavailable,
    );
  }

  @override
  Future<ServiceResult<void>> resetPassword({
    required String token,
    required String newPassword,
  }) async {
    return const ServiceResult<void>.unavailable(
      AppStrings.resetPasswordServiceUnavailable,
    );
  }

  @override
  Future<ServiceResult<void>> logout() async {
    return const ServiceResult<void>.unavailable(
      AppStrings.serviceUnavailableDefault,
    );
  }
}
