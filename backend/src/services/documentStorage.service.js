import fs from 'node:fs/promises';
import path from 'node:path';
import { AppError } from '../utils/appError.js';

const SAFE_STORAGE_KEY_REGEX = /^[0-9a-f\-]{36}\.(pdf|jpg|png)$/i;

/**
 * Private filesystem storage for officer employment proof documents.
 * Enforces strict root-directory containment to prevent path traversal and
 * never exposes public URLs.
 */
export class DocumentStorageService {
  constructor(baseDir) {
    this.baseDir = path.resolve(baseDir);
  }

  #resolveSafePath(storageKey) {
    if (typeof storageKey !== 'string' || !SAFE_STORAGE_KEY_REGEX.test(storageKey)) {
      throw new AppError('Invalid document reference.', {
        statusCode: 400,
        code: 'INVALID_STORAGE_KEY',
      });
    }
    const resolved = path.resolve(this.baseDir, storageKey);
    const relative = path.relative(this.baseDir, resolved);
    if (relative.startsWith('..') || path.isAbsolute(relative)) {
      throw new AppError('Invalid document path.', {
        statusCode: 400,
        code: 'PATH_TRAVERSAL_BLOCKED',
      });
    }
    return resolved;
  }

  async savePrivateDocument({ storageKey, buffer }) {
    await fs.mkdir(this.baseDir, { recursive: true });
    const targetPath = this.#resolveSafePath(storageKey);
    await fs.writeFile(targetPath, buffer, { flag: 'wx' });
    return targetPath;
  }

  async readPrivateDocument(storageKey) {
    const targetPath = this.#resolveSafePath(storageKey);
    try {
      return await fs.readFile(targetPath);
    } catch {
      throw new AppError('Stored employment proof document could not be found.', {
        statusCode: 404,
        code: 'DOCUMENT_NOT_FOUND',
      });
    }
  }

  async deleteSafely(storageKey) {
    try {
      const targetPath = this.#resolveSafePath(storageKey);
      await fs.unlink(targetPath);
    } catch {
      // Best-effort orphan cleanup; never mask the primary DB error.
    }
  }
}
