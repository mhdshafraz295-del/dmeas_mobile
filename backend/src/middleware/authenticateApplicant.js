import { AppError } from '../utils/appError.js';

/**
 * Authorizes an officer applicant using a short-lived signed Applicant JWT
 * (aud = 'dmeas-applicant') issued ONLY after email or status-link verification.
 *
 * Strictly enforces req.params.id === claims.applicationId so application
 * details can NEVER be accessed via numeric ID alone.
 */
export function createAuthenticateApplicantMiddleware({ jwtService }) {
  return async (req, res, next) => {
    const header = req.headers.authorization;
    if (!header || !header.startsWith('Bearer ')) {
      return next(
        new AppError('Applicant verification token is required.', {
          statusCode: 401,
          code: 'APPLICANT_AUTH_REQUIRED',
        })
      );
    }

    const rawToken = header.slice('Bearer '.length).trim();
    if (!rawToken) {
      return next(
        new AppError('Applicant verification token is required.', {
          statusCode: 401,
          code: 'APPLICANT_AUTH_REQUIRED',
        })
      );
    }

    let claims;
    try {
      claims = await jwtService.verifyApplicantToken(rawToken);
    } catch {
      return next(
        new AppError('Applicant access token is invalid or has expired.', {
          statusCode: 401,
          code: 'INVALID_APPLICANT_TOKEN',
        })
      );
    }

    const requestedId = Number(req.params.id);
    if (!Number.isInteger(requestedId) || requestedId !== claims.applicationId) {
      return next(
        new AppError('You do not have permission to access this application.', {
          statusCode: 403,
          code: 'FORBIDDEN',
        })
      );
    }

    req.applicantAuth = Object.freeze({
      applicationId: claims.applicationId,
      email: claims.email,
    });

    return next();
  };
}
