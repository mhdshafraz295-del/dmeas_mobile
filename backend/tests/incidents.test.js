import assert from 'node:assert/strict';
import fs from 'node:fs';
import { after, before, describe, test } from 'node:test';
import dotenv from 'dotenv';
import request from 'supertest';
import { createApp } from '../src/app.js';
import { createDatabasePool } from '../src/config/database.js';
import { getEnv } from '../src/config/env.js';
import { hashPassword } from '../src/utils/crypto.js';

const TEST_ENV_PATH = 'C:\\xampp\\dmeas-secrets\\backend.test.env';

function loadIsolatedTestEnv() {
  assert.equal(
    fs.existsSync(TEST_ENV_PATH),
    true,
    `Isolated test env file missing at ${TEST_ENV_PATH}`
  );
  const parsed = dotenv.parse(fs.readFileSync(TEST_ENV_PATH, 'utf8'));
  return getEnv({
    ...parsed,
    NODE_ENV: 'test',
  });
}

describe('DMEAS Step 1 Incidents Geo, SOS, and 2-Way Live Tracking (Isolated dmeas_test)', () => {
  let env;
  let dbPool;
  let app;
  let reporterToken;
  let nearby1kmToken;
  let nearby3kmToken;
  let officerToken;

  before(async () => {
    env = loadIsolatedTestEnv();
    dbPool = createDatabasePool(env);

    // Clean test tables safely
    await dbPool.execute('DELETE FROM emergency_alerts');
    await dbPool.execute('DELETE FROM incidents');
    await dbPool.execute('DELETE FROM officer_applications');
    await dbPool.execute('DELETE FROM auth_sessions');
    await dbPool.execute('DELETE FROM audit_logs');
    await dbPool.execute('DELETE FROM users');

    const pwHash = await hashPassword('StrongPass123!');
    const [[civRole]] = await dbPool.execute(
      "SELECT id FROM roles WHERE name = 'civilian' LIMIT 1"
    );
    const [[offRole]] = await dbPool.execute(
      "SELECT id FROM roles WHERE name = 'officer' LIMIT 1"
    );

    const insertUser = async (roleId, name, email) => {
      const [res] = await dbPool.execute(
        `INSERT INTO users (role_id, full_name, email, phone, password_hash, account_status, email_verified_at, created_at, updated_at)
         VALUES (?, ?, ?, '0771234567', ?, 'active', UTC_TIMESTAMP(), UTC_TIMESTAMP(), UTC_TIMESTAMP())`,
        [roleId, name, email, pwHash]
      );
      return Number(res.insertId);
    };

    await insertUser(civRole.id, 'Reporter Civ', 'reporter@test.lk');
    await insertUser(civRole.id, 'Nearby 1km Civ', 'near1km@test.lk');
    await insertUser(civRole.id, 'Nearby 3km Civ', 'near3km@test.lk');
    const officerUserId = await insertUser(
      offRole.id,
      'Officer Test',
      'officer@test.lk'
    );
    await dbPool.execute(
      `INSERT INTO officer_applications
         (full_name, email, phone, officer_id, department, district, email_verified_at, application_status, reviewed_by, reviewed_at, approved_user_id, created_at, updated_at)
       VALUES ('Officer Test', 'officer@test.lk', '0771234567', 'DMC-TEST-01', 'DMC', 'Colombo', UTC_TIMESTAMP(), 'approved', ?, UTC_TIMESTAMP(), ?, UTC_TIMESTAMP(), UTC_TIMESTAMP())`,
      [officerUserId, officerUserId]
    );

    app = createApp({
      env,
      dbPool,
      disableAuthRateLimits: true,
      emailService: {
        isConfigured: false,
      },
    });

    const loginAs = async (email) => {
      const res = await request(app)
        .post('/api/auth/login')
        .send({ email, password: 'StrongPass123!' });
      assert.equal(res.status, 200);
      return res.body.data.accessToken;
    };

    reporterToken = await loginAs('reporter@test.lk');
    nearby1kmToken = await loginAs('near1km@test.lk');
    nearby3kmToken = await loginAs('near3km@test.lk');
    officerToken = await loginAs('officer@test.lk');
  });

  after(async () => {
    if (dbPool) {
      await dbPool.execute('DELETE FROM emergency_alerts');
      await dbPool.execute('DELETE FROM incidents');
      await dbPool.execute('DELETE FROM officer_applications');
      await dbPool.execute('DELETE FROM auth_sessions');
      await dbPool.execute('DELETE FROM audit_logs');
      await dbPool.execute('DELETE FROM users');
      await dbPool.end();
    }
  });

  test('PATCH /api/auth/location updates GPS and POST /api/incidents computes 3-tier Haversine counts for SOS and normal reports', async () => {
    // Place near1km ~0.4 km away and near3km ~2.8 km away from Colombo (6.9271, 79.8612)
    const loc1 = await request(app)
      .patch('/api/auth/location')
      .set('Authorization', `Bearer ${nearby1kmToken}`)
      .send({ latitude: 6.9305, longitude: 79.8612 });
    assert.equal(loc1.status, 200);

    const loc3 = await request(app)
      .patch('/api/auth/location')
      .set('Authorization', `Bearer ${nearby3kmToken}`)
      .send({ latitude: 6.9520, longitude: 79.8612 });
    assert.equal(loc3.status, 200);

    // 1. Instant JSON SOS (no description, no photo)
    const sosRes = await request(app)
      .post('/api/incidents')
      .set('Authorization', `Bearer ${reporterToken}`)
      .send({
        is_sos: true,
        disaster_type: 'medical',
        district: 'Colombo',
        latitude: 6.9271,
        longitude: 79.8612,
      });

    assert.equal(sosRes.status, 201);
    assert.equal(sosRes.body.data.matchedService, 'ambulance');
    assert.equal(sosRes.body.data.incident.severity, 'critical');
    assert.equal(sosRes.body.data.incident.isSos, true);
    assert.equal(sosRes.body.data.incident.liveTrackingActive, true);
    assert.equal(sosRes.body.data.helpNearbyCount, 1);
    assert.equal(sosRes.body.data.routeAlertNearbyCount, 1);

    const sosId = sosRes.body.data.incident.id;

    // 1b. Auto 600m Nearby Help Alert visible to <= 600m civilian, hidden from 2.8km civilian
    const near600Alerts = await request(app)
      .get('/api/alerts?lat=6.9305&lng=79.8612')
      .set('Authorization', `Bearer ${nearby1kmToken}`);
    assert.equal(near600Alerts.status, 200);
    assert.equal(
      near600Alerts.body.data.items.some(
        (a) =>
          a.sourceIncidentId === sosId &&
          a.alertScope === 'nearby_help' &&
          a.title.startsWith('HELP NEEDED NEARBY:')
      ),
      true
    );

    const farAlerts = await request(app)
      .get('/api/alerts?lat=6.9520&lng=79.8612')
      .set('Authorization', `Bearer ${nearby3kmToken}`);
    assert.equal(farAlerts.status, 200);
    assert.equal(
      farAlerts.body.data.items.some(
        (a) => a.sourceIncidentId === sosId && a.alertScope === 'nearby_help'
      ),
      false
    );

    // 2. Normal report with road_blocked + suggested_route_note
    const normalRes = await request(app)
      .post('/api/incidents')
      .set('Authorization', `Bearer ${reporterToken}`)
      .send({
        disaster_type: 'fire',
        severity: 'high',
        district: 'Colombo',
        location_text: 'Borella Junction',
        description: 'Building fire blocking two lanes of traffic near Borella.',
        latitude: 6.9271,
        longitude: 79.8612,
        road_blocked: true,
        suggested_route_note: 'Use Baseline Road bypass',
      });

    assert.equal(normalRes.status, 201);
    assert.equal(normalRes.body.data.matchedService, 'fire');
    assert.equal(normalRes.body.data.incident.roadBlocked, true);
    assert.equal(
      normalRes.body.data.incident.suggestedRouteNote,
      'Use Baseline Road bypass'
    );

    // 3. Nearby feed tagging for 1km and 3km civilians
    const feed1 = await request(app)
      .get('/api/incidents?lat=6.9305&lng=79.8612')
      .set('Authorization', `Bearer ${nearby1kmToken}`);
    assert.equal(feed1.status, 200);
    assert.equal(
      feed1.body.data.items.some((i) => i.id === sosId && i.relation === 'help_1km'),
      true
    );

    const feed3 = await request(app)
      .get('/api/incidents?lat=6.9520&lng=79.8612')
      .set('Authorization', `Bearer ${nearby3kmToken}`);
    assert.equal(feed3.status, 200);
    assert.equal(
      feed3.body.data.items.some((i) => i.id === sosId && i.relation === 'route_5km'),
      true
    );

    // 4. 2-way live location updates + resolving stops live_tracking_active
    const repLoc = await request(app)
      .patch(`/api/incidents/${sosId}/reporter-location`)
      .set('Authorization', `Bearer ${reporterToken}`)
      .send({ latitude: 6.9275, longitude: 79.8615 });
    assert.equal(repLoc.status, 200);

    const respLoc = await request(app)
      .patch(`/api/incidents/${sosId}/responder-location`)
      .set('Authorization', `Bearer ${officerToken}`)
      .send({ latitude: 6.9310, longitude: 79.8620 });
    assert.equal(respLoc.status, 200);
    assert.equal(respLoc.body.data.incident.responderLat, 6.931);

    // Must verify before dispatch
    const badDispatch = await request(app)
      .patch(`/api/incidents/${sosId}/status`)
      .set('Authorization', `Bearer ${officerToken}`)
      .send({ status: 'dispatched' });
    assert.equal(badDispatch.status, 409);

    const verifyRes = await request(app)
      .patch(`/api/incidents/${sosId}/status`)
      .set('Authorization', `Bearer ${officerToken}`)
      .send({ status: 'verified', broadcast_alert: true });
    assert.equal(verifyRes.status, 200);

    // Verified district-wide alert should be visible to Colombo civilians
    const verifiedAlertsRes = await request(app)
      .get('/api/alerts?district=Colombo')
      .set('Authorization', `Bearer ${nearby3kmToken}`);
    assert.equal(verifiedAlertsRes.status, 200);
    const verifiedAlert = verifiedAlertsRes.body.data.items.find(
      (a) =>
        a.sourceIncidentId === sosId &&
        a.alertScope === 'district' &&
        a.title.startsWith('URGENT:')
    );
    assert.ok(verifiedAlert);
    assert.equal(verifiedAlert.safeCount, 0);
    assert.equal(verifiedAlert.markedSafeByMe, false);

    // Idempotent civilian "I'm Safe" check-in (calling twice must not duplicate)
    const safe1 = await request(app)
      .post(`/api/alerts/${verifiedAlert.id}/safe`)
      .set('Authorization', `Bearer ${nearby3kmToken}`);
    assert.equal(safe1.status, 200);
    assert.equal(safe1.body.data.safeCount, 1);
    assert.equal(safe1.body.data.markedSafeByMe, true);

    const safe2 = await request(app)
      .post(`/api/alerts/${verifiedAlert.id}/safe`)
      .set('Authorization', `Bearer ${nearby3kmToken}`);
    assert.equal(safe2.status, 200);
    assert.equal(safe2.body.data.safeCount, 1);
    assert.equal(safe2.body.data.markedSafeByMe, true);

    // Officer & civilian GET /api/alerts should reflect safeCount & markedSafeByMe
    const civAfterSafe = await request(app)
      .get('/api/alerts?district=Colombo')
      .set('Authorization', `Bearer ${nearby3kmToken}`);
    const civMatched = civAfterSafe.body.data.items.find(
      (a) => a.id === verifiedAlert.id
    );
    assert.equal(civMatched.safeCount, 1);
    assert.equal(civMatched.markedSafeByMe, true);

    const offAfterSafe = await request(app)
      .get('/api/alerts?district=Colombo')
      .set('Authorization', `Bearer ${officerToken}`);
    const offMatched = offAfterSafe.body.data.items.find(
      (a) => a.id === verifiedAlert.id
    );
    assert.equal(offMatched.safeCount, 1);
    assert.equal(offMatched.markedSafeByMe, false);

    const dispatchRes = await request(app)
      .patch(`/api/incidents/${sosId}/status`)
      .set('Authorization', `Bearer ${officerToken}`)
      .send({ status: 'dispatched' });
    assert.equal(dispatchRes.status, 200);
    assert.equal(dispatchRes.body.data.incident.status, 'dispatched');

    const resolveRes = await request(app)
      .patch(`/api/incidents/${sosId}/status`)
      .set('Authorization', `Bearer ${officerToken}`)
      .send({ status: 'resolved' });
    assert.equal(resolveRes.status, 200);
    assert.equal(resolveRes.body.data.incident.status, 'resolved');
    assert.equal(resolveRes.body.data.incident.liveTrackingActive, false);

    // 5. Strict officer district isolation: Colombo officer cannot see or access Ampara incident
    const amparaRes = await request(app)
      .post('/api/incidents')
      .set('Authorization', `Bearer ${reporterToken}`)
      .send({
        disaster_type: 'flood',
        severity: 'high',
        district: 'Ampara',
        location_text: 'Oluvil Junction',
        description: 'Flooding near Oluvil main road.',
        latitude: 7.2906,
        longitude: 81.8582,
      });
    assert.equal(amparaRes.status, 201);
    const amparaId = amparaRes.body.data.incident.id;

    const officerList = await request(app)
      .get('/api/incidents?district=Ampara')
      .set('Authorization', `Bearer ${officerToken}`);
    assert.equal(officerList.status, 200);
    assert.equal(
      officerList.body.data.items.some((i) => i.id === amparaId),
      false
    );
    assert.equal(
      officerList.body.data.items.every((i) => i.district === 'Colombo'),
      true
    );

    const forbiddenGet = await request(app)
      .get(`/api/incidents/${amparaId}`)
      .set('Authorization', `Bearer ${officerToken}`);
    assert.equal(forbiddenGet.status, 403);
  });
});
