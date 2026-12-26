import { Router } from 'express';
import { validateRequest } from '../middleware/validateRequest.js';
import {
  forgotPasswordBodySchema,
  loginBodySchema,
  logoutBodySchema,
  refreshBodySchema,
  registerBodySchema,
  resendVerificationBodySchema,
  resetPasswordBodySchema,
  updateAuthLocationBodySchema,
  verifyEmailBodySchema,
} from '../validators/auth.validators.js';
import { activateOfficerBodySchema } from '../validators/officerApplication.validators.js';

export function createAuthRouter({
  authController,
  officerApplicationController,
  authenticate,
  authRateLimiters,
}) {
  const router = Router();

  router.post(
    '/register',
    authRateLimiters.register,
    validateRequest({ body: registerBodySchema }),
    authController.register
  );

  router.post(
    '/verify-email',
    authRateLimiters.tokenAction,
    validateRequest({ body: verifyEmailBodySchema }),
    authController.verifyEmail
  );

  router.post(
    '/resend-verification',
    authRateLimiters.emailAction,
    validateRequest({ body: resendVerificationBodySchema }),
    authController.resendVerification
  );

  router.post(
    '/login',
    authRateLimiters.login,
    validateRequest({ body: loginBodySchema }),
    authController.loginMobile
  );

  router.post(
    '/admin/login',
    authRateLimiters.login,
    validateRequest({ body: loginBodySchema }),
    authController.loginAdmin
  );

  router.post(
    '/forgot-password',
    authRateLimiters.emailAction,
    validateRequest({ body: forgotPasswordBodySchema }),
    authController.forgotPassword
  );

  router.post(
    '/reset-password',
    authRateLimiters.tokenAction,
    validateRequest({ body: resetPasswordBodySchema }),
    authController.resetPassword
  );

  router.post(
    '/refresh',
    authRateLimiters.tokenAction,
    validateRequest({ body: refreshBodySchema }),
    authController.refresh
  );

  router.post(
    '/logout',
    authRateLimiters.tokenAction,
    validateRequest({ body: logoutBodySchema }),
    authController.logout
  );

  router.post(
    '/activate-officer',
    authRateLimiters.tokenAction,
    validateRequest({ body: activateOfficerBodySchema }),
    officerApplicationController.activateOfficer
  );

  router.patch(
    '/location',
    authenticate,
    validateRequest({ body: updateAuthLocationBodySchema }),
    authController.updateLocation
  );

  return router;
}
