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
import { EmailService } from '../src/services/email.service.js';
import { hashPassword } from '../src/utils/crypto.js';

const TEST_ENV_PATH = 'C:\\xampp\\dmeas-secrets\\backend.test.env';

function loadIsolatedTestEnv() {
  assert.ok(
    fs.existsSync(TEST_ENV_PATH),
    `Isolated test env file missing at ${TEST_ENV_PATH}`
  );
  const parsedFile = dotenv.parse(fs.readFileSync(TEST_ENV_PATH, 'utf8'));
  const env = getEnv(parsedFile);
  assert.equal(
    env.DB_NAME,
    'dmeas_test',
    'Auth integration tests MUST run strictly against isolated dmeas_test.'
  );
  return env;
}

function extractTokenFromEmail(text) {
  const match = text.match(/token=([a-f0-9]+)/i);
  assert.ok(match, 'Expected token query parameter in email body.');
  return match[1];
}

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

describe('DMEAS Phase 4 Real Authentication APIs (Isolated dmeas_test)', () => {
  let env;
  let dbPool;
  let sentEmails;
  let app;
  let appWithoutSmtp;

  async function cleanTestTables() {
    await dbPool.execute('DELETE FROM audit_logs');
    await dbPool.execute('DELETE FROM auth_sessions');
    await dbPool.execute('DELETE FROM password_reset_tokens');
    await dbPool.execute('DELETE FROM account_activation_tokens');
    await dbPool.execute('DELETE FROM users');
  }

  before(async () => {
    env = loadIsolatedTestEnv();
    dbPool = createDatabasePool(env);
    await cleanTestTables();

    sentEmails = [];
    // Test-only nodemailer-compatible spy transporter strictly inside tests/
    const testSpyTransporter = {
      async sendMail(mailOptions) {
        sentEmails.push(mailOptions);
        return { messageId: `test-${sentEmails.length}` };
      },
    };

    const testEmailService = new EmailService(env, {
      transporter: testSpyTransporter,
    });

    app = createApp({
      env,
      dbPool,
      emailService: testEmailService,
      rateLimitOptions: { limit: 10000 },
      disableAuthRateLimits: true,
    });

    // Real EmailService with no SMTP configured (tests honest 503 behavior)
    appWithoutSmtp = createApp({
      env,
      dbPool,
      emailService: new EmailService(env),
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

  it('returns honest 503 EMAIL_SERVICE_UNAVAILABLE when SMTP is not configured and leaves no orphan user', async () => {
    const res = await request(appWithoutSmtp).post('/api/auth/register').send({
      fullName: 'No Smtp User',
      email: 'nosmtp@example.test',
      phone: '0771234567',
      password: 'Password123',
    });

    assert.equal(res.status, 503);
    assert.equal(res.body.success, false);
    assert.equal(res.body.error.code, 'EMAIL_SERVICE_UNAVAILABLE');

    const [rows] = await dbPool.execute(
      'SELECT COUNT(*) AS cnt FROM users WHERE email = ?',
      ['nosmtp@example.test']
    );
    assert.equal(rows[0].cnt, 0);
  });

  it('rejects client-supplied role during registration and enforces strict validation', async () => {
    const res = await request(app).post('/api/auth/register').send({
      fullName: 'Role Injection Attempt',
      email: 'inject@example.test',
      phone: '0771234567',
      password: 'Password123',
      role: 'admin',
    });

    assert.equal(res.status, 400);
    assert.equal(res.body.error.code, 'VALIDATION_ERROR');
  });

  it('executes full civilian registration, Argon2id hashing, duplicate-email protection, resend, and single-use verification', async () => {
    sentEmails.length = 0;

    // 1. Register civilian
    const regRes = await request(app).post('/api/auth/register').send({
      fullName: 'Amina Perera',
      email: '  Amina.Perera@Example.Test  ',
      phone: '+94 77 123 4567',
      password: 'CivilianPass1',
    });

    assert.equal(regRes.status, 202);
    assert.equal(regRes.body.success, true);
    assert.equal(sentEmails.length, 1);
    const firstToken = extractTokenFromEmail(sentEmails[0].text);

    // Verify DB state: Argon2id hash, pending_verification, normalized email, hashed token
    const [users] = await dbPool.execute(
      'SELECT id, email, password_hash, account_status, email_verified_at FROM users WHERE email = ?',
      ['amina.perera@example.test']
    );
    assert.equal(users.length, 1);
    assert.ok(users[0].password_hash.startsWith('$argon2id$'));
    assert.equal(users[0].account_status, 'pending_verification');
    assert.equal(users[0].email_verified_at, null);

    const [tokens] = await dbPool.execute(
      'SELECT token_hash FROM account_activation_tokens WHERE user_id = ?',
      [users[0].id]
    );
    assert.equal(tokens.length, 1);
    assert.notEqual(tokens[0].token_hash, firstToken);
    assert.equal(tokens[0].token_hash.length, 64);

    // 2. Duplicate email returns generic 202 without creating a second account or sending another email
    const dupRes = await request(app).post('/api/auth/register').send({
      fullName: 'Duplicate Attempt',
      email: 'amina.perera@example.test',
      phone: '0779999999',
      password: 'AnotherPass1',
    });
    assert.equal(dupRes.status, 202);
    assert.equal(sentEmails.length, 1);

    // 3. Unverified civilian cannot sign in (generic 401 prevents enumeration)
    const unverifiedLogin = await request(app).post('/api/auth/login').send({
      email: 'amina.perera@example.test',
      password: 'CivilianPass1',
    });
    assert.equal(unverifiedLogin.status, 401);
    assert.equal(unverifiedLogin.body.error.code, 'INVALID_CREDENTIALS');

    // 4. Resend verification invalidates firstToken and issues secondToken
    const resendRes = await request(app)
      .post('/api/auth/resend-verification')
      .send({ email: 'amina.perera@example.test' });
    assert.equal(resendRes.status, 200);
    assert.equal(sentEmails.length, 2);
    const secondToken = extractTokenFromEmail(sentEmails[1].text);

    // First token is now invalidated
    const oldTokenRes = await request(app)
      .post('/api/auth/verify-email')
      .send({ token: firstToken });
    assert.equal(oldTokenRes.status, 400);
    assert.equal(oldTokenRes.body.error.code, 'INVALID_OR_EXPIRED_TOKEN');

    // 5. Verify with secondToken succeeds and activates account
    const verifyRes = await request(app)
      .post('/api/auth/verify-email')
      .send({ token: secondToken });
    assert.equal(verifyRes.status, 200);
    assert.equal(verifyRes.body.success, true);

    // Reusing secondToken fails (single-use)
    const reuseVerifyRes = await request(app)
      .post('/api/auth/verify-email')
      .send({ token: secondToken });
    assert.equal(reuseVerifyRes.status, 400);
  });

  it('rejects expired verification tokens', async () => {
    const [users] = await dbPool.execute(
      'SELECT id FROM users WHERE email = ?',
      ['amina.perera@example.test']
    );
    const expiredRaw = 'a'.repeat(64);
    const { hashToken } = await import('../src/utils/crypto.js');
    await dbPool.execute(
      `INSERT INTO account_activation_tokens (user_id, token_hash, purpose, expires_at, used_at, created_at)
       VALUES (?, ?, 'civilian_email_verification', DATE_SUB(UTC_TIMESTAMP(), INTERVAL 5 MINUTE), NULL, DATE_SUB(UTC_TIMESTAMP(), INTERVAL 65 MINUTE))`,
      [users[0].id, hashToken(expiredRaw)]
    );

    const res = await request(app)
      .post('/api/auth/verify-email')
      .send({ token: expiredRaw });
    assert.equal(res.status, 400);
    assert.equal(res.body.error.code, 'INVALID_OR_EXPIRED_TOKEN');
  });

  it('supports mobile login, profile GET/PATCH restrictions, refresh rotation, replay revocation, and logout', async () => {
    // 1. Mobile login succeeds for active verified civilian
    const loginRes = await request(app).post('/api/auth/login').send({
      email: 'amina.perera@example.test',
      password: 'CivilianPass1',
    });
    assert.equal(loginRes.status, 200);
    const { accessToken, refreshToken, user } = loginRes.body.data;
    assert.equal(user.role, 'civilian');
    assert.ok(accessToken);
    assert.ok(refreshToken);

    // Civilian is rejected on admin login
    const adminReject = await request(app).post('/api/auth/admin/login').send({
      email: 'amina.perera@example.test',
      password: 'CivilianPass1',
    });
    assert.equal(adminReject.status, 401);

    // 2. Unauthenticated /api/users/me returns 401
    const unauthMe = await request(app).get('/api/users/me');
    assert.equal(unauthMe.status, 401);

    // 3. Authenticated GET /api/users/me returns safe user profile
    const meRes = await request(app)
      .get('/api/users/me')
      .set('Authorization', `Bearer ${accessToken}`);
    assert.equal(meRes.status, 200);
    assert.equal(meRes.body.data.user.email, 'amina.perera@example.test');
    assert.equal(meRes.body.data.user.password_hash, undefined);

    // 4. PATCH /api/users/me rejects unauthorized fields like role
    const badPatch = await request(app)
      .patch('/api/users/me')
      .set('Authorization', `Bearer ${accessToken}`)
      .send({ fullName: 'Amina Updated', role: 'admin' });
    assert.equal(badPatch.status, 400);
    assert.equal(badPatch.body.error.code, 'VALIDATION_ERROR');

    // Valid PATCH updates fullName & phone
    const goodPatch = await request(app)
      .patch('/api/users/me')
      .set('Authorization', `Bearer ${accessToken}`)
      .send({ fullName: 'Amina K. Perera', phone: '0775554444' });
    assert.equal(goodPatch.status, 200);
    assert.equal(goodPatch.body.data.user.fullName, 'Amina K. Perera');
    assert.equal(goodPatch.body.data.user.phone, '0775554444');

    // 5. Refresh rotates refresh token transactionally
    const refreshRes = await request(app)
      .post('/api/auth/refresh')
      .send({ refreshToken });
    assert.equal(refreshRes.status, 200);
    const rotatedAccess = refreshRes.body.data.accessToken;
    const rotatedRefresh = refreshRes.body.data.refreshToken;
    assert.notEqual(rotatedRefresh, refreshToken);

    // 6. Replay of old refreshToken triggers reuse detection & revokes all active sessions
    const replayRes = await request(app)
      .post('/api/auth/refresh')
      .send({ refreshToken });
    assert.equal(replayRes.status, 401);

    // Rotated token was also revoked due to replay detection
    const afterReplayRefresh = await request(app)
      .post('/api/auth/refresh')
      .send({ refreshToken: rotatedRefresh });
    assert.equal(afterReplayRefresh.status, 401);

    const afterReplayMe = await request(app)
      .get('/api/users/me')
      .set('Authorization', `Bearer ${rotatedAccess}`);
    assert.equal(afterReplayMe.status, 401);

    // 7. Fresh login + logout invalidates session immediately
    const freshLogin = await request(app).post('/api/auth/login').send({
      email: 'amina.perera@example.test',
      password: 'CivilianPass1',
    });
    assert.equal(freshLogin.status, 200);

    const logoutRes = await request(app)
      .post('/api/auth/logout')
      .set('Authorization', `Bearer ${freshLogin.body.data.accessToken}`)
      .send({ refreshToken: freshLogin.body.data.refreshToken });
    assert.equal(logoutRes.status, 200);

    const postLogoutMe = await request(app)
      .get('/api/users/me')
      .set('Authorization', `Bearer ${freshLogin.body.data.accessToken}`);
    assert.equal(postLogoutMe.status, 401);
  });

  it('enforces separate admin cookie + CSRF auth, officer mobile-only login, and prevents client token confusion', async () => {
    const [roles] = await dbPool.execute('SELECT id, name FROM roles');
    const roleMap = Object.fromEntries(roles.map((r) => [r.name, r.id]));

    const officerHash = await hashPassword('OfficerPass1');
    const adminHash = await hashPassword('AdminPass123');

    await dbPool.execute(
      `INSERT INTO users (role_id, full_name, email, phone, password_hash, account_status, email_verified_at, created_at, updated_at)
       VALUES (?, 'Test Officer', 'officer@example.test', '0711111111', ?, 'active', UTC_TIMESTAMP(), UTC_TIMESTAMP(), UTC_TIMESTAMP())`,
      [roleMap.officer, officerHash]
    );
    await dbPool.execute(
      `INSERT INTO users (role_id, full_name, email, phone, password_hash, account_status, email_verified_at, created_at, updated_at)
       VALUES (?, 'Test Admin', 'admin@example.test', '0712222222', ?, 'active', UTC_TIMESTAMP(), UTC_TIMESTAMP(), UTC_TIMESTAMP())`,
      [roleMap.admin, adminHash]
    );

    // Active officer logs in on mobile endpoint, rejected on admin endpoint
    const officerMobile = await request(app).post('/api/auth/login').send({
      email: 'officer@example.test',
      password: 'OfficerPass1',
    });
    assert.equal(officerMobile.status, 200);
    assert.equal(officerMobile.body.data.user.role, 'officer');

    const officerAdmin = await request(app).post('/api/auth/admin/login').send({
      email: 'officer@example.test',
      password: 'OfficerPass1',
    });
    assert.equal(officerAdmin.status, 401);

    // Admin rejected on mobile login
    const adminMobile = await request(app).post('/api/auth/login').send({
      email: 'admin@example.test',
      password: 'AdminPass123',
    });
    assert.equal(adminMobile.status, 401);

    // Admin logs in on /api/auth/admin/login -> HttpOnly cookie + CSRF cookie, NO refreshToken in body
    const adminLogin = await request(app).post('/api/auth/admin/login').send({
      email: 'admin@example.test',
      password: 'AdminPass123',
    });
    assert.equal(adminLogin.status, 200);
    assert.equal(adminLogin.body.data.refreshToken, undefined);
    assert.ok(adminLogin.body.data.csrfToken);

    const cookies = parseCookieHeader(adminLogin.headers['set-cookie']);
    assert.ok(cookies[ADMIN_REFRESH_COOKIE_NAME]);
    assert.ok(cookies[ADMIN_CSRF_COOKIE_NAME]);

    // Admin refresh without CSRF header is blocked (403)
    const missingCsrf = await request(app)
      .post('/api/auth/refresh')
      .set(
        'Cookie',
        `${ADMIN_REFRESH_COOKIE_NAME}=${cookies[ADMIN_REFRESH_COOKIE_NAME]}; ${ADMIN_CSRF_COOKIE_NAME}=${cookies[ADMIN_CSRF_COOKIE_NAME]}`
      );
    assert.equal(missingCsrf.status, 403);
    assert.equal(missingCsrf.body.error.code, 'CSRF_TOKEN_INVALID');

    // Cross-client confusion prevented: sending admin cookie token in mobile JSON body fails (401)
    const crossClientConfusion = await request(app)
      .post('/api/auth/refresh')
      .send({ refreshToken: cookies[ADMIN_REFRESH_COOKIE_NAME] });
    assert.equal(crossClientConfusion.status, 401);

    // Valid admin refresh with matching CSRF header succeeds and rotates cookies
    const validAdminRefresh = await request(app)
      .post('/api/auth/refresh')
      .set('Origin', 'http://127.0.0.1:5173')
      .set(
        'Cookie',
        `${ADMIN_REFRESH_COOKIE_NAME}=${cookies[ADMIN_REFRESH_COOKIE_NAME]}; ${ADMIN_CSRF_COOKIE_NAME}=${cookies[ADMIN_CSRF_COOKIE_NAME]}`
      )
      .set('X-CSRF-Token', cookies[ADMIN_CSRF_COOKIE_NAME]);
    assert.equal(validAdminRefresh.status, 200);
    assert.equal(validAdminRefresh.body.data.refreshToken, undefined);

    const rotatedCookies = parseCookieHeader(
      validAdminRefresh.headers['set-cookie']
    );

    // Valid admin logout with CSRF succeeds and clears cookies
    const adminLogout = await request(app)
      .post('/api/auth/logout')
      .set('Origin', 'http://127.0.0.1:5173')
      .set(
        'Cookie',
        `${ADMIN_REFRESH_COOKIE_NAME}=${rotatedCookies[ADMIN_REFRESH_COOKIE_NAME]}; ${ADMIN_CSRF_COOKIE_NAME}=${rotatedCookies[ADMIN_CSRF_COOKIE_NAME]}`
      )
      .set('X-CSRF-Token', rotatedCookies[ADMIN_CSRF_COOKIE_NAME]);
    assert.equal(adminLogout.status, 200);
  });

  it('executes non-enumerating forgot-password, single-use reset-password, and revokes all active sessions', async () => {
    sentEmails.length = 0;

    // Sign in civilian first to obtain an active session
    const activeLogin = await request(app).post('/api/auth/login').send({
      email: 'amina.perera@example.test',
      password: 'CivilianPass1',
    });
    assert.equal(activeLogin.status, 200);
    const { accessToken, refreshToken } = activeLogin.body.data;

    // Unknown email returns identical generic 200 without sending email
    const unknownForgot = await request(app)
      .post('/api/auth/forgot-password')
      .send({ email: 'doesnotexist@example.test' });
    assert.equal(unknownForgot.status, 200);
    assert.equal(sentEmails.length, 0);

    // Known email returns identical generic 200 and sends reset token
    const knownForgot = await request(app)
      .post('/api/auth/forgot-password')
      .send({ email: 'amina.perera@example.test' });
    assert.equal(knownForgot.status, 200);
    assert.equal(knownForgot.body.message, unknownForgot.body.message);
    assert.equal(sentEmails.length, 1);

    const resetToken = extractTokenFromEmail(sentEmails[0].text);

    // Complete password reset
    const resetRes = await request(app).post('/api/auth/reset-password').send({
      token: resetToken,
      newPassword: 'NewSecurePass2',
    });
    assert.equal(resetRes.status, 200);

    // Reusing reset token fails
    const reuseReset = await request(app)
      .post('/api/auth/reset-password')
      .send({
        token: resetToken,
        newPassword: 'AnotherPass3',
      });
    assert.equal(reuseReset.status, 400);

    // Previously active session (access & refresh) is revoked immediately
    const oldAccessCheck = await request(app)
      .get('/api/users/me')
      .set('Authorization', `Bearer ${accessToken}`);
    assert.equal(oldAccessCheck.status, 401);

    const oldRefreshCheck = await request(app)
      .post('/api/auth/refresh')
      .send({ refreshToken });
    assert.equal(oldRefreshCheck.status, 401);

    // Old password fails; new password succeeds
    const oldPwLogin = await request(app).post('/api/auth/login').send({
      email: 'amina.perera@example.test',
      password: 'CivilianPass1',
    });
    assert.equal(oldPwLogin.status, 401);

    const newPwLogin = await request(app).post('/api/auth/login').send({
      email: 'amina.perera@example.test',
      password: 'NewSecurePass2',
    });
    assert.equal(newPwLogin.status, 200);
  });
});
