import multer from 'multer';
import { AppError } from '../utils/appError.js';

/**
 * Configures multer memoryStorage with strict single-file and configurable
 * byte size limits (default 5 MB). Binary signature validation happens after
 * buffering before anything is written to private storage.
 */
export function createDocumentUploadMiddleware({ maxBytes }) {
  const upload = multer({
    storage: multer.memoryStorage(),
    limits: {
      fileSize: maxBytes,
      files: 1,
      fields: 5,
    },
  }).single('document');

  return (req, res, next) => {
    upload(req, res, (err) => {
      if (!err) {
        return next();
      }
      if (err instanceof multer.MulterError) {
        if (err.code === 'LIMIT_FILE_SIZE') {
          return next(
            new AppError(
              `Document exceeds the maximum allowed size of ${Math.round(maxBytes / (1024 * 1024))} MB.`,
              { statusCode: 413, code: 'FILE_TOO_LARGE' }
            )
          );
        }
        return next(
          new AppError('Invalid file upload request.', {
            statusCode: 400,
            code: 'INVALID_UPLOAD',
          })
        );
      }
      return next(err);
    });
  };
}
