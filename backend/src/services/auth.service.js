import { AppError } from '../utils/appError.js';
import {
  generateSecureToken,
  hashPassword,
  hashRefreshToken,
  hashToken,
  verifyPassword,
} from '../utils/crypto.js';

const CIVILIAN_VERIFY_PURPOSE = 'civilian_email_verification';
const MOBILE_ALLOWED_ROLES = new Set(['civilian', 'officer']);
const ADMIN_ALLOWED_ROLES = new Set(['admin']);

export function toPublicUser(userRow) {
  return {
    id: Number(userRow.id),
    role: userRow.role_name,
    fullName: userRow.full_name,
    email: userRow.email,
    phone: userRow.phone,
    accountStatus: userRow.account_status,
    emailVerified: userRow.email_verified_at !== null,
    createdAt: userRow.created_at,
    updatedAt: userRow.updated_at,
  };
}

const MAX_CONSECUTIVE_LOGIN_FAILURES = 5;
const LOGIN_LOCKOUT_MS = 15 * 60 * 1000;

export class AuthService {
  constructor({ env, authRepository, auditRepository, jwtService, emailService }) {
    this.env = env;
    this.authRepository = authRepository;
    this.auditRepository = auditRepository;
    this.jwtService = jwtService;
    this.emailService = emailService;
    this.loginFailures = new Map();
  }

  #getLockoutRemainingSeconds(normalizedEmail) {
    const entry = this.loginFailures.get(normalizedEmail);
    if (!entry || !entry.lockedUntil) return 0;
    const remainingMs = entry.lockedUntil - Date.now();
    if (remainingMs <= 0) {
      this.loginFailures.delete(normalizedEmail);
      return 0;
    }
    return Math.ceil(remainingMs / 1000);
  }

  #recordFailedLoginAttempt(normalizedEmail) {
    const now = Date.now();
    const existing = this.loginFailures.get(normalizedEmail);
    const nextCount =
      existing && now - existing.lastFailedAt <= LOGIN_LOCKOUT_MS
        ? existing.count + 1
        : 1;
    const lockedUntil =
      nextCount >= MAX_CONSECUTIVE_LOGIN_FAILURES
        ? now + LOGIN_LOCKOUT_MS
        : null;
    this.loginFailures.set(normalizedEmail, {
      count: nextCount,
      lastFailedAt: now,
      lockedUntil,
    });
    // Keep map bounded to prevent unbounded memory growth
    if (this.loginFailures.size > 5000) {
      const oldestKey = this.loginFailures.keys().next().value;
      if (oldestKey) this.loginFailures.delete(oldestKey);
    }
    return {
      locked: lockedUntil !== null,
      retryAfterSeconds: lockedUntil
        ? Math.ceil((lockedUntil - now) / 1000)
        : 0,
    };
  }

  /**
   * Public civilian-only registration.
   * Never accepts a client-supplied role and prevents email enumeration.
   */
  async registerCivilian({ fullName, email, phone, password, ipAddress }) {
    if (!this.emailService.isConfigured) {
      throw new AppError(
        'Registration cannot send verification emails because the email service is not configured.',
        { statusCode: 503, code: 'EMAIL_SERVICE_UNAVAILABLE' }
      );
    }

    const existing = await this.authRepository.findUserByEmail(email);
    if (existing) {
      // Equalize Argon2id work to avoid timing-based email enumeration.
      await hashPassword(password);
      await this.auditRepository.record({
        actorUserId: null,
        action: 'auth.register.duplicate_ignored',
        resourceType: 'user',
        resourceId: null,
        ipAddress,
      });
      return {
        message:
          'If this email address is eligible for registration, a verification link has been sent.',
      };
    }

    const passwordHash = await hashPassword(password);
    const rawToken = generateSecureToken(32);
    const tokenHash = hashToken(rawToken);

    await this.authRepository.withTransaction(async (conn) => {
      const civilianRole = await this.authRepository.getRoleByName('civilian', conn);
      if (!civilianRole) {
        throw new AppError('Required civilian role reference is missing.', {
          statusCode: 500,
          code: 'CONFIGURATION_ERROR',
        });
      }

      const userId = await this.authRepository.createCivilianUser(
        {
          roleId: civilianRole.id,
          fullName,
          email,
          phone,
          passwordHash,
        },
        conn
      );

      await this.authRepository.createActivationToken(
        {
          userId,
          tokenHash,
          purpose: CIVILIAN_VERIFY_PURPOSE,
          ttlMinutes: this.env.EMAIL_TOKEN_TTL_MINUTES,
        },
        conn
      );

      await this.auditRepository.record(
        {
          actorUserId: userId,
          action: 'auth.register.civilian',
          resourceType: 'user',
          resourceId: userId,
          ipAddress,
        },
        conn
      );

      // Deliver email inside the transaction so delivery failure rolls back
      // cleanly instead of leaving an unverified account with no email sent.
      await this.emailService.sendCivilianVerificationEmail({
        to: email,
        fullName,
        rawToken,
        ttlMinutes: this.env.EMAIL_TOKEN_TTL_MINUTES,
      });
    });

    return {
      message:
        'If this email address is eligible for registration, a verification link has been sent.',
    };
  }

  /**
   * Verifies a single-use, expiring civilian email verification token and
   * activates the account.
   */
  async verifyCivilianEmail({ token, ipAddress }) {
    const tokenHash = hashToken(token);

    await this.authRepository.withTransaction(async (conn) => {
      const record = await this.authRepository.findActivationTokenForUpdate(
        { tokenHash, purpose: CIVILIAN_VERIFY_PURPOSE },
        conn
      );

      if (!record || record.used_at !== null || Number(record.is_expired) === 1) {
        throw new AppError('Verification link is invalid or has expired.', {
          statusCode: 400,
          code: 'INVALID_OR_EXPIRED_TOKEN',
        });
      }

      const user = await this.authRepository.findUserById(record.user_id, conn);
      if (
        !user ||
        user.role_name !== 'civilian' ||
        user.account_status !== 'pending_verification'
      ) {
        throw new AppError('Verification link is invalid or has expired.', {
          statusCode: 400,
          code: 'INVALID_OR_EXPIRED_TOKEN',
        });
      }

      await this.authRepository.markActivationTokenUsed(record.id, conn);
      await this.authRepository.activateVerifiedCivilian(user.id, conn);
      await this.auditRepository.record(
        {
          actorUserId: user.id,
          action: 'auth.email.verified',
          resourceType: 'user',
          resourceId: user.id,
          ipAddress,
        },
        conn
      );
    });

    return { message: 'Email verified successfully. You may now sign in.' };
  }

  /**
   * Resends a civilian verification email without disclosing account existence.
   */
  async resendVerificationEmail({ email, ipAddress }) {
    if (!this.emailService.isConfigured) {
      throw new AppError(
        'Email verification service is not configured. No email was sent.',
        { statusCode: 503, code: 'EMAIL_SERVICE_UNAVAILABLE' }
      );
    }

    const user = await this.authRepository.findUserByEmail(email);
    if (
      user &&
      user.role_name === 'civilian' &&
      user.account_status === 'pending_verification'
    ) {
      const rawToken = generateSecureToken(32);
      const tokenHash = hashToken(rawToken);

      await this.authRepository.withTransaction(async (conn) => {
        await this.authRepository.invalidateUnusedActivationTokens(
          { userId: user.id, purpose: CIVILIAN_VERIFY_PURPOSE },
          conn
        );
        await this.authRepository.createActivationToken(
          {
            userId: user.id,
            tokenHash,
            purpose: CIVILIAN_VERIFY_PURPOSE,
            ttlMinutes: this.env.EMAIL_TOKEN_TTL_MINUTES,
          },
          conn
        );
        await this.auditRepository.record(
          {
            actorUserId: user.id,
            action: 'auth.email.verification_resent',
            resourceType: 'user',
            resourceId: user.id,
            ipAddress,
          },
          conn
        );

        await this.emailService.sendCivilianVerificationEmail({
          to: user.email,
          fullName: user.full_name,
          rawToken,
          ttlMinutes: this.env.EMAIL_TOKEN_TTL_MINUTES,
        });
      });
    }

    return {
      message:
        'If an unverified account exists for that email address, a new verification link has been sent.',
    };
  }

  /**
   * Common mobile login for active verified civilians and approved active officers.
   */
  async loginMobile({ email, password, ipAddress }) {
    return this.#loginForClient({
      email,
      password,
      ipAddress,
      clientType: 'mobile',
      allowedRoles: MOBILE_ALLOWED_ROLES,
    });
  }

  /**
   * Separate administrator login for authorized active admin accounts only.
   */
  async loginAdmin({ email, password, ipAddress }) {
    return this.#loginForClient({
      email,
      password,
      ipAddress,
      clientType: 'admin',
      allowedRoles: ADMIN_ALLOWED_ROLES,
    });
  }

  async #loginForClient({ email, password, ipAddress, clientType, allowedRoles }) {
    const normalizedEmail = String(email || '').trim().toLowerCase();
    const existingLockSeconds = this.#getLockoutRemainingSeconds(normalizedEmail);
    if (existingLockSeconds > 0) {
      const userForAudit = await this.authRepository.findUserByEmail(normalizedEmail);
      await this.auditRepository.record({
        actorUserId: userForAudit ? userForAudit.id : null,
        action: 'auth.login.locked',
        resourceType: 'auth_session',
        resourceId: `retry:${existingLockSeconds}s`,
        ipAddress,
      });
      const retryMinutes = Math.max(1, Math.ceil(existingLockSeconds / 60));
      throw new AppError(
        `Too many failed sign-in attempts. Please try again in ${retryMinutes} minute${retryMinutes === 1 ? '' : 's'}.`,
        {
          statusCode: 429,
          code: 'LOGIN_LOCKED',
          details: { retryAfterSeconds: existingLockSeconds },
        }
      );
    }

    const user = await this.authRepository.findUserByEmail(normalizedEmail);
    const passwordMatches = await verifyPassword(user?.password_hash ?? null, password);

    const isEligible =
      Boolean(user) &&
      passwordMatches &&
      allowedRoles.has(user.role_name) &&
      user.account_status === 'active' &&
      user.email_verified_at !== null;

    if (!isEligible) {
      const attempt = this.#recordFailedLoginAttempt(normalizedEmail);
      await this.auditRepository.record({
        actorUserId: user ? user.id : null,
        action: attempt.locked
          ? 'auth.login.locked'
          : `auth.login.${clientType}.failed`,
        resourceType: 'auth_session',
        resourceId: attempt.locked ? `retry:${attempt.retryAfterSeconds}s` : null,
        ipAddress,
      });

      if (attempt.locked) {
        const retryMinutes = Math.max(
          1,
          Math.ceil(attempt.retryAfterSeconds / 60)
        );
        throw new AppError(
          `Too many failed sign-in attempts. Please try again in ${retryMinutes} minute${retryMinutes === 1 ? '' : 's'}.`,
          {
            statusCode: 429,
            code: 'LOGIN_LOCKED',
            details: { retryAfterSeconds: attempt.retryAfterSeconds },
          }
        );
      }

      throw new AppError('Invalid email or password.', {
        statusCode: 401,
        code: 'INVALID_CREDENTIALS',
      });
    }

    this.loginFailures.delete(normalizedEmail);

    const rawRefreshToken = generateSecureToken(32);
    const refreshTokenHash = hashRefreshToken(clientType, rawRefreshToken);

    const sessionId = await this.authRepository.withTransaction(async (conn) => {
      const createdSessionId = await this.authRepository.createSession(
        {
          userId: user.id,
          refreshTokenHash,
          ttlDays: this.env.REFRESH_TOKEN_TTL_DAYS,
        },
        conn
      );

      await this.auditRepository.record(
        {
          actorUserId: user.id,
          action: `auth.login.${clientType}.success`,
          resourceType: 'auth_session',
          resourceId: createdSessionId,
          ipAddress,
        },
        conn
      );

      return createdSessionId;
    });

    const accessToken = await this.jwtService.signAccessToken({
      userId: user.id,
      role: user.role_name,
      sessionId,
      clientType,
    });

    return {
      accessToken,
      refreshToken: rawRefreshToken,
      tokenType: 'Bearer',
      expiresIn: this.env.JWT_ACCESS_TTL_SECONDS,
      user: toPublicUser(user),
    };
  }

  /**
   * Transactionally rotates a refresh token bound to its authorized clientType
   * ('mobile' or 'admin') and role. Detects revoked-token replay and revokes
   * all active sessions for that user.
   */
  async refreshSession({ clientType, rawRefreshToken, ipAddress }) {
    if (!rawRefreshToken) {
      throw new AppError('Refresh token is required.', {
        statusCode: 401,
        code: 'INVALID_REFRESH_TOKEN',
      });
    }

    const allowedRoles =
      clientType === 'admin' ? ADMIN_ALLOWED_ROLES : MOBILE_ALLOWED_ROLES;
    const incomingHash = hashRefreshToken(clientType, rawRefreshToken);
    const nextRawRefreshToken = generateSecureToken(32);
    const nextRefreshHash = hashRefreshToken(clientType, nextRawRefreshToken);

    const outcome = await this.authRepository.withTransaction(async (conn) => {
      const session = await this.authRepository.findSessionByHashForUpdate(
        incomingHash,
        conn
      );

      if (!session) {
        return { error: 'INVALID_REFRESH_TOKEN' };
      }

      // Replay / reuse detection: revoke every active session for this user.
      if (session.revoked_at !== null) {
        await this.authRepository.revokeAllUserSessions(session.user_id, conn);
        await this.auditRepository.record(
          {
            actorUserId: session.user_id,
            action: 'auth.refresh.reuse_detected',
            resourceType: 'auth_session',
            resourceId: session.id,
            ipAddress,
          },
          conn
        );
        return { error: 'INVALID_REFRESH_TOKEN' };
      }

      if (Number(session.is_expired) === 1) {
        await this.authRepository.revokeSessionById(session.id, conn);
        return { error: 'INVALID_REFRESH_TOKEN' };
      }

      const user = await this.authRepository.findUserById(session.user_id, conn);
      if (
        !user ||
        user.account_status !== 'active' ||
        user.email_verified_at === null ||
        !allowedRoles.has(user.role_name)
      ) {
        await this.authRepository.revokeSessionById(session.id, conn);
        return { error: 'UNAUTHORIZED_ACCOUNT' };
      }

      await this.authRepository.revokeSessionById(session.id, conn);
      const newSessionId = await this.authRepository.createSession(
        {
          userId: user.id,
          refreshTokenHash: nextRefreshHash,
          ttlDays: this.env.REFRESH_TOKEN_TTL_DAYS,
        },
        conn
      );

      await this.auditRepository.record(
        {
          actorUserId: user.id,
          action: `auth.refresh.${clientType}.success`,
          resourceType: 'auth_session',
          resourceId: newSessionId,
          ipAddress,
        },
        conn
      );

      return { user, newSessionId };
    });

    if (outcome.error) {
      throw new AppError('Refresh token is invalid or has expired.', {
        statusCode: 401,
        code: 'INVALID_REFRESH_TOKEN',
      });
    }

    const accessToken = await this.jwtService.signAccessToken({
      userId: outcome.user.id,
      role: outcome.user.role_name,
      sessionId: outcome.newSessionId,
      clientType,
    });

    return {
      accessToken,
      refreshToken: nextRawRefreshToken,
      tokenType: 'Bearer',
      expiresIn: this.env.JWT_ACCESS_TTL_SECONDS,
      user: toPublicUser(outcome.user),
    };
  }

  /**
   * Revokes the current refresh session (and optional access session).
   */
  async logout({ clientType, rawRefreshToken, authContext, ipAddress }) {
    await this.authRepository.withTransaction(async (conn) => {
      let actorUserId = authContext?.userId ?? null;
      let revokedSessionId = null;

      if (rawRefreshToken) {
        const tokenHash = hashRefreshToken(clientType, rawRefreshToken);
        const session = await this.authRepository.findSessionByHashForUpdate(
          tokenHash,
          conn
        );
        if (session) {
          actorUserId = session.user_id;
          revokedSessionId = session.id;
          await this.authRepository.revokeSessionById(session.id, conn);
        }
      } else if (authContext?.sessionId) {
        revokedSessionId = authContext.sessionId;
        await this.authRepository.revokeSessionById(authContext.sessionId, conn);
      }

      if (revokedSessionId !== null) {
        await this.auditRepository.record(
          {
            actorUserId,
            action: `auth.logout.${clientType}`,
            resourceType: 'auth_session',
            resourceId: revokedSessionId,
            ipAddress,
          },
          conn
        );
      }
    });

    return { message: 'Signed out successfully.' };
  }

  /**
   * Initiates password reset without disclosing whether an account exists.
   */
  async forgotPassword({ email, ipAddress }) {
    if (!this.emailService.isConfigured) {
      throw new AppError(
        'Password reset email service is not configured. No email was sent.',
        { statusCode: 503, code: 'EMAIL_SERVICE_UNAVAILABLE' }
      );
    }

    const user = await this.authRepository.findUserByEmail(email);
    if (
      user &&
      user.account_status === 'active' &&
      user.email_verified_at !== null &&
      user.password_hash !== null
    ) {
      const rawToken = generateSecureToken(32);
      const tokenHash = hashToken(rawToken);

      await this.authRepository.withTransaction(async (conn) => {
        await this.authRepository.invalidateUnusedPasswordResetTokens(user.id, conn);
        await this.authRepository.createPasswordResetToken(
          {
            userId: user.id,
            tokenHash,
            ttlMinutes: this.env.RESET_TOKEN_TTL_MINUTES,
          },
          conn
        );
        await this.auditRepository.record(
          {
            actorUserId: user.id,
            action: 'auth.password_reset.requested',
            resourceType: 'user',
            resourceId: user.id,
            ipAddress,
          },
          conn
        );

        await this.emailService.sendPasswordResetEmail({
          to: user.email,
          fullName: user.full_name,
          rawToken,
          ttlMinutes: this.env.RESET_TOKEN_TTL_MINUTES,
        });
      });
    }

    return {
      message:
        'If an eligible account exists for that email address, password reset instructions have been sent.',
    };
  }

  /**
   * Consumes a single-use, expiring password reset token, updates password_hash,
   * and revokes ALL active auth_sessions for the user.
   */
  async resetPassword({ token, newPassword, ipAddress }) {
    const tokenHash = hashToken(token);
    const newPasswordHash = await hashPassword(newPassword);

    await this.authRepository.withTransaction(async (conn) => {
      const record = await this.authRepository.findPasswordResetTokenForUpdate(
        tokenHash,
        conn
      );

      if (!record || record.used_at !== null || Number(record.is_expired) === 1) {
        throw new AppError('Password reset link is invalid or has expired.', {
          statusCode: 400,
          code: 'INVALID_OR_EXPIRED_TOKEN',
        });
      }

      const user = await this.authRepository.findUserById(record.user_id, conn);
      if (!user || user.account_status !== 'active') {
        throw new AppError('Password reset link is invalid or has expired.', {
          statusCode: 400,
          code: 'INVALID_OR_EXPIRED_TOKEN',
        });
      }

      await this.authRepository.markPasswordResetTokenUsed(record.id, conn);
      await this.authRepository.updatePasswordHash(
        { userId: user.id, passwordHash: newPasswordHash },
        conn
      );
      await this.authRepository.revokeAllUserSessions(user.id, conn);
      await this.auditRepository.record(
        {
          actorUserId: user.id,
          action: 'auth.password_reset.completed',
          resourceType: 'user',
          resourceId: user.id,
          ipAddress,
        },
        conn
      );
    });

    return {
      message:
        'Password updated successfully. All active sessions have been signed out.',
    };
  }

  async updateUserLocation({ userId, latitude, longitude }) {
    await this.authRepository.updateUserLocation({
      userId,
      latitude,
      longitude,
    });
    return {
      latitude: Number(latitude),
      longitude: Number(longitude),
      updatedAt: new Date().toISOString(),
    };
  }
}
