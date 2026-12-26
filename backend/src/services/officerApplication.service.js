import { AppError } from '../utils/appError.js';
import {
  generateSecureToken,
  hashPassword,
  hashPurposeToken,
  hashToken,
} from '../utils/crypto.js';
import { validateEmploymentProofUpload } from '../utils/fileValidation.js';

const OFFICER_EMAIL_VERIFY_PURPOSE = 'officer_email_verify';
const OFFICER_STATUS_ACCESS_PURPOSE = 'officer_status_access';
const OFFICER_ACTIVATION_PURPOSE = 'officer_account_activation';

function toApplicationSummary(row) {
  return {
    id: Number(row.id),
    fullName: row.full_name,
    email: row.email,
    phone: row.phone,
    officerId: row.officer_id,
    department: row.department,
    district: row.district,
    emailVerified: row.email_verified_at !== null,
    emailVerifiedAt: row.email_verified_at,
    applicationStatus: row.application_status,
    reviewedBy: row.reviewed_by !== null ? Number(row.reviewed_by) : null,
    reviewerName: row.reviewer_name ?? null,
    reviewedAt: row.reviewed_at,
    rejectionReason: row.rejection_reason,
    approvedUserId: row.approved_user_id !== null ? Number(row.approved_user_id) : null,
    previousApplicationId:
      row.previous_application_id !== null ? Number(row.previous_application_id) : null,
    documentCount:
      row.document_count !== undefined ? Number(row.document_count) : undefined,
    createdAt: row.created_at,
    updatedAt: row.updated_at,
  };
}

function toDocumentMetadata(doc) {
  return {
    id: Number(doc.id),
    applicationId: Number(doc.application_id),
    originalFilename: doc.original_filename,
    mimeType: doc.mime_type,
    fileSize: Number(doc.file_size),
    createdAt: doc.created_at,
  };
}

export class OfficerApplicationService {
  constructor({
    env,
    officerAppRepository,
    authRepository,
    auditRepository,
    documentStorage,
    jwtService,
    emailService,
  }) {
    this.env = env;
    this.officerAppRepository = officerAppRepository;
    this.authRepository = authRepository;
    this.auditRepository = auditRepository;
    this.documentStorage = documentStorage;
    this.jwtService = jwtService;
    this.emailService = emailService;
  }

  /**
   * Starts a new officer application (pending_email_verification) and sends a
   * real verification email. Prevents duplicate pending applications and avoids
   * email enumeration.
   */
  async createApplication({
    fullName,
    email,
    phone,
    officerId,
    department,
    district,
    ipAddress,
  }) {
    if (!this.emailService.isConfigured) {
      throw new AppError(
        'Officer application email verification is unavailable because SMTP is not configured.',
        { statusCode: 503, code: 'EMAIL_SERVICE_UNAVAILABLE' }
      );
    }

    const existingPending =
      await this.officerAppRepository.findActiveApplicationByEmail(email);
    if (existingPending) {
      await this.auditRepository.record({
        actorUserId: null,
        action: 'officer_application.create.duplicate_pending_ignored',
        resourceType: 'officer_application',
        resourceId: existingPending.id,
        ipAddress,
      });
      return {
        message:
          'If this email is eligible to start an officer application, a verification link has been sent.',
      };
    }

    const rawToken = generateSecureToken(32);
    const tokenHash = hashPurposeToken(OFFICER_EMAIL_VERIFY_PURPOSE, rawToken);

    await this.officerAppRepository.withTransaction(async (conn) => {
      const applicationId = await this.officerAppRepository.createApplication(
        {
          fullName,
          email,
          phone,
          officerId,
          department,
          district,
          previousApplicationId: null,
        },
        conn
      );

      await this.officerAppRepository.createAppToken(
        {
          applicationId,
          tokenHash,
          ttlMinutes: this.env.EMAIL_TOKEN_TTL_MINUTES,
        },
        conn
      );

      await this.auditRepository.record(
        {
          actorUserId: null,
          action: 'officer_application.created',
          resourceType: 'officer_application',
          resourceId: applicationId,
          ipAddress,
        },
        conn
      );

      await this.emailService.sendOfficerApplicationVerificationEmail({
        to: email,
        fullName,
        rawToken,
        ttlMinutes: this.env.EMAIL_TOKEN_TTL_MINUTES,
      });
    });

    return {
      message:
        'If this email is eligible to start an officer application, a verification link has been sent.',
    };
  }

  /**
   * Redeems ONLY an email-verification token (domain-separated hash), transitions
   * pending_email_verification -> email_verified_draft, and issues a short-lived
   * restricted Applicant JWT bound to that application ID.
   */
  async verifyApplicantEmail({ token, ipAddress }) {
    const tokenHash = hashPurposeToken(OFFICER_EMAIL_VERIFY_PURPOSE, token);

    const application = await this.officerAppRepository.withTransaction(
      async (conn) => {
        const record =
          await this.officerAppRepository.findAppTokenByHashForUpdate(
            tokenHash,
            conn
          );

        if (!record || record.used_at !== null || Number(record.is_expired) === 1) {
          throw new AppError('Verification link is invalid or has expired.', {
            statusCode: 400,
            code: 'INVALID_OR_EXPIRED_TOKEN',
          });
        }

        const appRow = await this.officerAppRepository.findByIdForUpdate(
          record.application_id,
          conn
        );
        if (
          !appRow ||
          appRow.application_status !== 'pending_email_verification'
        ) {
          throw new AppError('Verification link is invalid or has expired.', {
            statusCode: 400,
            code: 'INVALID_OR_EXPIRED_TOKEN',
          });
        }

        await this.officerAppRepository.markAppTokenUsed(record.id, conn);
        await this.officerAppRepository.markApplicationEmailVerified(
          appRow.id,
          conn
        );
        await this.auditRepository.record(
          {
            actorUserId: null,
            action: 'officer_application.email_verified',
            resourceType: 'officer_application',
            resourceId: appRow.id,
            ipAddress,
          },
          conn
        );

        return this.officerAppRepository.findById(appRow.id, conn);
      }
    );

    const applicantToken = await this.jwtService.signApplicantToken({
      applicationId: application.id,
      email: application.email,
    });

    return {
      applicantToken,
      tokenType: 'Bearer',
      application: toApplicationSummary(application),
    };
  }

  /**
   * Non-enumerating resend for pending_email_verification officer applications.
   */
  async resendApplicantVerification({ email, ipAddress }) {
    if (!this.emailService.isConfigured) {
      throw new AppError(
        'Email verification service is unavailable because SMTP is not configured.',
        { statusCode: 503, code: 'EMAIL_SERVICE_UNAVAILABLE' }
      );
    }

    const appRow =
      await this.officerAppRepository.findActiveApplicationByEmail(email);

    if (appRow && appRow.application_status === 'pending_email_verification') {
      const rawToken = generateSecureToken(32);
      const tokenHash = hashPurposeToken(OFFICER_EMAIL_VERIFY_PURPOSE, rawToken);

      await this.officerAppRepository.withTransaction(async (conn) => {
        await this.officerAppRepository.invalidateUnusedAppTokens(appRow.id, conn);
        await this.officerAppRepository.createAppToken(
          {
            applicationId: appRow.id,
            tokenHash,
            ttlMinutes: this.env.EMAIL_TOKEN_TTL_MINUTES,
          },
          conn
        );
        await this.auditRepository.record(
          {
            actorUserId: null,
            action: 'officer_application.verification_resent',
            resourceType: 'officer_application',
            resourceId: appRow.id,
            ipAddress,
          },
          conn
        );

        await this.emailService.sendOfficerApplicationVerificationEmail({
          to: appRow.email,
          fullName: appRow.full_name,
          rawToken,
          ttlMinutes: this.env.EMAIL_TOKEN_TTL_MINUTES,
        });
      });
    }

    return {
      message:
        'If an unverified officer application exists for that email, a new verification link has been sent.',
    };
  }

  /**
   * Sends a separate, purpose-bound status-access token (cannot verify an
   * unverified email) to the latest application for that email.
   */
  async requestStatusAccessLink({ email, ipAddress }) {
    if (!this.emailService.isConfigured) {
      throw new AppError(
        'Status access email service is unavailable because SMTP is not configured.',
        { statusCode: 503, code: 'EMAIL_SERVICE_UNAVAILABLE' }
      );
    }

    const latest =
      await this.officerAppRepository.findLatestApplicationByEmail(email);

    if (latest) {
      const rawToken = generateSecureToken(32);
      const tokenHash = hashPurposeToken(OFFICER_STATUS_ACCESS_PURPOSE, rawToken);

      await this.officerAppRepository.withTransaction(async (conn) => {
        await this.officerAppRepository.createAppToken(
          {
            applicationId: latest.id,
            tokenHash,
            ttlMinutes: this.env.EMAIL_TOKEN_TTL_MINUTES,
          },
          conn
        );
        await this.auditRepository.record(
          {
            actorUserId: null,
            action: 'officer_application.status_link_sent',
            resourceType: 'officer_application',
            resourceId: latest.id,
            ipAddress,
          },
          conn
        );

        await this.emailService.sendOfficerStatusAccessEmail({
          to: latest.email,
          fullName: latest.full_name,
          rawToken,
          ttlMinutes: this.env.EMAIL_TOKEN_TTL_MINUTES,
        });
      });
    }

    return {
      message:
        'If an officer application exists for that email address, a secure status link has been sent.',
    };
  }

  /**
   * Explicit status-link redemption endpoint: redeems ONLY a status-access
   * token (never verifies email) and issues a restricted Applicant JWT.
   */
  async redeemStatusAccessToken({ token, ipAddress }) {
    const tokenHash = hashPurposeToken(OFFICER_STATUS_ACCESS_PURPOSE, token);

    const application = await this.officerAppRepository.withTransaction(
      async (conn) => {
        const record =
          await this.officerAppRepository.findAppTokenByHashForUpdate(
            tokenHash,
            conn
          );

        if (!record || record.used_at !== null || Number(record.is_expired) === 1) {
          throw new AppError('Status access link is invalid or has expired.', {
            statusCode: 400,
            code: 'INVALID_OR_EXPIRED_TOKEN',
          });
        }

        const appRow = await this.officerAppRepository.findById(
          record.application_id,
          conn
        );
        if (!appRow) {
          throw new AppError('Status access link is invalid or has expired.', {
            statusCode: 400,
            code: 'INVALID_OR_EXPIRED_TOKEN',
          });
        }

        await this.officerAppRepository.markAppTokenUsed(record.id, conn);
        await this.auditRepository.record(
          {
            actorUserId: null,
            action: 'officer_application.status_session_issued',
            resourceType: 'officer_application',
            resourceId: appRow.id,
            ipAddress,
          },
          conn
        );

        return appRow;
      }
    );

    const applicantToken = await this.jwtService.signApplicantToken({
      applicationId: application.id,
      email: application.email,
    });

    return {
      applicantToken,
      tokenType: 'Bearer',
      application: toApplicationSummary(application),
    };
  }

  /**
   * Authorized employment proof document upload.
   * Requires verified email (email_verified_draft), validates extension + MIME +
   * binary magic bytes + max file size + max document count, writes to private
   * storage outside htdocs, and deletes orphan files if DB insertion fails.
   */
  async uploadEmploymentProof({ applicationId, applicantEmail, file, ipAddress }) {
    const validated = validateEmploymentProofUpload({
      file,
      maxBytes: this.env.OFFICER_DOCUMENT_MAX_BYTES,
    });

    const appPrecheck = await this.officerAppRepository.findById(applicationId);
    if (!appPrecheck || appPrecheck.email !== applicantEmail) {
      throw new AppError('You do not have permission to access this application.', {
        statusCode: 403,
        code: 'FORBIDDEN',
      });
    }
    if (
      appPrecheck.application_status !== 'email_verified_draft' ||
      appPrecheck.email_verified_at === null
    ) {
      throw new AppError(
        'Document upload requires a verified email address and an active draft application.',
        { statusCode: 403, code: 'EMAIL_VERIFICATION_REQUIRED' }
      );
    }

    const currentCount =
      await this.officerAppRepository.countDocumentsByApplicationId(applicationId);
    if (currentCount >= this.env.OFFICER_MAX_DOCUMENTS_PER_APP) {
      throw new AppError(
        `Maximum of ${this.env.OFFICER_MAX_DOCUMENTS_PER_APP} proof documents per application reached.`,
        { statusCode: 400, code: 'DOCUMENT_LIMIT_EXCEEDED' }
      );
    }

    await this.documentStorage.savePrivateDocument({
      storageKey: validated.storageKey,
      buffer: file.buffer,
    });

    try {
      const inserted = await this.officerAppRepository.withTransaction(
        async (conn) => {
          const lockedApp = await this.officerAppRepository.findByIdForUpdate(
            applicationId,
            conn
          );
          if (
            !lockedApp ||
            lockedApp.email !== applicantEmail ||
            lockedApp.application_status !== 'email_verified_draft' ||
            lockedApp.email_verified_at === null
          ) {
            throw new AppError(
              'Document upload is not permitted for the current application state.',
              { statusCode: 409, code: 'INVALID_APPLICATION_STATE' }
            );
          }

          const lockedCount =
            await this.officerAppRepository.countDocumentsByApplicationId(
              applicationId,
              conn
            );
          if (lockedCount >= this.env.OFFICER_MAX_DOCUMENTS_PER_APP) {
            throw new AppError(
              `Maximum of ${this.env.OFFICER_MAX_DOCUMENTS_PER_APP} proof documents per application reached.`,
              { statusCode: 400, code: 'DOCUMENT_LIMIT_EXCEEDED' }
            );
          }

          const docId = await this.officerAppRepository.insertDocument(
            {
              applicationId,
              originalFilename: validated.originalFilename,
              storageKey: validated.storageKey,
              mimeType: validated.mimeType,
              fileSize: validated.fileSize,
            },
            conn
          );

          await this.auditRepository.record(
            {
              actorUserId: null,
              action: 'officer_application.document_uploaded',
              resourceType: 'officer_application_document',
              resourceId: docId,
              ipAddress,
            },
            conn
          );

          return {
            id: docId,
            applicationId,
            originalFilename: validated.originalFilename,
            mimeType: validated.mimeType,
            fileSize: validated.fileSize,
          };
        }
      );

      return inserted;
    } catch (error) {
      // Safely remove orphan file if DB insert or transaction failed.
      await this.documentStorage.deleteSafely(validated.storageKey);
      throw error;
    }
  }

  /**
   * Final applicant submission: requires email_verified_draft + verified email +
   * at least one uploaded employment proof document.
   */
  async submitApplication({ applicationId, applicantEmail, ipAddress }) {
    const updated = await this.officerAppRepository.withTransaction(
      async (conn) => {
        const lockedApp = await this.officerAppRepository.findByIdForUpdate(
          applicationId,
          conn
        );
        if (!lockedApp || lockedApp.email !== applicantEmail) {
          throw new AppError('You do not have permission to access this application.', {
            statusCode: 403,
            code: 'FORBIDDEN',
          });
        }
        if (
          lockedApp.application_status !== 'email_verified_draft' ||
          lockedApp.email_verified_at === null
        ) {
          throw new AppError(
            'Application must have a verified email and be in draft state before final submission.',
            { statusCode: 409, code: 'INVALID_APPLICATION_STATE' }
          );
        }

        const docCount =
          await this.officerAppRepository.countDocumentsByApplicationId(
            applicationId,
            conn
          );
        if (docCount < 1) {
          throw new AppError(
            'At least one employment proof document is required before final submission.',
            { statusCode: 400, code: 'EMPLOYMENT_PROOF_REQUIRED' }
          );
        }

        await this.officerAppRepository.markApplicationPendingReview(
          applicationId,
          conn
        );
        await this.auditRepository.record(
          {
            actorUserId: null,
            action: 'officer_application.submitted',
            resourceType: 'officer_application',
            resourceId: applicationId,
            ipAddress,
          },
          conn
        );

        return this.officerAppRepository.findById(applicationId, conn);
      }
    );

    return toApplicationSummary(updated);
  }

  /**
   * Returns applicant-scoped status only when authorized by Applicant JWT.
   */
  async getApplicantStatus({ applicationId, applicantEmail }) {
    const appRow = await this.officerAppRepository.findById(applicationId);
    if (!appRow || appRow.email !== applicantEmail) {
      throw new AppError('You do not have permission to access this application.', {
        statusCode: 403,
        code: 'FORBIDDEN',
      });
    }

    const documents =
      await this.officerAppRepository.listDocumentsByApplicationId(applicationId);

    return {
      application: toApplicationSummary(appRow),
      documents: documents.map(toDocumentMetadata),
      canUploadDocuments:
        appRow.application_status === 'email_verified_draft' &&
        appRow.email_verified_at !== null,
      canSubmit:
        appRow.application_status === 'email_verified_draft' &&
        appRow.email_verified_at !== null &&
        documents.length > 0,
      canReapply: appRow.application_status === 'rejected',
    };
  }

  /**
   * Creates a new application linked to a previously rejected application
   * (preserving full history without overwriting the prior decision).
   */
  async reapplyAfterRejection({
    previousApplicationId,
    applicantEmail,
    fullName,
    email,
    phone,
    officerId,
    department,
    district,
    ipAddress,
  }) {
    if (!this.emailService.isConfigured) {
      throw new AppError(
        'Email verification service is unavailable because SMTP is not configured.',
        { statusCode: 503, code: 'EMAIL_SERVICE_UNAVAILABLE' }
      );
    }

    if (email !== applicantEmail) {
      throw new AppError(
        'Reapplication must use the same verified applicant email address.',
        { statusCode: 400, code: 'EMAIL_MISMATCH' }
      );
    }

    const rawToken = generateSecureToken(32);
    const tokenHash = hashPurposeToken(OFFICER_EMAIL_VERIFY_PURPOSE, rawToken);

    await this.officerAppRepository.withTransaction(async (conn) => {
      const previous = await this.officerAppRepository.findByIdForUpdate(
        previousApplicationId,
        conn
      );
      if (!previous || previous.email !== applicantEmail) {
        throw new AppError('You do not have permission to reapply from this record.', {
          statusCode: 403,
          code: 'FORBIDDEN',
        });
      }
      if (previous.application_status !== 'rejected') {
        throw new AppError(
          'Reapplication is permitted only after an application has been rejected.',
          { statusCode: 409, code: 'REAPPLICATION_NOT_ALLOWED' }
        );
      }

      const active =
        await this.officerAppRepository.findActiveApplicationByEmail(email, conn);
      if (active) {
        throw new AppError(
          'An active officer application is already in progress for this email.',
          { statusCode: 409, code: 'DUPLICATE_PENDING_APPLICATION' }
        );
      }

      const newAppId = await this.officerAppRepository.createApplication(
        {
          fullName,
          email,
          phone,
          officerId,
          department,
          district,
          previousApplicationId: previous.id,
        },
        conn
      );

      await this.officerAppRepository.createAppToken(
        {
          applicationId: newAppId,
          tokenHash,
          ttlMinutes: this.env.EMAIL_TOKEN_TTL_MINUTES,
        },
        conn
      );

      await this.auditRepository.record(
        {
          actorUserId: null,
          action: 'officer_application.reapplied',
          resourceType: 'officer_application',
          resourceId: newAppId,
          ipAddress,
        },
        conn
      );

      await this.emailService.sendOfficerApplicationVerificationEmail({
        to: email,
        fullName,
        rawToken,
        ttlMinutes: this.env.EMAIL_TOKEN_TTL_MINUTES,
      });
    });

    return {
      message:
        'New officer application created and verification email sent. Your previous application history has been preserved.',
    };
  }

  // ---- Admin Review & Document Download ----

  async listApplicationsForAdmin({ status, district, search, page, limit }) {
    const { rows, total } = await this.officerAppRepository.listApplications({
      status,
      district,
      search,
      page,
      limit,
    });

    return {
      items: rows.map(toApplicationSummary),
      pagination: {
        page,
        limit,
        total,
        totalPages: Math.ceil(total / limit),
      },
    };
  }

  async getApplicationDetailForAdmin(applicationId) {
    const appRow = await this.officerAppRepository.findById(applicationId);
    if (!appRow) {
      throw new AppError('Officer application not found.', {
        statusCode: 404,
        code: 'APPLICATION_NOT_FOUND',
      });
    }

    const [documents, history] = await Promise.all([
      this.officerAppRepository.listDocumentsByApplicationId(applicationId),
      this.officerAppRepository.getApplicationHistoryChain(
        appRow.previous_application_id
      ),
    ]);

    return {
      application: toApplicationSummary(appRow),
      documents: documents.map(toDocumentMetadata),
      previousHistory: history.map(toApplicationSummary),
    };
  }

  async downloadDocumentForAdmin({ applicationId, documentId, adminUserId, ipAddress }) {
    const doc = await this.officerAppRepository.findDocumentForDownload({
      applicationId,
      documentId,
    });
    if (!doc) {
      throw new AppError('Employment proof document not found.', {
        statusCode: 404,
        code: 'DOCUMENT_NOT_FOUND',
      });
    }

    const buffer = await this.documentStorage.readPrivateDocument(doc.storage_key);

    await this.auditRepository.record({
      actorUserId: adminUserId,
      action: 'officer_application.document_downloaded',
      resourceType: 'officer_application_document',
      resourceId: doc.id,
      ipAddress,
    });

    return {
      buffer,
      mimeType: doc.mime_type,
      originalFilename: doc.original_filename,
      fileSize: Number(doc.file_size),
    };
  }

  /**
   * Transactional administrator review (approve or reject).
   * - Locks application row FOR UPDATE (prevents concurrent/duplicate reviews).
   * - Never silently promotes an existing civilian account (409 EMAIL_CONFLICT).
   * - Commits approval transaction BEFORE sending activation email so delivery
   *   failure can be recovered safely via resend-activation.
   */
  async reviewApplication({
    applicationId,
    adminUserId,
    decision,
    rejectionReason,
    ipAddress,
  }) {
    if (decision === 'reject') {
      const rejected = await this.officerAppRepository.withTransaction(
        async (conn) => {
          const locked = await this.officerAppRepository.findByIdForUpdate(
            applicationId,
            conn
          );
          if (!locked) {
            throw new AppError('Officer application not found.', {
              statusCode: 404,
              code: 'APPLICATION_NOT_FOUND',
            });
          }
          if (locked.application_status !== 'pending_review') {
            throw new AppError(
              `Application cannot be reviewed from status '${locked.application_status}'.`,
              { statusCode: 409, code: 'INVALID_APPLICATION_STATE' }
            );
          }

          await this.officerAppRepository.markApplicationRejected(
            {
              applicationId,
              reviewedBy: adminUserId,
              rejectionReason: rejectionReason.trim(),
            },
            conn
          );

          await this.auditRepository.record(
            {
              actorUserId: adminUserId,
              action: 'officer_application.rejected',
              resourceType: 'officer_application',
              resourceId: applicationId,
              ipAddress,
            },
            conn
          );

          return this.officerAppRepository.findById(applicationId, conn);
        }
      );

      return {
        application: toApplicationSummary(rejected),
        activationEmailSent: false,
      };
    }

    // ---- Approval Transaction ----
    const rawActivationToken = generateSecureToken(32);
    const activationTokenHash = hashToken(rawActivationToken);
    const ttlMinutes = this.env.OFFICER_ACTIVATION_TTL_HOURS * 60;

    const approvalOutcome = await this.officerAppRepository.withTransaction(
      async (conn) => {
        const locked = await this.officerAppRepository.findByIdForUpdate(
          applicationId,
          conn
        );
        if (!locked) {
          throw new AppError('Officer application not found.', {
            statusCode: 404,
            code: 'APPLICATION_NOT_FOUND',
          });
        }
        if (locked.application_status !== 'pending_review') {
          throw new AppError(
            `Application cannot be approved from status '${locked.application_status}'.`,
            { statusCode: 409, code: 'INVALID_APPLICATION_STATE' }
          );
        }
        if (locked.email_verified_at === null) {
          throw new AppError(
            'Applicant email must be verified before approval.',
            { statusCode: 409, code: 'EMAIL_NOT_VERIFIED' }
          );
        }

        const docCount =
          await this.officerAppRepository.countDocumentsByApplicationId(
            applicationId,
            conn
          );
        if (docCount < 1) {
          throw new AppError(
            'At least one employment proof document is required before approval.',
            { statusCode: 409, code: 'EMPLOYMENT_PROOF_REQUIRED' }
          );
        }

        // Conflict check: NEVER silently promote an existing civilian/user account.
        const existingUser =
          await this.officerAppRepository.findUserByEmailForUpdate(
            locked.email,
            conn
          );
        if (existingUser) {
          return {
            conflict: true,
            existingRole: existingUser.role_name,
            applicationId: locked.id,
          };
        }

        const officerRole = await this.authRepository.getRoleByName(
          'officer',
          conn
        );
        if (!officerRole) {
          throw new AppError('Required officer role reference is missing.', {
            statusCode: 500,
            code: 'CONFIGURATION_ERROR',
          });
        }

        const approvedUserId =
          await this.officerAppRepository.createPendingActivationOfficerUser(
            {
              roleId: officerRole.id,
              fullName: locked.full_name,
              email: locked.email,
              phone: locked.phone,
              emailVerifiedAt: locked.email_verified_at,
            },
            conn
          );

        await this.officerAppRepository.markApplicationApproved(
          {
            applicationId: locked.id,
            reviewedBy: adminUserId,
            approvedUserId,
          },
          conn
        );

        await this.authRepository.createActivationToken(
          {
            userId: approvedUserId,
            tokenHash: activationTokenHash,
            purpose: OFFICER_ACTIVATION_PURPOSE,
            ttlMinutes,
          },
          conn
        );

        await this.auditRepository.record(
          {
            actorUserId: adminUserId,
            action: 'officer_application.approved',
            resourceType: 'officer_application',
            resourceId: locked.id,
            ipAddress,
          },
          conn
        );

        const refreshed = await this.officerAppRepository.findById(
          locked.id,
          conn
        );
        return {
          conflict: false,
          application: refreshed,
        };
      }
    );

    if (approvalOutcome.conflict) {
      await this.auditRepository.record({
        actorUserId: adminUserId,
        action: 'officer_application.approve.email_conflict',
        resourceType: 'officer_application',
        resourceId: approvalOutcome.applicationId,
        ipAddress,
      });
      throw new AppError(
        `An existing ${approvalOutcome.existingRole} account already uses this email address. Automatic role promotion is forbidden; resolve this conflict manually.`,
        { statusCode: 409, code: 'EMAIL_CONFLICT' }
      );
    }

    // Send activation email AFTER transaction commits so SMTP failure never
    // corrupts the approval and can be safely recovered via resend-activation.
    let activationEmailSent = true;
    let emailErrorCode = null;
    try {
      await this.emailService.sendOfficerActivationEmail({
        to: approvalOutcome.application.email,
        fullName: approvalOutcome.application.full_name,
        rawToken: rawActivationToken,
        ttlHours: this.env.OFFICER_ACTIVATION_TTL_HOURS,
      });
    } catch (err) {
      activationEmailSent = false;
      emailErrorCode = err?.code || 'EMAIL_DELIVERY_FAILED';
      await this.auditRepository.record({
        actorUserId: adminUserId,
        action: 'officer_application.activation_email_failed',
        resourceType: 'officer_application',
        resourceId: approvalOutcome.application.id,
        ipAddress,
      });
    }

    return {
      application: toApplicationSummary(approvalOutcome.application),
      activationEmailSent,
      emailErrorCode,
    };
  }

  /**
   * Safe resend flow for approved officers awaiting activation.
   */
  async resendOfficerActivationEmail({ applicationId, adminUserId, ipAddress }) {
    if (!this.emailService.isConfigured) {
      throw new AppError(
        'Activation email cannot be sent because SMTP is not configured.',
        { statusCode: 503, code: 'EMAIL_SERVICE_UNAVAILABLE' }
      );
    }

    const rawActivationToken = generateSecureToken(32);
    const activationTokenHash = hashToken(rawActivationToken);
    const ttlMinutes = this.env.OFFICER_ACTIVATION_TTL_HOURS * 60;

    const target = await this.officerAppRepository.withTransaction(
      async (conn) => {
        const appRow = await this.officerAppRepository.findByIdForUpdate(
          applicationId,
          conn
        );
        if (!appRow) {
          throw new AppError('Officer application not found.', {
            statusCode: 404,
            code: 'APPLICATION_NOT_FOUND',
          });
        }
        if (
          appRow.application_status !== 'approved' ||
          !appRow.approved_user_id
        ) {
          throw new AppError(
            'Activation email can only be resent for approved officer applications.',
            { statusCode: 409, code: 'INVALID_APPLICATION_STATE' }
          );
        }

        const user = await this.authRepository.findUserById(
          appRow.approved_user_id,
          conn
        );
        if (
          !user ||
          user.role_name !== 'officer' ||
          user.account_status !== 'pending_activation'
        ) {
          throw new AppError(
            'Officer account is already active or not eligible for activation resend.',
            { statusCode: 409, code: 'ACCOUNT_NOT_PENDING_ACTIVATION' }
          );
        }

        await this.authRepository.invalidateUnusedActivationTokens(
          { userId: user.id, purpose: OFFICER_ACTIVATION_PURPOSE },
          conn
        );
        await this.authRepository.createActivationToken(
          {
            userId: user.id,
            tokenHash: activationTokenHash,
            purpose: OFFICER_ACTIVATION_PURPOSE,
            ttlMinutes,
          },
          conn
        );
        await this.auditRepository.record(
          {
            actorUserId: adminUserId,
            action: 'officer_application.activation_email_resent',
            resourceType: 'officer_application',
            resourceId: appRow.id,
            ipAddress,
          },
          conn
        );

        return { email: user.email, fullName: user.full_name };
      }
    );

    await this.emailService.sendOfficerActivationEmail({
      to: target.email,
      fullName: target.fullName,
      rawToken: rawActivationToken,
      ttlHours: this.env.OFFICER_ACTIVATION_TTL_HOURS,
    });

    return {
      message: 'A new officer account activation link has been sent.',
    };
  }

  /**
   * POST /api/auth/activate-officer
   * Strictly enforces:
   * - valid single-use unexpired officer_account_activation token
   * - user has officer role, pending_activation status, verified email
   * - linked officer_applications row is approved with verified email & reviewer
   */
  async activateOfficerAccount({ token, newPassword, ipAddress }) {
    const tokenHash = hashToken(token);
    const passwordHash = await hashPassword(newPassword);

    await this.officerAppRepository.withTransaction(async (conn) => {
      const record = await this.authRepository.findActivationTokenForUpdate(
        { tokenHash, purpose: OFFICER_ACTIVATION_PURPOSE },
        conn
      );

      if (!record || record.used_at !== null || Number(record.is_expired) === 1) {
        throw new AppError('Officer activation link is invalid or has expired.', {
          statusCode: 400,
          code: 'INVALID_OR_EXPIRED_TOKEN',
        });
      }

      const user = await this.authRepository.findUserById(record.user_id, conn);
      const approvedApp =
        await this.officerAppRepository.findApprovedByUserIdForUpdate(
          record.user_id,
          conn
        );

      if (
        !user ||
        user.role_name !== 'officer' ||
        user.account_status !== 'pending_activation' ||
        user.email_verified_at === null ||
        !approvedApp ||
        approvedApp.application_status !== 'approved' ||
        approvedApp.email_verified_at === null ||
        approvedApp.reviewed_by === null
      ) {
        throw new AppError(
          'Officer account is not eligible for activation.',
          { statusCode: 400, code: 'ACTIVATION_NOT_ELIGIBLE' }
        );
      }

      await this.authRepository.markActivationTokenUsed(record.id, conn);
      await this.officerAppRepository.activateOfficerUser(
        { userId: user.id, passwordHash },
        conn
      );
      await this.auditRepository.record(
        {
          actorUserId: user.id,
          action: 'auth.officer.activated',
          resourceType: 'user',
          resourceId: user.id,
          ipAddress,
        },
        conn
      );
    });

    return {
      message:
        'Officer account activated successfully. You may now sign in on the DMEAS mobile app.',
    };
  }
}
