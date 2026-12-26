import 'package:dmeas_mobile/core/constants/app_strings.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/features/officer_application/models/officer_application_models.dart';

/// Service interface for Officer Application, status lookup, and activation.
///
/// Unresolved backend contracts (to be finalized before API integration):
/// - Officer applicant email verification request & confirmation endpoints
/// - Secure employment proof document upload endpoint
/// - Applicant-facing status lookup endpoint
abstract class OfficerApplicationService {
  Future<ServiceResult<void>> requestApplicantEmailVerification({
    required String email,
  });

  Future<ServiceResult<void>> submitApplication(OfficerApplicationDraft draft);

  Future<ServiceResult<OfficerApplicationRecord>> fetchApplicationStatus();

  Future<ServiceResult<void>> activateOfficerAccount({
    required String token,
    required String newPassword,
  });
}

/// Phase 1 unconnected implementation of [OfficerApplicationService].
///
/// Never simulates application submission, approval, email verification, or
/// officer account activation.
class UnconnectedOfficerApplicationService
    implements OfficerApplicationService {
  const UnconnectedOfficerApplicationService();

  @override
  Future<ServiceResult<void>> requestApplicantEmailVerification({
    required String email,
  }) async {
    return const ServiceResult<void>.unavailable(
      AppStrings.verificationServiceUnavailable,
    );
  }

  @override
  Future<ServiceResult<void>> submitApplication(
    OfficerApplicationDraft draft,
  ) async {
    return const ServiceResult<void>.unavailable(
      AppStrings.officerApplicationServiceUnavailable,
    );
  }

  @override
  Future<ServiceResult<OfficerApplicationRecord>>
  fetchApplicationStatus() async {
    return const ServiceResult<OfficerApplicationRecord>.unavailable(
      AppStrings.officerStatusServiceUnavailable,
    );
  }

  @override
  Future<ServiceResult<void>> activateOfficerAccount({
    required String token,
    required String newPassword,
  }) async {
    return const ServiceResult<void>.unavailable(
      AppStrings.officerActivationServiceUnavailable,
    );
  }
}
