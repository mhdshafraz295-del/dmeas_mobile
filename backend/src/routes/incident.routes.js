import { Router } from 'express';
import { requireRoles } from '../middleware/authenticate.js';
import { validateRequest } from '../middleware/validateRequest.js';
import {
  createIncidentBodySchema,
  incidentIdParamsSchema,
  listIncidentsQuerySchema,
  updateIncidentStatusBodySchema,
  updateLocationBodySchema,
} from '../validators/incident.validators.js';

export function createIncidentRouter({
  incidentController,
  authenticate,
  uploadIncidentPhoto,
}) {
  const router = Router();
  const requireAnyAuthenticated = requireRoles('admin', 'officer', 'civilian');
  const requireReviewer = requireRoles('admin', 'officer');

  router.use(authenticate);

  router.get(
    '/',
    requireAnyAuthenticated,
    validateRequest({ query: listIncidentsQuerySchema }),
    incidentController.listIncidents
  );

  router.get(
    '/:id',
    requireAnyAuthenticated,
    validateRequest({ params: incidentIdParamsSchema }),
    incidentController.getIncidentById
  );

  router.post(
    '/',
    requireAnyAuthenticated,
    uploadIncidentPhoto,
    validateRequest({ body: createIncidentBodySchema }),
    incidentController.createIncident
  );

  router.patch(
    '/:id/status',
    requireReviewer,
    validateRequest({
      params: incidentIdParamsSchema,
      body: updateIncidentStatusBodySchema,
    }),
    incidentController.updateIncidentStatus
  );

  router.patch(
    '/:id/reporter-location',
    requireAnyAuthenticated,
    validateRequest({
      params: incidentIdParamsSchema,
      body: updateLocationBodySchema,
    }),
    incidentController.updateReporterLocation
  );

  router.patch(
    '/:id/responder-location',
    requireReviewer,
    validateRequest({
      params: incidentIdParamsSchema,
      body: updateLocationBodySchema,
    }),
    incidentController.updateResponderLocation
  );

  router.delete(
    '/:id',
    requireAnyAuthenticated,
    validateRequest({ params: incidentIdParamsSchema }),
    incidentController.deleteIncident
  );

  return router;
}
