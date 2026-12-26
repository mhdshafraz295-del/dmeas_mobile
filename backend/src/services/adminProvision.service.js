import crypto from 'node:crypto';
import { AppError } from '../utils/appError.js';
import { hashPassword, timingSafeStringEqual } from '../utils/crypto.js';

const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const PHONE_REGEX = /^\+?[0-9\s\-()]{9,20}$/;

export function validateAdminProvisionInput({ fullName, email, phone, password }) {
  const cleanName = String(fullName || '').trim();
  const cleanEmail = String(email || '').trim().toLowerCase();
  const cleanPhone = String(phone || '').trim();
  const rawPassword = String(password || '');

  if (cleanName.length < 2 || cleanName.length > 120) {
    throw new AppError('Full name must be between 2 and 120 characters.', {
      statusCode: 400,
      code: 'VALIDATION_ERROR',
    });
  }
  if (!EMAIL_REGEX.test(cleanEmail) || cleanEmail.length > 255) {
    throw new AppError('Enter a valid email address.', {
      statusCode: 400,
      code: 'VALIDATION_ERROR',
    });
  }
  const phoneDigits = cleanPhone.replace(/\D/g, '');
  if (!PHONE_REGEX.test(cleanPhone) || phoneDigits.length < 9 || phoneDigits.length > 15) {
    throw new AppError('Enter a valid phone number (9 to 15 digits).', {
      statusCode: 400,
      code: 'VALIDATION_ERROR',
    });
  }
  if (
    rawPassword.length < 12 ||
    rawPassword.length > 128 ||
    !/[A-Z]/.test(rawPassword) ||
    !/[a-z]/.test(rawPassword) ||
    !/[0-9]/.test(rawPassword)
  ) {
    throw new AppError(
      'Administrator password must be 12–128 characters and include uppercase, lowercase, and a number.',
      { statusCode: 400, code: 'WEAK_ADMIN_PASSWORD' }
    );
  }

  return {
    fullName: cleanName,
    email: cleanEmail,
    phone: cleanPhone,
    password: rawPassword,
  };
}

/**
 * Generates a cryptographically secure 8-character uppercase hex verification
 * code for CLI email-ownership confirmation.
 */
export function generateEmailOwnershipCode() {
  return crypto.randomBytes(4).toString('hex').toUpperCase();
}

export class AdminProvisionService {
  constructor({ dbPool, emailService, auditRepository }) {
    this.dbPool = dbPool;
    this.emailService = emailService;
    this.auditRepository = auditRepository;
  }

  async ensureFirstAdminEligible(email) {
    const [adminRows] = await this.dbPool.execute(
      `SELECT COUNT(*) AS cnt
       FROM users u
       INNER JOIN roles r ON r.id = u.role_id
       WHERE r.name = 'admin'`
    );
    if (Number(adminRows[0]?.cnt ?? 0) > 0) {
      throw new AppError(
        'An administrator account already exists. First-admin provisioning is blocked to prevent duplicate admin accounts.',
        { statusCode: 409, code: 'FIRST_ADMIN_ALREADY_EXISTS' }
      );
    }

    if (email) {
      const [emailRows] = await this.dbPool.execute(
        'SELECT id FROM users WHERE email = ? LIMIT 1',
        [email.trim().toLowerCase()]
      );
      if (emailRows.length > 0) {
        throw new AppError(
          'An account with this email address already exists.',
          { statusCode: 409, code: 'EMAIL_ALREADY_EXISTS' }
        );
      }
    }
  }

  async sendOwnershipVerificationCode({ fullName, email, code, ttlMinutes = 10 }) {
    if (!this.emailService.isConfigured) {
      throw new AppError(
        'SMTP is not configured. Configure real SMTP credentials in backend.env before provisioning the first administrator.',
        { statusCode: 503, code: 'EMAIL_SERVICE_UNAVAILABLE' }
      );
    }

    await this.emailService.transporter.sendMail({
      from: this.emailService.fromAddress || 'no-reply@dmeas.local',
      to: email,
      subject: 'DMEAS — First Administrator Email Verification Code',
      text: [
        `Hello ${fullName},`,
        '',
        'A CLI first-administrator provisioning request was started for this email address.',
        `Your single-use verification code is: ${code}`,
        '',
        `This code expires in ${ttlMinutes} minutes.`,
        'If you did not initiate this command, stop immediately and secure your environment.',
      ].join('\n'),
    });
  }

  /**
   * Completes first-admin provisioning inside a single ACID transaction after
   * verifying the email-ownership code using constant-time comparison.
   */
  async createFirstAdmin({
    fullName,
    email,
    phone,
    password,
    expectedCode,
    submittedCode,
    codeExpiresAtMs,
  }) {
    const validated = validateAdminProvisionInput({
      fullName,
      email,
      phone,
      password,
    });

    if (Date.now() > codeExpiresAtMs) {
      throw new AppError('Email verification code has expired.', {
        statusCode: 400,
        code: 'VERIFICATION_CODE_EXPIRED',
      });
    }

    const normalizedSubmitted = String(submittedCode || '').trim().toUpperCase();
    if (!timingSafeStringEqual(expectedCode, normalizedSubmitted)) {
      throw new AppError('Invalid email verification code.', {
        statusCode: 400,
        code: 'INVALID_VERIFICATION_CODE',
      });
    }

    const passwordHash = await hashPassword(validated.password);

    const connection = await this.dbPool.getConnection();
    try {
      await connection.query("SET time_zone = '+00:00'");
      await connection.beginTransaction();

      // Lock the 'admin' role row to prevent concurrent duplicate admin creation.
      const [roleRows] = await connection.execute(
        "SELECT id FROM roles WHERE name = 'admin' LIMIT 1 FOR UPDATE"
      );
      if (roleRows.length === 0) {
        throw new AppError('Required admin role is missing in database.', {
          statusCode: 500,
          code: 'MISSING_ADMIN_ROLE',
        });
      }
      const adminRoleId = roleRows[0].id;

      const [existingAdmins] = await connection.execute(
        'SELECT id FROM users WHERE role_id = ? LIMIT 1 FOR UPDATE',
        [adminRoleId]
      );
      if (existingAdmins.length > 0) {
        throw new AppError(
          'An administrator account already exists. Duplicate first-admin provisioning is forbidden.',
          { statusCode: 409, code: 'FIRST_ADMIN_ALREADY_EXISTS' }
        );
      }

      const [existingEmail] = await connection.execute(
        'SELECT id FROM users WHERE email = ? LIMIT 1 FOR UPDATE',
        [validated.email]
      );
      if (existingEmail.length > 0) {
        throw new AppError(
          'An account with this email address already exists.',
          { statusCode: 409, code: 'EMAIL_ALREADY_EXISTS' }
        );
      }

      const [insertRes] = await connection.execute(
        `INSERT INTO users
           (role_id, full_name, email, phone, password_hash, account_status,
            email_verified_at, created_at, updated_at)
         VALUES (?, ?, ?, ?, ?, 'active', UTC_TIMESTAMP(), UTC_TIMESTAMP(), UTC_TIMESTAMP())`,
        [
          adminRoleId,
          validated.fullName,
          validated.email,
          validated.phone,
          passwordHash,
        ]
      );
      const adminUserId = Number(insertRes.insertId);

      await this.auditRepository.record(
        {
          actorUserId: adminUserId,
          action: 'admin.first_provisioned.cli',
          resourceType: 'user',
          resourceId: adminUserId,
          ipAddress: '127.0.0.1',
        },
        connection
      );

      await connection.commit();
      return {
        id: adminUserId,
        fullName: validated.fullName,
        email: validated.email,
        phone: validated.phone,
        role: 'admin',
        accountStatus: 'active',
      };
    } catch (error) {
      await connection.rollback();
      throw error;
    } finally {
      connection.release();
    }
  }
}
