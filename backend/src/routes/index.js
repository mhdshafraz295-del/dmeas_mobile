import { Router } from 'express';
import { createAdminAuditLogRouter } from './adminAuditLog.routes.js';
import { createAdminOfficerApplicationRouter } from './adminOfficerApplication.routes.js';
import { createAlertRouter } from './alert.routes.js';
import { createAnalyticsRouter } from './analytics.routes.js';
import { createAuthorityDispatchRouter } from './authorityDispatch.routes.js';
import { createAuthRouter } from './auth.routes.js';
import { createHealthRouter } from './health.routes.js';
import { createIncidentRouter } from './incident.routes.js';
import { createGisRouter } from './gis.routes.js';
import { createOfficerApplicationRouter } from './officerApplication.routes.js';
import { createUserRouter } from './user.routes.js';

export function createApiRouter({
  healthController,
  authController,
  userController,
  userAdminController,
  officerApplicationController,
  auditLogController,
  alertController,
  analyticsController,
  incidentController,
  authorityDispatchController,
  gisController,
  authenticate,
  authenticateApplicant,
  uploadDocument,
  uploadIncidentPhoto,
  authRateLimiters,
}) {
  const router = Router();
  router.use('/health', createHealthRouter(healthController));
  router.use(
    '/auth',
    createAuthRouter({
      authController,
      officerApplicationController,
      authenticate,
      authRateLimiters,
    })
  );
  router.use(
    '/users',
    createUserRouter({
      userController,
      userAdminController,
      authenticate,
      authRateLimiters,
    })
  );
  router.use(
    '/officer-applications',
    createOfficerApplicationRouter({
      officerApplicationController,
      authenticateApplicant,
      uploadDocument,
      authRateLimiters,
    })
  );
  router.use(
    '/admin/officer-applications',
    createAdminOfficerApplicationRouter({
      officerApplicationController,
      authenticate,
    })
  );
  router.use(
    '/admin/audit-logs',
    createAdminAuditLogRouter({
      auditLogController,
      authenticate,
    })
  );
  router.use(
    '/alerts',
    createAlertRouter({
      alertController,
      authenticate,
    })
  );
  router.use('/analytics', createAnalyticsRouter({ controller: analyticsController, authenticate }));
  router.use(
    '/incidents',
    createIncidentRouter({
      incidentController,
      authenticate,
      uploadIncidentPhoto,
    })
  );
  router.use('/module3', createAuthorityDispatchRouter({ controller: authorityDispatchController, authenticate }));
  router.use('/gis', createGisRouter({ controller: gisController, authenticate }));
  return router;
}
