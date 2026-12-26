import { AppError } from '../utils/appError.js';

/**
 * Reusable Zod request validation middleware prepared for Phase 4+ routes.
 */
export function validateRequest({ body, query, params } = {}) {
  return (req, res, next) => {
    const errors = [];

    for (const [segment, schema] of Object.entries({ body, query, params })) {
      if (!schema) {
        continue;
      }
      const parsed = schema.safeParse(req[segment]);
      if (!parsed.success) {
        for (const issue of parsed.error.issues) {
          errors.push({
            location: segment,
            field: issue.path.join('.'),
            message: issue.message,
          });
        }
      } else if (segment === 'query') {
        Object.defineProperty(req, 'query', {
          value: parsed.data,
          configurable: true,
          enumerable: true,
          writable: true,
        });
      } else {
        req[segment] = parsed.data;
      }
    }

    if (errors.length > 0) {
      return next(
        new AppError('Request validation failed.', {
          statusCode: 400,
          code: 'VALIDATION_ERROR',
          details: errors,
        })
      );
    }

    return next();
  };
}
