import crypto from 'node:crypto';
import argon2 from 'argon2';

const ARGON2_OPTIONS = Object.freeze({
  type: argon2.argon2id,
  memoryCost: 65536, // 64 MiB
  timeCost: 3,
  parallelism: 1,
});

// Precomputed dummy Argon2id hash used to equalize timing when a login email
// does not exist, preventing timing-based account enumeration.
let dummyPasswordHashPromise;

function getDummyPasswordHash() {
  if (!dummyPasswordHashPromise) {
    dummyPasswordHashPromise = argon2.hash(
      crypto.randomBytes(32).toString('hex'),
      ARGON2_OPTIONS
    );
  }
  return dummyPasswordHashPromise;
}

export async function hashPassword(plainPassword) {
  return argon2.hash(plainPassword, ARGON2_OPTIONS);
}

export async function verifyPassword(passwordHash, plainPassword) {
  if (!passwordHash) {
    const dummy = await getDummyPasswordHash();
    await argon2.verify(dummy, plainPassword).catch(() => false);
    return false;
  }
  try {
    return await argon2.verify(passwordHash, plainPassword);
  } catch {
    return false;
  }
}

export function generateSecureToken(byteLength = 32) {
  return crypto.randomBytes(byteLength).toString('hex');
}

/**
 * Computes a SHA-256 hex digest (64 chars) suitable for CHAR(64) DB storage.
 */
export function hashToken(rawToken) {
  return crypto.createHash('sha256').update(rawToken).digest('hex');
}

/**
 * Domain-separated refresh token hash binding each refresh session to its
 * authorized client type ('mobile' vs 'admin') so mobile and admin refresh
 * tokens can never be confused or swapped across endpoints.
 */
export function hashRefreshToken(clientType, rawToken) {
  return crypto
    .createHash('sha256')
    .update(`${clientType}:${rawToken}`)
    .digest('hex');
}

/**
 * Domain-separated SHA-256 token hashing so distinct token purposes
 * (e.g. 'officer_email_verify' vs 'officer_status_access') can never be
 * redeemed across the wrong endpoint.
 */
export function hashPurposeToken(purpose, rawToken) {
  return crypto
    .createHash('sha256')
    .update(`${purpose}:${rawToken}`)
    .digest('hex');
}

export function timingSafeStringEqual(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string') {
    return false;
  }
  const bufA = Buffer.from(a, 'utf8');
  const bufB = Buffer.from(b, 'utf8');
  if (bufA.length !== bufB.length) {
    return false;
  }
  return crypto.timingSafeEqual(bufA, bufB);
}
