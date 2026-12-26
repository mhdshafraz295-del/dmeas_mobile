import { Router } from 'express';
import { validateRequest } from '../middleware/validateRequest.js';
import {
  applicationIdParamsSchema,
  createOfficerApplicationBodySchema,
  officerEmailOnlyBodySchema,
  officerEmailTokenBodySchema,
} from '../validators/officerApplication.validators.js';

export function createOfficerApplicationRouter({
  officerApplicationController,
  authenticateApplicant,
  uploadDocument,
  authRateLimiters,
}) {
  const router = Router();

  // Public application start & verification
  router.post(
    '/',
    authRateLimiters.register,
    validateRequest({ body: createOfficerApplicationBodySchema }),
    officerApplicationController.create
  );

  router.post(
    '/verify-email',
    authRateLimiters.tokenAction,
    validateRequest({ body: officerEmailTokenBodySchema }),
    officerApplicationController.verifyEmail
  );

  router.post(
    '/resend-verification',
    authRateLimiters.emailAction,
    validateRequest({ body: officerEmailOnlyBodySchema }),
    officerApplicationController.resendVerification
  );

  // Separate status-access link request & explicit redemption endpoint
  router.post(
    '/status-link',
    authRateLimiters.emailAction,
    validateRequest({ body: officerEmailOnlyBodySchema }),
    officerApplicationController.requestStatusLink
  );

  router.post(
    '/status-session',
    authRateLimiters.tokenAction,
    validateRequest({ body: officerEmailTokenBodySchema }),
    officerApplicationController.redeemStatusSession
  );

  // Applicant-authorized routes (NEVER accessible by numeric ID alone)
  router.post(
    '/:id/documents',
    authRateLimiters.documentUpload,
    validateRequest({ params: applicationIdParamsSchema }),
    authenticateApplicant,
    uploadDocument,
    officerApplicationController.uploadDocument
  );

  router.post(
    '/:id/submit',
    authRateLimiters.tokenAction,
    validateRequest({ params: applicationIdParamsSchema }),
    authenticateApplicant,
    officerApplicationController.submit
  );

  router.get(
    '/:id/status',
    authRateLimiters.tokenAction,
    validateRequest({ params: applicationIdParamsSchema }),
    authenticateApplicant,
    officerApplicationController.getApplicantStatus
  );

  router.post(
    '/:id/reapply',
    authRateLimiters.register,
    validateRequest({
      params: applicationIdParamsSchema,
      body: createOfficerApplicationBodySchema,
    }),
    authenticateApplicant,
    officerApplicationController.reapply
  );

  return router;
}
