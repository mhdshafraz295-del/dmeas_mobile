import rateLimit from 'express-rate-limit';

const LOCALHOST_IPS = new Set(['127.0.0.1', '::1', '::ffff:127.0.0.1']);

function isLocalhostRequest(req) {
  const ip = req.ip || req.socket?.remoteAddress || '';
  return LOCALHOST_IPS.has(ip);
}

function buildLimiter({
  windowMs,
  limit,
  message,
  skipSuccessfulRequests = false,
  skipLocalhostInDev = false,
}) {
  return rateLimit({
    windowMs,
    limit,
    skipSuccessfulRequests,
    skip: skipLocalhostInDev ? (req) => isLocalhostRequest(req) : undefined,
    standardHeaders: 'draft-8',
    legacyHeaders: false,
    handler: (req, res) => {
      res.status(429).json({
        success: false,
        error: {
          code: 'RATE_LIMIT_EXCEEDED',
          message,
        },
        timestamp: new Date().toISOString(),
      });
    },
  });
}

export function createApiRateLimiter({
  windowMs = 15 * 60 * 1000,
  limit,
  isProduction = process.env.NODE_ENV === 'production',
} = {}) {
  const hasExplicitLimit = typeof limit === 'number';
  const resolvedLimit = hasExplicitLimit ? limit : isProduction ? 120 : 1000;

  return buildLimiter({
    windowMs,
    limit: resolvedLimit,
    skipLocalhostInDev: !isProduction && !hasExplicitLimit,
    message: 'Too many requests. Please try again later.',
  });
}

export function createAuthRateLimiters({
  disabled = false,
  isProduction = process.env.NODE_ENV === 'production',
} = {}) {
  const highLimit = 10000;
  const skipLocalhostInDev = !isProduction && !disabled;

  return {
    login: buildLimiter({
      windowMs: 15 * 60 * 1000,
      limit: disabled ? highLimit : isProduction ? 10 : 200,
      skipSuccessfulRequests: true,
      skipLocalhostInDev,
      message: 'Too many sign-in attempts. Please wait before trying again.',
    }),
    passwordChange: buildLimiter({
      windowMs: 15 * 60 * 1000,
      limit: disabled ? highLimit : isProduction ? 5 : 50,
      skipLocalhostInDev,
      message:
        'Too many password change attempts. Please wait 15 minutes before trying again.',
    }),
    register: buildLimiter({
      windowMs: 60 * 60 * 1000,
      limit: disabled ? highLimit : isProduction ? 10 : 100,
      skipLocalhostInDev,
      message: 'Too many registration attempts. Please try again later.',
    }),
    emailAction: buildLimiter({
      windowMs: 15 * 60 * 1000,
      limit: disabled ? highLimit : isProduction ? 6 : 100,
      skipLocalhostInDev,
      message:
        'Too many email verification or reset requests. Please try again later.',
    }),
    tokenAction: buildLimiter({
      windowMs: 15 * 60 * 1000,
      limit: disabled ? highLimit : isProduction ? 30 : 200,
      skipLocalhostInDev,
      message: 'Too many token requests. Please try again later.',
    }),
    documentUpload: buildLimiter({
      windowMs: 15 * 60 * 1000,
      limit: disabled ? highLimit : isProduction ? 10 : 100,
      skipLocalhostInDev,
      message:
        'Too many document upload attempts. Please wait before trying again.',
    }),
  };
}
