import { Router } from 'express';
import { requireRoles } from '../middleware/authenticate.js';
import { validateRequest } from '../middleware/validateRequest.js';
import {
  assignTeamBodySchema, assignmentParamsSchema, assignmentStatusBodySchema,
  authorityParamsSchema, authorityResponseBodySchema, coordinationIdParamsSchema,
  coordinationListQuerySchema, escalationBodySchema, escalationParamsSchema,
  escalationStatusBodySchema, forwardIncidentBodySchema, notificationParamsSchema,
  saveAuthorityBodySchema, saveTeamBodySchema,
} from '../validators/authorityDispatch.validators.js';

export function createAuthorityDispatchRouter({ controller, authenticate }) {
  const router = Router();
  const viewer = requireRoles('admin', 'officer');
  const admin = requireRoles('admin');
  router.use(authenticate);

  router.get('/incidents', viewer, validateRequest({ query: coordinationListQuerySchema }), controller.listIncidents);
  router.get('/incidents/:id', viewer, validateRequest({ params: coordinationIdParamsSchema }), controller.getIncident);
  router.post('/incidents/:id/route', viewer, validateRequest({ params: coordinationIdParamsSchema }), controller.routeIncident);
  router.post('/incidents/:id/forward', viewer, validateRequest({ params: coordinationIdParamsSchema, body: forwardIncidentBodySchema }), controller.forwardIncident);
  router.post('/incidents/:id/authorities/:authorityId/respond', viewer, validateRequest({ params: coordinationIdParamsSchema.merge(authorityParamsSchema), body: authorityResponseBodySchema }), controller.respondToNotification);
  router.post('/incidents/:id/notifications/:notificationId/retry', viewer, validateRequest({ params: coordinationIdParamsSchema.merge(notificationParamsSchema) }), controller.retryNotification);
  router.post('/incidents/:id/assignments', viewer, validateRequest({ params: coordinationIdParamsSchema, body: assignTeamBodySchema }), controller.assignTeam);
  router.patch('/assignments/:assignmentId/status', viewer, validateRequest({ params: assignmentParamsSchema, body: assignmentStatusBodySchema }), controller.updateAssignment);
  router.post('/incidents/:id/escalations', viewer, validateRequest({ params: coordinationIdParamsSchema, body: escalationBodySchema }), controller.createEscalation);
  router.patch('/escalations/:escalationId/status', viewer, validateRequest({ params: escalationParamsSchema, body: escalationStatusBodySchema }), controller.updateEscalation);

  router.get('/authorities', viewer, controller.listAuthorities);
  router.post('/authorities', admin, validateRequest({ body: saveAuthorityBodySchema }), controller.createAuthority);
  router.patch('/authorities/:id', admin, validateRequest({ params: coordinationIdParamsSchema, body: saveAuthorityBodySchema }), controller.updateAuthority);
  router.get('/teams', viewer, controller.listTeams);
  router.post('/teams', admin, validateRequest({ body: saveTeamBodySchema }), controller.createTeam);
  router.patch('/teams/:id', admin, validateRequest({ params: coordinationIdParamsSchema, body: saveTeamBodySchema }), controller.updateTeam);
  return router;
}
