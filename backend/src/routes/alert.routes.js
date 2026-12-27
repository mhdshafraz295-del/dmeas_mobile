import { Router } from 'express';
import { requireRoles } from '../middleware/authenticate.js';
import { validateRequest } from '../middleware/validateRequest.js';
import {
  alertIdParamsSchema,
  createAlertBodySchema,
  listAlertsQuerySchema,
  updateAlertStatusBodySchema,
} from '../validators/alert.validators.js';

export function createAlertRouter({ alertController, authenticate }) {
  const router = Router();
  const requireAuthenticatedViewer = requireRoles('admin', 'officer', 'civilian');
  const requireAdminOrOfficer = requireRoles('admin', 'officer');
  const requireCivilianOnly = requireRoles('civilian');
  const requireAdminOnly = requireRoles('admin');

  router.use(authenticate);

  router.get(
    '/',
    requireAuthenticatedViewer,
    validateRequest({ query: listAlertsQuerySchema }),
    alertController.listAlerts
  );

  router.get(
    '/:id',
    requireAuthenticatedViewer,
    validateRequest({ params: alertIdParamsSchema }),
    alertController.getAlertById
  );

  router.post(
    '/',
    requireAdminOrOfficer,
    validateRequest({ body: createAlertBodySchema }),
    alertController.createAlert
  );

  router.post(
    '/:id/safe',
    requireCivilianOnly,
    validateRequest({ params: alertIdParamsSchema }),
    alertController.markAlertSafe
  );

  router.patch(
    '/:id/status',
    requireAdminOrOfficer,
    validateRequest({
      params: alertIdParamsSchema,
      body: updateAlertStatusBodySchema,
    }),
    alertController.updateAlertStatus
  );

  router.delete(
    '/:id',
    requireAdminOnly,
    validateRequest({ params: alertIdParamsSchema }),
    alertController.deleteAlert
  );

  return router;
}
