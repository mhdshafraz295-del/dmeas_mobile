import assert from 'node:assert/strict';
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { after, before, describe, it } from 'node:test';
import dotenv from 'dotenv';
import request from 'supertest';
import { createApp } from '../src/app.js';
import { createDatabasePool } from '../src/config/database.js';
import { getEnv } from '../src/config/env.js';
import { DocumentStorageService } from '../src/services/documentStorage.service.js';
import { EmailService } from '../src/services/email.service.js';
import { hashPassword } from '../src/utils/crypto.js';

const TEST_ENV_PATH = 'C:\\xampp\\dmeas-secrets\\backend.test.env';

const VALID_PDF_BUFFER = Buffer.from('%PDF-1.4\n1 0 obj\n<<>>\nendobj\n%%EOF\n', 'utf8');
const VALID_PNG_BUFFER = Buffer.from([
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d,
]);
const FAKE_PDF_BUFFER = Buffer.from('#!/bin/sh\necho malicious\n', 'utf8');

function extractTokenFromEmail(text) {
  const match = text.match(/token=([a-f0-9]+)/i);
  assert.ok(match, 'Expected token query parameter in email body.');
  return match[1];
}

describe('DMEAS Phase 5A Officer Application & Admin User Management (Isolated dmeas_test)', () => {
  let env;
  let dbPool;
  let tempDocDir;
  let sentEmails;
  let failNextSmtp;
  let app;
  let adminAccessToken;
  let adminUserId;
  let civilianAccessToken;
  let roleMap;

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
    tempDocDir = await fsp.mkdtemp(path.join(os.tmpdir(), 'dmeas-5a-docs-'));
    env = getEnv({
      ...parsed,
      OFFICER_DOCUMENTS_DIR: tempDocDir,
      OFFICER_MAX_DOCUMENTS_PER_APP: '2',
    });
    assert.equal(env.DB_NAME, 'dmeas_test');

    dbPool = createDatabasePool(env);
    await cleanTestTables();

    const [roles] = await dbPool.execute('SELECT id, name FROM roles');
    roleMap = Object.fromEntries(roles.map((r) => [r.name, r.id]));

    // Seed isolated test-only admin & civilian accounts in dmeas_test
    const adminHash = await hashPassword('AdminTestPass1');
    const [adminRes] = await dbPool.execute(
      `INSERT INTO users (role_id, full_name, email, phone, password_hash, account_status, email_verified_at, created_at, updated_at)
       VALUES (?, 'Primary Admin', 'admin1@dmeas.test', '0710000001', ?, 'active', UTC_TIMESTAMP(), UTC_TIMESTAMP(), UTC_TIMESTAMP())`,
      [roleMap.admin, adminHash]
    );
    adminUserId = Number(adminRes.insertId);

    const civHash = await hashPassword('CivilianPass1');
    await dbPool.execute(
      `INSERT INTO users (role_id, full_name, email, phone, password_hash, account_status, email_verified_at, created_at, updated_at)
       VALUES (?, 'Existing Civilian', 'conflict.civilian@dmeas.test', '0770000002', ?, 'active', UTC_TIMESTAMP(), UTC_TIMESTAMP(), UTC_TIMESTAMP())`,
      [roleMap.civilian, civHash]
    );

    sentEmails = [];
    failNextSmtp = false;
    const testTransporter = {
      async sendMail(mailOptions) {
        if (failNextSmtp) {
          failNextSmtp = false;
          throw new Error('Simulated SMTP outage');
        }
        sentEmails.push(mailOptions);
        return { messageId: `test-5a-${sentEmails.length}` };
      },
    };

    app = createApp({
      env,
      dbPool,
      emailService: new EmailService(env, { transporter: testTransporter }),
      documentStorage: new DocumentStorageService(tempDocDir),
      rateLimitOptions: { limit: 10000 },
      disableAuthRateLimits: true,
    });

    const adminLogin = await request(app).post('/api/auth/admin/login').send({
      email: 'admin1@dmeas.test',
      password: 'AdminTestPass1',
    });
    assert.equal(adminLogin.status, 200);
    adminAccessToken = adminLogin.body.data.accessToken;

    const civLogin = await request(app).post('/api/auth/login').send({
      email: 'conflict.civilian@dmeas.test',
      password: 'CivilianPass1',
    });
    assert.equal(civLogin.status, 200);
    civilianAccessToken = civLogin.body.data.accessToken;
  });

  after(async () => {
    if (dbPool) {
      await cleanTestTables();
      await dbPool.end();
    }
    if (tempDocDir) {
      await fsp.rm(tempDocDir, { recursive: true, force: true });
    }
  });

  it('enforces token-purpose separation, applicant ownership, magic-byte validation, document limits, and private admin download', async () => {
    sentEmails.length = 0;

    // 1. Create officer application
    const createRes = await request(app).post('/api/officer-applications').send({
      fullName: 'Nimal Fernando',
      email: 'nimal.officer@dmeas.test',
      phone: '0771112222',
      officerId: 'DMC-2026-101',
      department: 'Disaster Management Centre',
      district: 'Colombo',
    });
    assert.equal(createRes.status, 202);
    assert.equal(sentEmails.length, 1);
    const verifyToken = extractTokenFromEmail(sentEmails[0].text);

    // 2. Email verification token CANNOT be redeemed at /status-session (purpose separation)
    const wrongPurposeStatus = await request(app)
      .post('/api/officer-applications/status-session')
      .send({ token: verifyToken });
    assert.equal(wrongPurposeStatus.status, 400);
    assert.equal(wrongPurposeStatus.body.error.code, 'INVALID_OR_EXPIRED_TOKEN');

    // 3. Request status-access token and confirm it CANNOT verify email
    const statusLinkRes = await request(app)
      .post('/api/officer-applications/status-link')
      .send({ email: 'nimal.officer@dmeas.test' });
    assert.equal(statusLinkRes.status, 200);
    assert.equal(sentEmails.length, 2);
    const statusToken = extractTokenFromEmail(sentEmails[1].text);

    const wrongPurposeVerify = await request(app)
      .post('/api/officer-applications/verify-email')
      .send({ token: statusToken });
    assert.equal(wrongPurposeVerify.status, 400);

    // 4. Verify email with the real email-verification token -> issues Applicant JWT
    const verifyRes = await request(app)
      .post('/api/officer-applications/verify-email')
      .send({ token: verifyToken });
    assert.equal(verifyRes.status, 200);
    const { applicantToken, application } = verifyRes.body.data;
    assert.equal(application.applicationStatus, 'email_verified_draft');
    assert.equal(application.emailVerified, true);

    // 5. ID-only access without Applicant JWT is blocked (401)
    const idOnlyStatus = await request(app).get(
      `/api/officer-applications/${application.id}/status`
    );
    assert.equal(idOnlyStatus.status, 401);

    // Mismatched application ID with valid Applicant JWT is blocked (403)
    const wrongIdStatus = await request(app)
      .get(`/api/officer-applications/${application.id + 999}/status`)
      .set('Authorization', `Bearer ${applicantToken}`);
    assert.equal(wrongIdStatus.status, 403);

    // 6. Cannot submit without employment proof document
    const submitNoDoc = await request(app)
      .post(`/api/officer-applications/${application.id}/submit`)
      .set('Authorization', `Bearer ${applicantToken}`);
    assert.equal(submitNoDoc.status, 400);
    assert.equal(submitNoDoc.body.error.code, 'EMPLOYMENT_PROOF_REQUIRED');

    // 7. Rejects renamed script masquerading as PDF (magic-byte check)
    const fakePdfRes = await request(app)
      .post(`/api/officer-applications/${application.id}/documents`)
      .set('Authorization', `Bearer ${applicantToken}`)
      .attach('document', FAKE_PDF_BUFFER, {
        filename: 'fake.pdf',
        contentType: 'application/pdf',
      });
    assert.equal(fakePdfRes.status, 400);
    assert.equal(fakePdfRes.body.error.code, 'INVALID_FILE_SIGNATURE');

    // 8. Accepts valid PDF & PNG up to limit (2), rejects 3rd document
    const doc1Res = await request(app)
      .post(`/api/officer-applications/${application.id}/documents`)
      .set('Authorization', `Bearer ${applicantToken}`)
      .attach('document', VALID_PDF_BUFFER, {
        filename: 'appointment_letter.pdf',
        contentType: 'application/pdf',
      });
    assert.equal(doc1Res.status, 201);
    const doc1Id = doc1Res.body.data.document.id;

    const doc2Res = await request(app)
      .post(`/api/officer-applications/${application.id}/documents`)
      .set('Authorization', `Bearer ${applicantToken}`)
      .attach('document', VALID_PNG_BUFFER, {
        filename: 'id_card.png',
        contentType: 'image/png',
      });
    assert.equal(doc2Res.status, 201);

    const doc3Res = await request(app)
      .post(`/api/officer-applications/${application.id}/documents`)
      .set('Authorization', `Bearer ${applicantToken}`)
      .attach('document', VALID_PNG_BUFFER, {
        filename: 'extra.png',
        contentType: 'image/png',
      });
    assert.equal(doc3Res.status, 400);
    assert.equal(doc3Res.body.error.code, 'DOCUMENT_LIMIT_EXCEEDED');

    // 9. Final submission succeeds -> pending_review
    const submitRes = await request(app)
      .post(`/api/officer-applications/${application.id}/submit`)
      .set('Authorization', `Bearer ${applicantToken}`);
    assert.equal(submitRes.status, 200);
    assert.equal(submitRes.body.data.application.applicationStatus, 'pending_review');

    // 10. Non-admin cannot access admin review or download endpoints (403)
    const civAdminList = await request(app)
      .get('/api/admin/officer-applications')
      .set('Authorization', `Bearer ${civilianAccessToken}`);
    assert.equal(civAdminList.status, 403);

    // 11. Authorized admin downloads private document with nosniff + attachment
    const downloadRes = await request(app)
      .get(`/api/admin/officer-applications/${application.id}/documents/${doc1Id}`)
      .set('Authorization', `Bearer ${adminAccessToken}`);
    assert.equal(downloadRes.status, 200);
    assert.equal(downloadRes.headers['x-content-type-options'], 'nosniff');
    assert.match(downloadRes.headers['content-disposition'], /^attachment;/);
    assert.equal(Buffer.compare(downloadRes.body, VALID_PDF_BUFFER), 0);
  });

  it('supports rejection, status-session redemption, reapplication with preserved history, concurrent approval protection, SMTP failure resend, and officer activation', async () => {
    // Fetch Nimal's pending_review application as admin
    const listRes = await request(app)
      .get('/api/admin/officer-applications?status=pending_review')
      .set('Authorization', `Bearer ${adminAccessToken}`);
    assert.equal(listRes.status, 200);
    assert.equal(listRes.body.data.items.length, 1);
    const firstAppId = listRes.body.data.items[0].id;

    // 1. Admin rejects first application with reason
    const rejectRes = await request(app)
      .patch(`/api/admin/officer-applications/${firstAppId}/review`)
      .set('Authorization', `Bearer ${adminAccessToken}`)
      .send({
        decision: 'reject',
        rejectionReason: 'Please attach clearer department verification stamp.',
      });
    assert.equal(rejectRes.status, 200);
    assert.equal(rejectRes.body.data.application.applicationStatus, 'rejected');

    // 2. Applicant requests & redeems explicit status-session token
    sentEmails.length = 0;
    await request(app)
      .post('/api/officer-applications/status-link')
      .send({ email: 'nimal.officer@dmeas.test' });
    const statusToken = extractTokenFromEmail(sentEmails[0].text);

    const statusSessionRes = await request(app)
      .post('/api/officer-applications/status-session')
      .send({ token: statusToken });
    assert.equal(statusSessionRes.status, 200);
    const rejectedAppToken = statusSessionRes.body.data.applicantToken;

    // 3. Reapply creates a NEW row linked to firstAppId (history preserved)
    const reapplyRes = await request(app)
      .post(`/api/officer-applications/${firstAppId}/reapply`)
      .set('Authorization', `Bearer ${rejectedAppToken}`)
      .send({
        fullName: 'Nimal Fernando',
        email: 'nimal.officer@dmeas.test',
        phone: '0771112222',
        officerId: 'DMC-2026-101-R2',
        department: 'Disaster Management Centre',
        district: 'Colombo',
      });
    assert.equal(reapplyRes.status, 201);
    const newVerifyToken = extractTokenFromEmail(sentEmails[1].text);

    const verify2 = await request(app)
      .post('/api/officer-applications/verify-email')
      .send({ token: newVerifyToken });
    assert.equal(verify2.status, 200);
    const secondAppId = verify2.body.data.application.id;
    const secondAppToken = verify2.body.data.applicantToken;
    assert.notEqual(secondAppId, firstAppId);
    assert.equal(verify2.body.data.application.previousApplicationId, firstAppId);

    // Upload proof & submit 2nd application
    await request(app)
      .post(`/api/officer-applications/${secondAppId}/documents`)
      .set('Authorization', `Bearer ${secondAppToken}`)
      .attach('document', VALID_PDF_BUFFER, {
        filename: 'stamped_letter.pdf',
        contentType: 'application/pdf',
      });
    await request(app)
      .post(`/api/officer-applications/${secondAppId}/submit`)
      .set('Authorization', `Bearer ${secondAppToken}`);

    // Admin detail confirms previous history is preserved
    const detailRes = await request(app)
      .get(`/api/admin/officer-applications/${secondAppId}`)
      .set('Authorization', `Bearer ${adminAccessToken}`);
    assert.equal(detailRes.status, 200);
    assert.equal(detailRes.body.data.previousHistory.length, 1);
    assert.equal(detailRes.body.data.previousHistory[0].id, firstAppId);

    // 4. Simulate SMTP failure during concurrent approval attempts:
    // Exactly ONE approves (200, activationEmailSent: false) and ONE fails (409)
    failNextSmtp = true;
    const [r1, r2] = await Promise.all([
      request(app)
        .patch(`/api/admin/officer-applications/${secondAppId}/review`)
        .set('Authorization', `Bearer ${adminAccessToken}`)
        .send({ decision: 'approve' }),
      request(app)
        .patch(`/api/admin/officer-applications/${secondAppId}/review`)
        .set('Authorization', `Bearer ${adminAccessToken}`)
        .send({ decision: 'approve' }),
    ]);

    const statuses = [r1.status, r2.status].sort((a, b) => a - b);
    assert.deepEqual(statuses, [200, 409]);
    const winner = r1.status === 200 ? r1 : r2;
    assert.equal(winner.body.data.activationEmailSent, false);

    // 5. Admin recovers via resend-activation endpoint
    sentEmails.length = 0;
    const resendActRes = await request(app)
      .post(`/api/admin/officer-applications/${secondAppId}/resend-activation`)
      .set('Authorization', `Bearer ${adminAccessToken}`);
    assert.equal(resendActRes.status, 200);
    assert.equal(sentEmails.length, 1);
    const activationToken = extractTokenFromEmail(sentEmails[0].text);

    // 6. Officer activates account & signs in on mobile login
    const activateRes = await request(app)
      .post('/api/auth/activate-officer')
      .send({
        token: activationToken,
        newPassword: 'OfficerSecurePass1',
      });
    assert.equal(activateRes.status, 200);

    // Token cannot be reused
    const reuseActivate = await request(app)
      .post('/api/auth/activate-officer')
      .send({
        token: activationToken,
        newPassword: 'OfficerSecurePass2',
      });
    assert.equal(reuseActivate.status, 400);

    const officerLogin = await request(app).post('/api/auth/login').send({
      email: 'nimal.officer@dmeas.test',
      password: 'OfficerSecurePass1',
    });
    assert.equal(officerLogin.status, 200);
    assert.equal(officerLogin.body.data.user.role, 'officer');
  });

  it('blocks silent civilian-to-officer promotion on email conflict', async () => {
    sentEmails.length = 0;
    await request(app).post('/api/officer-applications').send({
      fullName: 'Existing Civilian',
      email: 'conflict.civilian@dmeas.test',
      phone: '0770000002',
      officerId: 'DMC-CONFLICT-01',
      department: 'Fire Service',
      district: 'Kandy',
    });
    const token = extractTokenFromEmail(sentEmails[0].text);
    const verify = await request(app)
      .post('/api/officer-applications/verify-email')
      .send({ token });
    const appId = verify.body.data.application.id;
    const appToken = verify.body.data.applicantToken;

    await request(app)
      .post(`/api/officer-applications/${appId}/documents`)
      .set('Authorization', `Bearer ${appToken}`)
      .attach('document', VALID_PDF_BUFFER, {
        filename: 'proof.pdf',
        contentType: 'application/pdf',
      });
    await request(app)
      .post(`/api/officer-applications/${appId}/submit`)
      .set('Authorization', `Bearer ${appToken}`);

    const approveConflict = await request(app)
      .patch(`/api/admin/officer-applications/${appId}/review`)
      .set('Authorization', `Bearer ${adminAccessToken}`)
      .send({ decision: 'approve' });
    assert.equal(approveConflict.status, 409);
    assert.equal(approveConflict.body.error.code, 'EMAIL_CONFLICT');

    // Confirm existing civilian remained civilian
    const [rows] = await dbPool.execute(
      `SELECT r.name AS role_name FROM users u INNER JOIN roles r ON r.id = u.role_id WHERE u.email = ?`,
      ['conflict.civilian@dmeas.test']
    );
    assert.equal(rows[0].role_name, 'civilian');
  });

  it('enforces admin user management, self-deactivation block, last-admin protection, and immediate session revocation', async () => {
    // List users as admin
    const listRes = await request(app)
      .get('/api/users?role=officer')
      .set('Authorization', `Bearer ${adminAccessToken}`);
    assert.equal(listRes.status, 200);
    assert.equal(listRes.body.data.items.length, 1);
    const officerUserId = listRes.body.data.items[0].id;

    // 1. Admin cannot self-deactivate
    const selfDeactivate = await request(app)
      .patch(`/api/users/${adminUserId}/status`)
      .set('Authorization', `Bearer ${adminAccessToken}`)
      .send({ status: 'deactivated' });
    assert.equal(selfDeactivate.status, 400);
    assert.equal(selfDeactivate.body.error.code, 'SELF_STATUS_CHANGE_FORBIDDEN');

    // 2. Suspending active officer immediately revokes their active sessions
    const officerLogin = await request(app).post('/api/auth/login').send({
      email: 'nimal.officer@dmeas.test',
      password: 'OfficerSecurePass1',
    });
    assert.equal(officerLogin.status, 200);
    const officerAccess = officerLogin.body.data.accessToken;

    const suspendRes = await request(app)
      .patch(`/api/users/${officerUserId}/status`)
      .set('Authorization', `Bearer ${adminAccessToken}`)
      .send({ status: 'suspended' });
    assert.equal(suspendRes.status, 200);
    assert.equal(suspendRes.body.data.user.accountStatus, 'suspended');

    const postSuspendMe = await request(app)
      .get('/api/users/me')
      .set('Authorization', `Bearer ${officerAccess}`);
    assert.equal(postSuspendMe.status, 401);

    // 3. Re-activating officer succeeds; deactivating second admin succeeds while primary admin remains active
    const reactivateRes = await request(app)
      .patch(`/api/users/${officerUserId}/status`)
      .set('Authorization', `Bearer ${adminAccessToken}`)
      .send({ status: 'active' });
    assert.equal(reactivateRes.status, 200);
    assert.equal(reactivateRes.body.data.user.accountStatus, 'active');

    const secondAdminHash = await hashPassword('SecondAdminPass1');
    const [secondAdminInsert] = await dbPool.execute(
      `INSERT INTO users (role_id, full_name, email, phone, password_hash, account_status, email_verified_at, created_at, updated_at)
       VALUES (?, 'Secondary Admin', 'admin2@dmeas.test', '0710000009', ?, 'active', UTC_TIMESTAMP(), UTC_TIMESTAMP(), UTC_TIMESTAMP())`,
      [roleMap.admin, secondAdminHash]
    );
    const secondAdminId = Number(secondAdminInsert.insertId);

    // Concurrent last-admin protection: admin1 and admin2 simultaneously attempt
    // to deactivate each other. Exactly ONE succeeds (200) and ONE is blocked (409 LAST_ADMIN_PROTECTED).
    const secondAdminLogin = await request(app).post('/api/auth/admin/login').send({
      email: 'admin2@dmeas.test',
      password: 'SecondAdminPass1',
    });
    assert.equal(secondAdminLogin.status, 200);
    const secondAdminToken = secondAdminLogin.body.data.accessToken;

    const [deactA, deactB] = await Promise.all([
      request(app)
        .patch(`/api/users/${secondAdminId}/status`)
        .set('Authorization', `Bearer ${adminAccessToken}`)
        .send({ status: 'deactivated' }),
      request(app)
        .patch(`/api/users/${adminUserId}/status`)
        .set('Authorization', `Bearer ${secondAdminToken}`)
        .send({ status: 'deactivated' }),
    ]);

    const concurrentStatuses = [deactA.status, deactB.status].sort((a, b) => a - b);
    assert.deepEqual(concurrentStatuses, [200, 409]);
    const blocked = deactA.status === 409 ? deactA : deactB;
    assert.equal(blocked.body.error.code, 'LAST_ADMIN_PROTECTED');

    // Confirm exactly 1 active admin remains in database
    const [activeAdmins] = await dbPool.execute(
      `SELECT COUNT(*) AS cnt FROM users u INNER JOIN roles r ON r.id = u.role_id WHERE r.name = 'admin' AND u.account_status = 'active'`
    );
    assert.equal(activeAdmins[0].cnt, 1);
  });
});
