import 'package:dmeas_mobile/core/constants/app_strings.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/features/officer_application/models/officer_application_models.dart';

/// Service interface for Officer Application, verification, document upload,
/// status lookup, and account activation.
abstract class OfficerApplicationService {
  Future<ServiceResult<void>> requestApplicantEmailVerification({
    required String email,
    String? fullName,
    String? phone,
    String? officerId,
    String? department,
    String? district,
  });

  Future<ServiceResult<void>> resendApplicantEmailVerification({
    required String email,
  });

  Future<ServiceResult<VerifiedOfficerApplicantSession>> verifyApplicantEmail({
    required String token,
  });

  Future<ServiceResult<void>> uploadEmploymentProof({
    required int applicationId,
    required String applicantToken,
    required SelectedEmploymentDocument document,
  });

  Future<ServiceResult<void>> submitApplication(OfficerApplicationDraft draft);

  Future<ServiceResult<OfficerApplicationRecord>> fetchApplicationStatus();

  Future<ServiceResult<void>> activateOfficerAccount({
    required String token,
    required String newPassword,
  });
}

/// Unconnected fallback implementation of [OfficerApplicationService] (used in
/// isolated widget tests).
class UnconnectedOfficerApplicationService
    implements OfficerApplicationService {
  const UnconnectedOfficerApplicationService();

  @override
  Future<ServiceResult<void>> requestApplicantEmailVerification({
    required String email,
    String? fullName,
    String? phone,
    String? officerId,
    String? department,
    String? district,
  }) async {
    return const ServiceResult<void>.unavailable(
      AppStrings.verificationServiceUnavailable,
    );
  }

  @override
  Future<ServiceResult<void>> resendApplicantEmailVerification({
    required String email,
  }) async {
    return const ServiceResult<void>.unavailable(
      AppStrings.verificationServiceUnavailable,
    );
  }

  @override
  Future<ServiceResult<VerifiedOfficerApplicantSession>> verifyApplicantEmail({
    required String token,
  }) async {
    return const ServiceResult<VerifiedOfficerApplicantSession>.unavailable(
      AppStrings.verificationServiceUnavailable,
    );
  }

  @override
  Future<ServiceResult<void>> uploadEmploymentProof({
    required int applicationId,
    required String applicantToken,
    required SelectedEmploymentDocument document,
  }) async {
    return const ServiceResult<void>.unavailable(
      AppStrings.officerApplicationServiceUnavailable,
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
