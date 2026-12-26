import { AppError } from '../utils/appError.js';
import { CLIENT_AUDIENCE } from '../utils/jwt.js';

/**
 * Verifies Bearer JWT signature, allowed algorithm, expiry, issuer, audience,
 * active DB session, and current user account status & role.
 */
export function createAuthenticateMiddleware({ jwtService, authRepository }) {
  return async (req, res, next) => {
    const authHeader = req.headers.authorization;
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
      return next(
        new AppError('Authentication required.', {
          statusCode: 401,
          code: 'UNAUTHORIZED',
        })
      );
    }

    const rawJwt = authHeader.slice('Bearer '.length).trim();
    if (!rawJwt) {
      return next(
        new AppError('Authentication required.', {
          statusCode: 401,
          code: 'UNAUTHORIZED',
        })
      );
    }

    let claims;
    try {
      claims = await jwtService.verifyAccessToken(rawJwt);
    } catch {
      return next(
        new AppError('Access token is invalid or has expired.', {
          statusCode: 401,
          code: 'INVALID_ACCESS_TOKEN',
        })
      );
    }

    // Enforce clientType / audience / role binding.
    if (
      (claims.clientType === 'admin' &&
        (claims.audience !== CLIENT_AUDIENCE.admin || claims.role !== 'admin')) ||
      (claims.clientType === 'mobile' &&
        (claims.audience !== CLIENT_AUDIENCE.mobile ||
          (claims.role !== 'civilian' && claims.role !== 'officer')))
    ) {
      return next(
        new AppError('Access token is invalid or has expired.', {
          statusCode: 401,
          code: 'INVALID_ACCESS_TOKEN',
        })
      );
    }

    // Recheck active session and live user status/role from database.
    const [session, user] = await Promise.all([
      authRepository.findActiveSessionById({
        sessionId: claims.sessionId,
        userId: claims.userId,
      }),
      authRepository.findUserById(claims.userId),
    ]);

    if (
      !session ||
      !user ||
      user.account_status !== 'active' ||
      user.email_verified_at === null ||
      user.role_name !== claims.role
    ) {
      return next(
        new AppError('Session is no longer valid. Please sign in again.', {
          statusCode: 401,
          code: 'SESSION_INVALID',
        })
      );
    }

    req.auth = Object.freeze({
      userId: Number(user.id),
      role: user.role_name,
      sessionId: Number(session.id),
      clientType: claims.clientType,
    });

    return next();
  };
}

/**
 * Role-based authorization middleware (RBAC).
 */
export function requireRoles(...allowedRoles) {
  const allowed = new Set(allowedRoles);
  return (req, res, next) => {
    if (!req.auth) {
      return next(
        new AppError('Authentication required.', {
          statusCode: 401,
          code: 'UNAUTHORIZED',
        })
      );
    }
    if (!allowed.has(req.auth.role)) {
      return next(
        new AppError('You do not have permission to access this resource.', {
          statusCode: 403,
          code: 'FORBIDDEN',
        })
      );
    }
    return next();
  };
}
