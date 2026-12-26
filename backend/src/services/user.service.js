import { AppError } from '../utils/appError.js';
import { hashPassword, verifyPassword } from '../utils/crypto.js';
import { toPublicUser } from './auth.service.js';

export class UserService {
  constructor({ authRepository, auditRepository }) {
    this.authRepository = authRepository;
    this.auditRepository = auditRepository;
  }

  async getCurrentUser(userId) {
    const user = await this.authRepository.findUserById(userId);
    if (!user || user.account_status !== 'active') {
      throw new AppError('User account is not available.', {
        statusCode: 401,
        code: 'UNAUTHORIZED',
      });
    }
    return toPublicUser(user);
  }

  /**
   * Restricts self-service profile updates strictly to fullName and phone.
   */
  async updateCurrentUser({ userId, fullName, phone, ipAddress }) {
    const existing = await this.authRepository.findUserById(userId);
    if (!existing || existing.account_status !== 'active') {
      throw new AppError('User account is not available.', {
        statusCode: 401,
        code: 'UNAUTHORIZED',
      });
    }

    const nextFullName = fullName ?? existing.full_name;
    const nextPhone = phone ?? existing.phone;

    await this.authRepository.withTransaction(async (conn) => {
      await this.authRepository.updateUserProfile(
        { userId, fullName: nextFullName, phone: nextPhone },
        conn
      );
      await this.auditRepository.record(
        {
          actorUserId: userId,
          action: 'user.profile.updated',
          resourceType: 'user',
          resourceId: userId,
          ipAddress,
        },
        conn
      );
    });

    const updated = await this.authRepository.findUserById(userId);
    return toPublicUser(updated);
  }

  /**
   * Changes the authenticated user's password after verifying their current
   * Argon2id password hash, and records auth.password.changed in audit_logs.
   */
  async changeCurrentPassword({ userId, currentPassword, newPassword, ipAddress }) {
    const existing = await this.authRepository.findUserById(userId);
    if (!existing || existing.account_status !== 'active') {
      throw new AppError('User account is not available.', {
        statusCode: 401,
        code: 'UNAUTHORIZED',
      });
    }

    const validCurrent = await verifyPassword(
      existing.password_hash,
      currentPassword
    );
    if (!validCurrent) {
      throw new AppError('Current password is incorrect.', {
        statusCode: 400,
        code: 'INVALID_CURRENT_PASSWORD',
      });
    }

    if (currentPassword === newPassword) {
      throw new AppError(
        'New password must be different from your current password.',
        { statusCode: 400, code: 'PASSWORD_UNCHANGED' }
      );
    }

    const nextHash = await hashPassword(newPassword);

    await this.authRepository.withTransaction(async (conn) => {
      await this.authRepository.updatePasswordHash(
        { userId, passwordHash: nextHash },
        conn
      );
      await this.auditRepository.record(
        {
          actorUserId: userId,
          action: 'auth.password.changed',
          resourceType: 'user',
          resourceId: userId,
          ipAddress,
        },
        conn
      );
    });
  }

  /**
   * Revokes all active sessions for the authenticated user except the current
   * session ID, and records auth.sessions.revoked_others in audit_logs.
   */
  async revokeOtherSessions({ userId, currentSessionId, ipAddress, userAgent }) {
    const revokedCount = await this.authRepository.withTransaction(
      async (conn) => {
        const count = await this.authRepository.revokeOtherUserSessions(
          { userId, currentSessionId },
          conn
        );

        const uaSnippet = userAgent
          ? String(userAgent).replace(/\s+/g, ' ').trim().slice(0, 32)
          : '';
        const resourceMeta = uaSnippet
          ? `revoked:${count}|${uaSnippet}`
          : `revoked:${count}`;

        await this.auditRepository.record(
          {
            actorUserId: userId,
            action: 'auth.sessions.revoked_others',
            resourceType: 'auth_session',
            resourceId: resourceMeta.slice(0, 64),
            ipAddress,
          },
          conn
        );

        return count;
      }
    );

    return { revokedCount };
  }
}
