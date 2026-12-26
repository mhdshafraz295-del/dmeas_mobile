import { AppError } from '../utils/appError.js';
import { hashPassword } from '../utils/crypto.js';
import { toPublicUser } from './auth.service.js';

export class UserAdminService {
  constructor({ userAdminRepository, authRepository, auditRepository }) {
    this.userAdminRepository = userAdminRepository;
    this.authRepository = authRepository;
    this.auditRepository = auditRepository;
  }

  async listUsers({ role, status, search, page, limit }) {
    const { rows, total } = await this.userAdminRepository.listUsers({
      role,
      status,
      search,
      page,
      limit,
    });

    return {
      items: rows.map(toPublicUser),
      pagination: {
        page,
        limit,
        total,
        totalPages: Math.ceil(total / limit),
      },
    };
  }

  /**
   * Updates user account status (active, suspended, deactivated).
   * - Blocks administrator self-deactivation/suspension.
   * - Prevents deactivating/suspending the last active administrator.
   * - Blocks activating accounts that lack verified email or password hash.
   * - Immediately revokes all active auth_sessions when suspended/deactivated.
   */
  async updateUserStatus({ targetUserId, newStatus, adminUserId, ipAddress }) {
    if (targetUserId === adminUserId && newStatus !== 'active') {
      throw new AppError(
        'Administrators cannot suspend or deactivate their own account.',
        { statusCode: 400, code: 'SELF_STATUS_CHANGE_FORBIDDEN' }
      );
    }

    const updated = await this.userAdminRepository.withTransaction(
      async (conn) => {
        // Acquire admin-role lock first when suspending/deactivating so two
        // concurrent admins deactivating each other serialize cleanly without
        // InnoDB deadlock and guarantee at least one active admin survives.
        let activeAdminCount = null;
        if (newStatus !== 'active') {
          activeAdminCount =
            await this.userAdminRepository.countActiveAdminsForUpdate(conn);
        }

        const target = await this.userAdminRepository.findUserByIdForUpdate(
          targetUserId,
          conn
        );
        if (!target) {
          throw new AppError('User account not found.', {
            statusCode: 404,
            code: 'USER_NOT_FOUND',
          });
        }

        if (
          target.role_name === 'admin' &&
          target.account_status === 'active' &&
          newStatus !== 'active' &&
          activeAdminCount <= 1
        ) {
          throw new AppError(
            'Cannot suspend or deactivate the last active administrator account.',
            { statusCode: 409, code: 'LAST_ADMIN_PROTECTED' }
          );
        }

        if (newStatus === 'active') {
          if (target.password_hash === null || target.email_verified_at === null) {
            throw new AppError(
              'Cannot activate an account without a verified email and configured password.',
              { statusCode: 409, code: 'ACCOUNT_INCOMPLETE_FOR_ACTIVATION' }
            );
          }
        }

        await this.userAdminRepository.updateUserAccountStatus(
          { userId: targetUserId, status: newStatus },
          conn
        );

        if (newStatus === 'suspended' || newStatus === 'deactivated') {
          await this.authRepository.revokeAllUserSessions(targetUserId, conn);
        }

        await this.auditRepository.record(
          {
            actorUserId: adminUserId,
            action: `admin.user.status_${newStatus}`,
            resourceType: 'user',
            resourceId: targetUserId,
            ipAddress,
          },
          conn
        );

        return this.authRepository.findUserById(targetUserId, conn);
      }
    );

    return toPublicUser(updated);
  }

  /**
   * Creates a new active user account provisioned directly by an administrator.
   */
  async createUser({ fullName, email, phone, role, password, adminUserId, ipAddress }) {
    const passwordHash = await hashPassword(password);

    const created = await this.userAdminRepository.withTransaction(
      async (conn) => {
        const existing = await this.userAdminRepository.findUserByEmail(
          email,
          conn
        );
        if (existing) {
          throw new AppError('An account with this email already exists.', {
            statusCode: 409,
            code: 'EMAIL_ALREADY_EXISTS',
          });
        }

        const roleRow = await this.userAdminRepository.findRoleByName(
          role,
          conn
        );
        if (!roleRow) {
          throw new AppError('Invalid role specified.', {
            statusCode: 400,
            code: 'INVALID_ROLE',
          });
        }

        let newUserId;
        try {
          newUserId = await this.userAdminRepository.createUser(
            {
              roleId: roleRow.id,
              fullName,
              email,
              phone,
              passwordHash,
            },
            conn
          );
        } catch (err) {
          if (err && err.code === 'ER_DUP_ENTRY') {
            throw new AppError('An account with this email already exists.', {
              statusCode: 409,
              code: 'EMAIL_ALREADY_EXISTS',
            });
          }
          throw err;
        }

        await this.auditRepository.record(
          {
            actorUserId: adminUserId,
            action: 'admin.user.created',
            resourceType: 'user',
            resourceId: newUserId,
            ipAddress,
          },
          conn
        );

        return this.authRepository.findUserById(newUserId, conn);
      }
    );

    return toPublicUser(created);
  }

  /**
   * Updates editable user details (full_name, phone, role).
   * - Prevents an admin from removing their own admin role.
   * - Prevents demoting the last active administrator.
   * - Revokes active sessions if role changes.
   */
  async updateUser({ targetUserId, fullName, phone, role, adminUserId, ipAddress }) {
    if (targetUserId === adminUserId && role !== undefined && role !== 'admin') {
      throw new AppError(
        'Administrators cannot remove their own admin role.',
        { statusCode: 403, code: 'SELF_ROLE_CHANGE_FORBIDDEN' }
      );
    }

    const updated = await this.userAdminRepository.withTransaction(
      async (conn) => {
        let activeAdminCount = null;
        if (role !== undefined && role !== 'admin') {
          activeAdminCount =
            await this.userAdminRepository.countActiveAdminsForUpdate(conn);
        }

        const target = await this.userAdminRepository.findUserByIdForUpdate(
          targetUserId,
          conn
        );
        if (!target) {
          throw new AppError('User account not found.', {
            statusCode: 404,
            code: 'USER_NOT_FOUND',
          });
        }

        if (
          target.role_name === 'admin' &&
          target.account_status === 'active' &&
          role !== undefined &&
          role !== 'admin' &&
          activeAdminCount <= 1
        ) {
          throw new AppError(
            'Cannot demote the last active administrator account.',
            { statusCode: 409, code: 'LAST_ADMIN_PROTECTED' }
          );
        }

        let nextRoleId = target.role_id;
        const roleChanged = role !== undefined && role !== target.role_name;
        if (roleChanged) {
          const roleRow = await this.userAdminRepository.findRoleByName(
            role,
            conn
          );
          if (!roleRow) {
            throw new AppError('Invalid role specified.', {
              statusCode: 400,
              code: 'INVALID_ROLE',
            });
          }
          nextRoleId = roleRow.id;
        }

        await this.userAdminRepository.updateUserDetails(
          {
            userId: targetUserId,
            fullName: fullName !== undefined ? fullName : target.full_name,
            phone: phone !== undefined ? phone : target.phone,
            roleId: nextRoleId,
          },
          conn
        );

        if (roleChanged) {
          await this.authRepository.revokeAllUserSessions(targetUserId, conn);
        }

        await this.auditRepository.record(
          {
            actorUserId: adminUserId,
            action: 'admin.user.updated',
            resourceType: 'user',
            resourceId: targetUserId,
            ipAddress,
          },
          conn
        );

        return this.authRepository.findUserById(targetUserId, conn);
      }
    );

    return toPublicUser(updated);
  }

  /**
   * Safe soft-delete: marks account as 'deactivated', revokes all active
   * sessions, preserves foreign-key audit/application history, and logs action.
   */
  async deleteUser({ targetUserId, adminUserId, ipAddress }) {
    if (targetUserId === adminUserId) {
      throw new AppError('Administrators cannot delete their own account.', {
        statusCode: 403,
        code: 'SELF_DELETE_FORBIDDEN',
      });
    }

    const updated = await this.userAdminRepository.withTransaction(
      async (conn) => {
        const activeAdminCount =
          await this.userAdminRepository.countActiveAdminsForUpdate(conn);

        const target = await this.userAdminRepository.findUserByIdForUpdate(
          targetUserId,
          conn
        );
        if (!target) {
          throw new AppError('User account not found.', {
            statusCode: 404,
            code: 'USER_NOT_FOUND',
          });
        }

        if (
          target.role_name === 'admin' &&
          target.account_status === 'active' &&
          activeAdminCount <= 1
        ) {
          throw new AppError(
            'Cannot delete the last active administrator account.',
            { statusCode: 409, code: 'LAST_ADMIN_PROTECTED' }
          );
        }

        await this.userAdminRepository.updateUserAccountStatus(
          { userId: targetUserId, status: 'deactivated' },
          conn
        );

        await this.authRepository.revokeAllUserSessions(targetUserId, conn);

        await this.auditRepository.record(
          {
            actorUserId: adminUserId,
            action: 'admin.user.deleted',
            resourceType: 'user',
            resourceId: targetUserId,
            ipAddress,
          },
          conn
        );

        return this.authRepository.findUserById(targetUserId, conn);
      }
    );

    return toPublicUser(updated);
  }
}
