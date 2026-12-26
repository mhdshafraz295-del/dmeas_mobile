export function sendSuccess(res, { statusCode = 200, message, data = null }) {
  return res.status(statusCode).json({
    success: true,
    message,
    data,
    timestamp: new Date().toISOString(),
  });
}

export function sendError(res, { statusCode = 500, code = 'INTERNAL_ERROR', message, details }) {
  const errorPayload = {
    code,
    message,
  };
  if (details !== undefined) {
    errorPayload.details = details;
  }
  return res.status(statusCode).json({
    success: false,
    error: errorPayload,
    timestamp: new Date().toISOString(),
  });
}
