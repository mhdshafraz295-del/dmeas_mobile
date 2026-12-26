import { sendError } from '../utils/apiResponse.js';
import { AppError } from '../utils/appError.js';

export function notFoundHandler(req, res) {
  return sendError(res, {
    statusCode: 404,
    code: 'NOT_FOUND',
    message: 'The requested API resource does not exist.',
  });
}

/**
 * Centralized error handler. Never leaks stack traces, SQL queries, or
 * database credentials in API responses.
 */
export function errorHandler(err, req, res, _next) {
  if (err instanceof AppError) {
    return sendError(res, {
      statusCode: err.statusCode,
      code: err.code,
      message: err.message,
      details: err.details,
    });
  }

  // Handle malformed JSON bodies cleanly without leaking parser internals.
  if (err?.type === 'entity.parse.failed' || (err instanceof SyntaxError && err.status === 400)) {
    return sendError(res, {
      statusCode: 400,
      code: 'INVALID_JSON',
      message: 'Request body contains malformed JSON.',
    });
  }

  // Handle oversized request payloads cleanly.
  if (err?.type === 'entity.too.large' || err?.status === 413) {
    return sendError(res, {
      statusCode: 413,
      code: 'PAYLOAD_TOO_LARGE',
      message: 'Request payload exceeds the maximum allowed size.',
    });
  }

  // Handle explicit CORS denials.
  if (err?.code === 'CORS_ORIGIN_DENIED') {
    return sendError(res, {
      statusCode: 403,
      code: 'CORS_ORIGIN_DENIED',
      message: 'Origin is not permitted by CORS policy.',
    });
  }

  console.error('[API ERROR]', req.method, req.originalUrl, err);

  return sendError(res, {
    statusCode: 500,
    code: 'INTERNAL_ERROR',
    message: 'An unexpected server error occurred.',
  });
}
