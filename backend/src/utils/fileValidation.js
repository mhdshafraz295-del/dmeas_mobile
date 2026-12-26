import crypto from 'node:crypto';
import path from 'node:path';
import { AppError } from './appError.js';

const ALLOWED_EXTENSION_TO_MIME = Object.freeze({
  '.pdf': 'application/pdf',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.png': 'image/png',
});

/**
 * Inspects actual binary magic bytes so renamed scripts or unsupported files
 * are rejected even if extension and Content-Type header are spoofed.
 */
export function detectBinaryFileType(buffer) {
  if (!Buffer.isBuffer(buffer) || buffer.length < 8) {
    return null;
  }

  // PDF: %PDF- (25 50 44 46 2D)
  if (
    buffer[0] === 0x25 &&
    buffer[1] === 0x50 &&
    buffer[2] === 0x44 &&
    buffer[3] === 0x46 &&
    buffer[4] === 0x2d
  ) {
    return 'application/pdf';
  }

  // JPEG: FF D8 FF
  if (buffer[0] === 0xff && buffer[1] === 0xd8 && buffer[2] === 0xff) {
    return 'image/jpeg';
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
    return 'image/png';
  }

  return null;
}

export function sanitizeOriginalFilename(rawName) {
  const base = path.basename(String(rawName || 'document'));
  const cleaned = base.replace(/[^\w.\-\s]/g, '_').trim();
  return (cleaned || 'document').slice(0, 200);
}

/**
 * Validates file size, extension, declared MIME type, and actual binary
 * signature. Returns normalized metadata + cryptographically random storage key.
 */
export function validateEmploymentProofUpload({ file, maxBytes }) {
  if (!file || !file.buffer) {
    throw new AppError('An employment proof document file is required.', {
      statusCode: 400,
      code: 'DOCUMENT_REQUIRED',
    });
  }

  if (file.size <= 0 || file.buffer.length <= 0) {
    throw new AppError('Uploaded document file is empty.', {
      statusCode: 400,
      code: 'INVALID_DOCUMENT',
    });
  }

  if (file.size > maxBytes || file.buffer.length > maxBytes) {
    throw new AppError(
      `Document exceeds the maximum allowed size of ${Math.round(maxBytes / (1024 * 1024))} MB.`,
      { statusCode: 413, code: 'FILE_TOO_LARGE' }
    );
  }

  const sanitizedName = sanitizeOriginalFilename(file.originalname);
  const ext = path.extname(sanitizedName).toLowerCase();
  const expectedMime = ALLOWED_EXTENSION_TO_MIME[ext];

  if (!expectedMime) {
    throw new AppError(
      'Unsupported file extension. Allowed formats: PDF, JPG, JPEG, PNG.',
      { statusCode: 400, code: 'UNSUPPORTED_FILE_TYPE' }
    );
  }

  const declaredMime = String(file.mimetype || '').toLowerCase().trim();
  const validDeclaredMimes =
    expectedMime === 'image/jpeg'
      ? new Set(['image/jpeg', 'image/jpg'])
      : new Set([expectedMime]);

  if (!validDeclaredMimes.has(declaredMime)) {
    throw new AppError('File MIME type does not match its extension.', {
      statusCode: 400,
      code: 'MIME_TYPE_MISMATCH',
    });
  }

  const detectedMime = detectBinaryFileType(file.buffer);
  if (detectedMime !== expectedMime) {
    throw new AppError(
      'File binary signature does not match an allowed PDF, JPEG, or PNG document.',
      { statusCode: 400, code: 'INVALID_FILE_SIGNATURE' }
    );
  }

  const normalizedExt = expectedMime === 'image/jpeg' ? '.jpg' : ext;
  const storageKey = `${crypto.randomUUID()}${normalizedExt}`;

  return {
    originalFilename: sanitizedName,
    storageKey,
    mimeType: expectedMime,
    fileSize: file.buffer.length,
  };
}
