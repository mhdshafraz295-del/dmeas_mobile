import { Router } from 'express';
import { requireRoles } from '../middleware/authenticate.js';
import { validateRequest } from '../middleware/validateRequest.js';
import {
  changePasswordBodySchema,
  updateProfileBodySchema,
} from '../validators/auth.validators.js';
import {
  createUserBodySchema,
  listUsersQuerySchema,
  updateUserBodySchema,
  updateUserStatusBodySchema,
  userIdParamsSchema,
} from '../validators/userAdmin.validators.js';

export function createUserRouter({
  userController,
  userAdminController,
  authenticate,
  authRateLimiters,
}) {
  const router = Router();
  const requireAdmin = requireRoles('admin');

  // Self-service authenticated profile endpoints
  router.get('/me', authenticate, userController.getMe);

  router.patch(
    '/me',
    authenticate,
    validateRequest({ body: updateProfileBodySchema }),
    userController.updateMe
  );

  router.patch(
    '/me/password',
    authenticate,
    ...(authRateLimiters?.passwordChange
      ? [authRateLimiters.passwordChange]
      : []),
    validateRequest({ body: changePasswordBodySchema }),
    userController.changeMyPassword
  );

  router.post(
    '/me/sessions/revoke-others',
    authenticate,
    userController.revokeOtherSessions
  );

  // Admin-only user management endpoints
  router.get(
    '/',
    authenticate,
    requireAdmin,
    validateRequest({ query: listUsersQuerySchema }),
    userAdminController.listUsers
  );

  router.post(
    '/',
    authenticate,
    requireAdmin,
    validateRequest({ body: createUserBodySchema }),
    userAdminController.createUser
  );

  router.patch(
    '/:id',
    authenticate,
    requireAdmin,
    validateRequest({
      params: userIdParamsSchema,
      body: updateUserBodySchema,
    }),
    userAdminController.updateUser
  );

  router.patch(
    '/:id/status',
    authenticate,
    requireAdmin,
    validateRequest({
      params: userIdParamsSchema,
      body: updateUserStatusBodySchema,
    }),
    userAdminController.updateUserStatus
  );

  router.delete(
    '/:id',
    authenticate,
    requireAdmin,
    validateRequest({ params: userIdParamsSchema }),
    userAdminController.deleteUser
  );

  return router;
}
