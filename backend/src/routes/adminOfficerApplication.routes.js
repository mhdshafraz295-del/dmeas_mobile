import { Router } from 'express';
import { requireRoles } from '../middleware/authenticate.js';
import { validateRequest } from '../middleware/validateRequest.js';
import {
  applicationDocumentParamsSchema,
  applicationIdParamsSchema,
  listOfficerApplicationsQuerySchema,
  reviewOfficerApplicationBodySchema,
} from '../validators/officerApplication.validators.js';

export function createAdminOfficerApplicationRouter({
  officerApplicationController,
  authenticate,
}) {
  const router = Router();
  const requireAdmin = requireRoles('admin');

  router.use(authenticate, requireAdmin);

  router.get(
    '/',
    validateRequest({ query: listOfficerApplicationsQuerySchema }),
    officerApplicationController.listForAdmin
  );

  router.get(
    '/:id',
    validateRequest({ params: applicationIdParamsSchema }),
    officerApplicationController.getDetailForAdmin
  );

  router.get(
    '/:id/documents/:documentId',
    validateRequest({ params: applicationDocumentParamsSchema }),
    officerApplicationController.downloadDocumentForAdmin
  );

  router.patch(
    '/:id/review',
    validateRequest({
      params: applicationIdParamsSchema,
      body: reviewOfficerApplicationBodySchema,
    }),
    officerApplicationController.reviewForAdmin
  );

  router.post(
    '/:id/resend-activation',
    validateRequest({ params: applicationIdParamsSchema }),
    officerApplicationController.resendActivationForAdmin
  );

  return router;
}
