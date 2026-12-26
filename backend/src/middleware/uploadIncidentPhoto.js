import crypto from 'node:crypto';
import fs from 'node:fs/promises';
import path from 'node:path';
import multer from 'multer';
import { AppError } from '../utils/appError.js';

const MAX_PHOTO_BYTES = 5 * 1024 * 1024; // 5 MB

const ALLOWED_MIME_TO_EXT = new Map([
  ['image/jpeg', 'jpg'],
  ['image/png', 'png'],
  ['image/webp', 'webp'],
]);

function detectImageExtension(buffer) {
  if (!Buffer.isBuffer(buffer) || buffer.length < 12) return null;
  // JPEG: FF D8 FF
  if (buffer[0] === 0xff && buffer[1] === 0xd8 && buffer[2] === 0xff) {
    return 'jpg';
  }
  // PNG: 89 50 4E 47 0D 0A 1A 0A
  if (
    buffer[0] === 0x89 &&
    buffer[1] === 0x50 &&
    buffer[2] === 0x4e &&
    buffer[3] === 0x47 &&
    buffer[4] === 0x0d &&
    buffer[5] === 0x0a &&
    buffer[6] === 0x1a &&
    buffer[7] === 0x0a
  ) {
    return 'png';
  }
  // WEBP: RIFF....WEBP
  if (
    buffer.subarray(0, 4).toString('ascii') === 'RIFF' &&
    buffer.subarray(8, 12).toString('ascii') === 'WEBP'
  ) {
    return 'webp';
  }
  return null;
}

/**
 * Optional incident photo upload middleware.
 * - Passes standard application/json requests (e.g., 3s Hold SOS) straight through.
 * - Accepts multipart/form-data with optional `photo` field (JPEG/PNG/WEBP, max 5 MB).
 * - Validates MIME type + magic bytes and writes to `uploadsDir`.
 */
export function createIncidentPhotoUploadMiddleware({ uploadsDir }) {
  const upload = multer({
    storage: multer.memoryStorage(),
    limits: {
      fileSize: MAX_PHOTO_BYTES,
      files: 1,
      fields: 20,
    },
  }).single('photo');

  return (req, res, next) => {
    const contentType = String(req.headers['content-type'] || '').toLowerCase();
    if (!contentType.includes('multipart/form-data')) {
      return next();
    }

    upload(req, res, async (err) => {
      if (err) {
        if (err instanceof multer.MulterError) {
          if (err.code === 'LIMIT_FILE_SIZE') {
            return next(
              new AppError('Incident photo exceeds the 5 MB size limit.', {
                statusCode: 413,
                code: 'FILE_TOO_LARGE',
              })
            );
          }
          return next(
            new AppError('Invalid photo upload request.', {
              statusCode: 400,
              code: 'INVALID_UPLOAD',
            })
          );
        }
        return next(err);
      }

      if (!req.file) {
        return next();
      }

      const declaredExt = ALLOWED_MIME_TO_EXT.get(
        String(req.file.mimetype || '').toLowerCase()
      );
      const detectedExt = detectImageExtension(req.file.buffer);

      if (!declaredExt || !detectedExt || declaredExt !== detectedExt) {
        return next(
          new AppError(
            'Unsupported photo format. Allowed formats: JPEG, PNG, WEBP.',
            { statusCode: 400, code: 'UNSUPPORTED_MEDIA_TYPE' }
          )
        );
      }

      try {
        await fs.mkdir(uploadsDir, { recursive: true });
        const filename = `inc-${Date.now()}-${crypto.randomBytes(8).toString('hex')}.${detectedExt}`;
        const absolutePath = path.join(uploadsDir, filename);
        await fs.writeFile(absolutePath, req.file.buffer);
        req.uploadedIncidentPhoto = {
          filename,
          absolutePath,
          relativeUrl: `/uploads/incidents/${filename}`,
        };
        return next();
      } catch (writeErr) {
        return next(writeErr);
      }
    });
  };
}
