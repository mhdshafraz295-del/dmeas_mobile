import { Router } from 'express';
import { requireRoles } from '../middleware/authenticate.js';
import { validateRequest } from '../middleware/validateRequest.js';
import {
  exportAuditLogsQuerySchema,
  listAuditLogsQuerySchema,
} from '../validators/auditLog.validators.js';

export function createAdminAuditLogRouter({
  auditLogController,
  authenticate,
}) {
  const router = Router();
  const requireAdmin = requireRoles('admin');

  router.use(authenticate, requireAdmin);

  router.get(
    '/export',
    validateRequest({ query: exportAuditLogsQuerySchema }),
    auditLogController.exportForAdmin
  );

  router.get(
    '/',
    validateRequest({ query: listAuditLogsQuerySchema }),
    auditLogController.listForAdmin
  );

  return router;
}
