/// Backend-driven statuses for Officer Applications (aligned with future
/// `officer_applications` MySQL table).
enum OfficerApplicationStatus {
  unavailable,
  pendingApproval,
  approved,
  rejected,
  correctionRequired,
}

/// Locally validated employment proof document metadata (Phase 1 frontend only;
/// no upload is performed in this phase).
class SelectedEmploymentDocument {
  const SelectedEmploymentDocument({
    required this.fileName,
    required this.sizeBytes,
    required this.extension,
  });

  final String fileName;
  final int sizeBytes;
  final String extension;

  String get formattedSize {
    if (sizeBytes < 1024) {
      return '$sizeBytes B';
    }
    final double kb = sizeBytes / 1024;
    if (kb < 1024) {
      return '${kb.toStringAsFixed(1)} KB';
    }
    final double mb = kb / 1024;
    return '${mb.toStringAsFixed(2)} MB';
  }
}

/// Draft payload for `POST /api/officer-applications`.
class OfficerApplicationDraft {
  const OfficerApplicationDraft({
    required this.fullName,
    required this.email,
    required this.phoneNumber,
    required this.officerId,
    required this.organization,
    required this.district,
    required this.emailVerifiedByServer,
    this.employmentDocument,
  });

  final String fullName;
  final String email;
  final String phoneNumber;
  final String officerId;
  final String organization;
  final String district;
  final bool emailVerifiedByServer;
  final SelectedEmploymentDocument? employmentDocument;
}

/// Server-provided officer application summary record (future backend contract).
class OfficerApplicationRecord {
  const OfficerApplicationRecord({
    required this.status,
    this.applicationReference,
    this.submittedAt,
    this.reviewerRemarks,
  });

  final OfficerApplicationStatus status;
  final String? applicationReference;
  final DateTime? submittedAt;
  final String? reviewerRemarks;
}
