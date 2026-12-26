import assert from 'node:assert/strict';
import fs from 'node:fs';
import { after, before, describe, it } from 'node:test';
import dotenv from 'dotenv';
import request from 'supertest';
import { createApp } from '../src/app.js';
import { createDatabasePool } from '../src/config/database.js';
import { getEnv } from '../src/config/env.js';
import {
  ADMIN_CSRF_COOKIE_NAME,
  ADMIN_REFRESH_COOKIE_NAME,
} from '../src/middleware/csrf.js';
import { AuditRepository } from '../src/repositories/audit.repository.js';
import {
  AdminProvisionService,
  generateEmailOwnershipCode,
} from '../src/services/adminProvision.service.js';
import { EmailService } from '../src/services/email.service.js';

const TEST_ENV_PATH = 'C:\\xampp\\dmeas-secrets\\backend.test.env';

function parseCookieHeader(setCookieHeaders = []) {
  const jar = {};
  for (const raw of setCookieHeaders) {
    const [pair] = raw.split(';');
    const eqIndex = pair.indexOf('=');
    if (eqIndex > 0) {
      jar[pair.slice(0, eqIndex).trim()] = pair.slice(eqIndex + 1).trim();
    }
  }
  return jar;
}

describe('DMEAS Secure First-Admin CLI Provisioning & Dashboard API Flow (Isolated dmeas_test)', () => {
  let env;
  let dbPool;
  let sentEmails;
  let provisionService;
  let app;

  async function cleanTestTables() {
    await dbPool.execute('DELETE FROM audit_logs');
    await dbPool.execute('DELETE FROM auth_sessions');
    await dbPool.execute('DELETE FROM password_reset_tokens');
    await dbPool.execute('DELETE FROM account_activation_tokens');
    await dbPool.execute('DELETE FROM officer_application_verification_tokens');
    await dbPool.execute('DELETE FROM officer_application_documents');
    await dbPool.execute('UPDATE officer_applications SET previous_application_id = NULL');
    await dbPool.execute('DELETE FROM officer_applications');
    await dbPool.execute('DELETE FROM users');
  }

  before(async () => {
    assert.ok(fs.existsSync(TEST_ENV_PATH), `Missing ${TEST_ENV_PATH}`);
    const parsed = dotenv.parse(fs.readFileSync(TEST_ENV_PATH, 'utf8'));
    env = getEnv(parsed);
    assert.equal(env.DB_NAME, 'dmeas_test');

    dbPool = createDatabasePool(env);
    await cleanTestTables();

    sentEmails = [];
    const testTransporter = {
      async verify() {
        return true;
      },
      async sendMail(mailOptions) {
        sentEmails.push(mailOptions);
        return { messageId: `prov-${sentEmails.length}` };
      },
    };

    const emailService = new EmailService(env, { transporter: testTransporter });
    const auditRepository = new AuditRepository(dbPool);
    provisionService = new AdminProvisionService({
      dbPool,
      emailService,
      auditRepository,
    });

    app = createApp({
      env,
      dbPool,
      emailService,
      rateLimitOptions: { limit: 10000 },
      disableAuthRateLimits: true,
    });
  });

  after(async () => {
    if (dbPool) {
      await cleanTestTables();
      await dbPool.end();
    }
  });

  it('rejects weak password, wrong verification code, and expired code without creating an admin', async () => {
    const code = generateEmailOwnershipCode();
    const future = Date.now() + 600000;

    await assert.rejects(
      () =>
        provisionService.createFirstAdmin({
          fullName: 'First Admin',
          email: 'first.admin@dmeas.test',
          phone: '0771234567',
          password: 'short',
          expectedCode: code,
          submittedCode: code,
          codeExpiresAtMs: future,
        }),
      (err) => err.code === 'WEAK_ADMIN_PASSWORD'
    );

    await assert.rejects(
      () =>
        provisionService.createFirstAdmin({
          fullName: 'First Admin',
          email: 'first.admin@dmeas.test',
          phone: '0771234567',
          password: 'StrongAdminPass123',
          expectedCode: code,
          submittedCode: '00000000',
          codeExpiresAtMs: future,
        }),
      (err) => err.code === 'INVALID_VERIFICATION_CODE'
    );

    await assert.rejects(
      () =>
        provisionService.createFirstAdmin({
          fullName: 'First Admin',
          email: 'first.admin@dmeas.test',
          phone: '0771234567',
          password: 'StrongAdminPass123',
          expectedCode: code,
          submittedCode: code,
          codeExpiresAtMs: Date.now() - 1000,
        }),
      (err) => err.code === 'VERIFICATION_CODE_EXPIRED'
    );

    const [rows] = await dbPool.execute('SELECT COUNT(*) AS cnt FROM users');
    assert.equal(rows[0].cnt, 0);
  });

  it('provisions first admin after email verification, prevents duplicates, and verifies full admin login + dashboard API flow', async () => {
    sentEmails.length = 0;
    await provisionService.ensureFirstAdminEligible('first.admin@dmeas.test');

    const code = generateEmailOwnershipCode();
    await provisionService.sendOwnershipVerificationCode({
      fullName: 'First Admin',
      email: 'first.admin@dmeas.test',
      code,
    });
    assert.equal(sentEmails.length, 1);
    assert.ok(sentEmails[0].text.includes(code));

    const created = await provisionService.createFirstAdmin({
      fullName: 'First Admin',
      email: 'first.admin@dmeas.test',
      phone: '+94 77 123 4567',
      password: 'StrongAdminPass123',
      expectedCode: code,
      submittedCode: code.toLowerCase(),
      codeExpiresAtMs: Date.now() + 600000,
    });

    assert.equal(created.role, 'admin');
    assert.equal(created.accountStatus, 'active');

    // Verify Argon2id hash & audit log entry
    const [dbUsers] = await dbPool.execute(
      'SELECT password_hash, email_verified_at FROM users WHERE id = ?',
      [created.id]
    );
    assert.ok(dbUsers[0].password_hash.startsWith('$argon2id$'));
    assert.ok(dbUsers[0].email_verified_at !== null);

    const [auditRows] = await dbPool.execute(
      "SELECT action FROM audit_logs WHERE actor_user_id = ? AND action = 'admin.first_provisioned.cli'",
      [created.id]
    );
    assert.equal(auditRows.length, 1);

    // Duplicate first-admin provisioning is blocked
    await assert.rejects(
      () => provisionService.ensureFirstAdminEligible('second.admin@dmeas.test'),
      (err) => err.code === 'FIRST_ADMIN_ALREADY_EXISTS'
    );

    // Real Admin Login -> Dashboard Stats APIs -> Profile -> Refresh -> Logout
    const loginRes = await request(app).post('/api/auth/admin/login').send({
      email: 'first.admin@dmeas.test',
      password: 'StrongAdminPass123',
    });
    assert.equal(loginRes.status, 200);
    const { accessToken, csrfToken } = loginRes.body.data;
    const cookies = parseCookieHeader(loginRes.headers['set-cookie']);

    // Unauthenticated request to /api/admin/audit-logs must be rejected
    const unauthAuditRes = await request(app).get('/api/admin/audit-logs?limit=8');
    assert.equal(unauthAuditRes.status, 401);

    const [appsRes, usersRes, meRes, auditRes] = await Promise.all([
      request(app)
        .get('/api/admin/officer-applications?status=pending_review&limit=5&page=1')
        .set('Authorization', `Bearer ${accessToken}`),
      request(app)
        .get('/api/users?limit=10&page=1')
        .set('Authorization', `Bearer ${accessToken}`),
      request(app)
        .get('/api/users/me')
        .set('Authorization', `Bearer ${accessToken}`),
      request(app)
        .get('/api/admin/audit-logs?limit=8')
        .set('Authorization', `Bearer ${accessToken}`),
    ]);

    assert.equal(appsRes.status, 200);
    assert.equal(appsRes.body.data.pagination.total, 0);
    assert.equal(usersRes.status, 200);
    assert.equal(usersRes.body.data.pagination.total, 1);
    assert.equal(meRes.status, 200);
    assert.equal(meRes.body.data.user.email, 'first.admin@dmeas.test');
    assert.equal(auditRes.status, 200);
    assert.ok(Array.isArray(auditRes.body.data.items));
    assert.ok(auditRes.body.data.items.length >= 1);
    assert.equal(auditRes.body.data.items[0].actorEmail, 'first.admin@dmeas.test');
    assert.equal(auditRes.body.data.items[0].passwordHash, undefined);
    assert.equal(auditRes.body.data.items[0].password_hash, undefined);

    // Export CSV endpoint returns 200 text/csv with UTF-8 BOM and all matching rows
    const exportRes = await request(app)
      .get('/api/admin/audit-logs/export')
      .set('Authorization', `Bearer ${accessToken}`);
    assert.equal(exportRes.status, 200);
    assert.match(exportRes.headers['content-type'], /text\/csv/i);
    assert.match(
      exportRes.headers['content-disposition'],
      /attachment; filename="dmeas-audit-logs-\d{4}-\d{2}-\d{2}\.csv"/
    );
    assert.ok(exportRes.text.startsWith('\uFEFFID,Timestamp,Actor Name,Actor Email'));
    assert.ok(exportRes.text.includes('first.admin@dmeas.test'));

    // Logout clears session cleanly
    const logoutRes = await request(app)
      .post('/api/auth/logout')
      .set('Origin', 'http://127.0.0.1:5173')
      .set(
        'Cookie',
        `${ADMIN_REFRESH_COOKIE_NAME}=${cookies[ADMIN_REFRESH_COOKIE_NAME]}; ${ADMIN_CSRF_COOKIE_NAME}=${cookies[ADMIN_CSRF_COOKIE_NAME]}`
      )
      .set('X-CSRF-Token', csrfToken);
    assert.equal(logoutRes.status, 200);
  });
});
