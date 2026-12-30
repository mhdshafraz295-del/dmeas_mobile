import { Router } from 'express';
import { requireRoles } from '../middleware/authenticate.js';
import { validateRequest } from '../middleware/validateRequest.js';
import { analyticsExportQuerySchema, analyticsQuerySchema } from '../validators/analytics.validators.js';

export function createAnalyticsRouter({ controller, authenticate }) {
  const router = Router();
  router.use(authenticate);
  router.get('/export', requireRoles('admin'), validateRequest({ query: analyticsExportQuerySchema }), controller.getExport);
  router.get('/', requireRoles('admin'), validateRequest({ query: analyticsQuerySchema }), controller.getDashboard);
  return router;
}
