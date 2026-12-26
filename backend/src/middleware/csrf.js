import { AppError } from '../utils/appError.js';
import { timingSafeStringEqual } from '../utils/crypto.js';

export const ADMIN_REFRESH_COOKIE_NAME = 'dmeas_admin_refresh';
export const ADMIN_CSRF_COOKIE_NAME = 'dmeas_admin_csrf';
export const CSRF_HEADER_NAME = 'x-csrf-token';

/**
 * Verifies Double-Submit CSRF token and Origin allowlist whenever an endpoint
 * authenticates an administrator session via HttpOnly cookie.
 */
export function assertValidAdminCsrf(req, allowedOriginsSet) {
  const origin = req.headers.origin;
  if (origin && !allowedOriginsSet.has(origin)) {
    throw new AppError('Request origin is not permitted.', {
      statusCode: 403,
      code: 'CSRF_ORIGIN_DENIED',
    });
  }

  const cookieToken = req.cookies?.[ADMIN_CSRF_COOKIE_NAME];
  const headerToken = req.headers[CSRF_HEADER_NAME];

  if (
    typeof cookieToken !== 'string' ||
    cookieToken.length < 32 ||
    typeof headerToken !== 'string' ||
    !timingSafeStringEqual(cookieToken, headerToken)
  ) {
    throw new AppError('Invalid or missing CSRF token.', {
      statusCode: 403,
      code: 'CSRF_TOKEN_INVALID',
    });
  }
}
