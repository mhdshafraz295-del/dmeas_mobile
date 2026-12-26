import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/features/auth/models/auth_models.dart';
import 'package:dmeas_mobile/features/auth/services/auth_service.dart';

/// Repository facade separating presentation widgets from [AuthService].
class AuthRepository {
  const AuthRepository({required this.authService});

  final AuthService authService;

  Future<AuthSession?> checkCurrentSession() => authService.getActiveSession();

  Future<ServiceResult<AuthSession>> signIn(LoginRequest request) =>
      authService.login(request);

  Future<ServiceResult<void>> registerCivilian(
    CivilianRegistrationRequest request,
  ) => authService.registerCivilian(request);

  Future<ServiceResult<void>> verifyEmail(String token) =>
      authService.verifyEmail(token: token);

  Future<ServiceResult<void>> resendVerification(String email) =>
      authService.resendVerificationEmail(email: email);

  Future<ServiceResult<void>> requestPasswordReset(String email) =>
      authService.requestPasswordReset(email: email);

  Future<ServiceResult<void>> resetPassword({
    required String token,
    required String newPassword,
  }) => authService.resetPassword(token: token, newPassword: newPassword);

  Future<ServiceResult<void>> logout() => authService.logout();
}
