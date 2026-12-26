import assert from 'node:assert/strict';
import { after, before, describe, it } from 'node:test';
import request from 'supertest';
import { createApp } from '../src/app.js';
import { createDatabasePool } from '../src/config/database.js';
import { getEnv } from '../src/config/env.js';

describe('DMEAS Phase 3 Backend Foundation', () => {
  let env;
  let dbPool;
  let app;

  before(() => {
    env = getEnv();
    dbPool = createDatabasePool(env);
    app = createApp({ env, dbPool, rateLimitOptions: { limit: 1000 } });
  });

  after(async () => {
    if (dbPool) {
      await dbPool.end();
    }
  });

  it('GET /api/health returns 200 with standard envelope and security headers', async () => {
    const res = await request(app).get('/api/health');

    assert.equal(res.status, 200);
    assert.equal(res.body.success, true);
    assert.equal(res.body.data.status, 'ok');
    assert.equal(res.body.data.service, 'dmeas-backend');
    assert.equal(typeof res.body.data.uptimeSeconds, 'number');
    assert.equal(typeof res.body.timestamp, 'string');
    assert.equal(res.headers['x-powered-by'], undefined);
    assert.ok(res.headers['x-content-type-options']);
  });

  it('GET /api/health/ready verifies live MariaDB connection, UTC session, and 9 Module 7 tables', async () => {
    const res = await request(app).get('/api/health/ready');

    assert.equal(res.status, 200);
    assert.equal(res.body.success, true);
    assert.equal(res.body.data.status, 'ready');
    assert.equal(res.body.data.database.connected, true);
    assert.equal(res.body.data.database.utcEnforced, true);
    assert.equal(res.body.data.database.verifiedTables, 9);
    assert.equal(res.body.data.database.expectedTables, 9);
  });

  it('GET /api/health/ready returns 503 without leaking secrets when database is unavailable', async () => {
    const failingRepo = {
      async checkDatabaseHealth() {
        throw new Error('ECONNREFUSED secret_password_should_never_leak');
      },
    };
    const degradedApp = createApp({
      env,
      healthRepository: failingRepo,
      rateLimitOptions: { limit: 1000 },
    });

    const res = await request(degradedApp).get('/api/health/ready');

    assert.equal(res.status, 503);
    assert.equal(res.body.success, false);
    assert.equal(res.body.error.code, 'SERVICE_UNAVAILABLE');
    assert.equal(res.body.error.stack, undefined);
    assert.equal(JSON.stringify(res.body).includes('secret_password'), false);
  });

  it('CORS allows http://127.0.0.1:8088 and rejects unlisted origins cleanly', async () => {
    const allowedRes = await request(app)
      .get('/api/health')
      .set('Origin', 'http://127.0.0.1:8088');

    assert.equal(allowedRes.status, 200);
    assert.equal(
      allowedRes.headers['access-control-allow-origin'],
      'http://127.0.0.1:8088'
    );

    const deniedRes = await request(app)
      .get('/api/health')
      .set('Origin', 'https://untrusted-origin.example');

    assert.equal(deniedRes.status, 403);
    assert.equal(deniedRes.body.success, false);
    assert.equal(deniedRes.body.error.code, 'CORS_ORIGIN_DENIED');
    assert.equal(deniedRes.headers['access-control-allow-origin'], undefined);
  });

  it('returns safe 404 JSON envelope for unknown routes', async () => {
    const res = await request(app).get('/api/does-not-exist');

    assert.equal(res.status, 404);
    assert.equal(res.body.success, false);
    assert.equal(res.body.error.code, 'NOT_FOUND');
    assert.equal(res.body.error.stack, undefined);
  });

  it('returns safe 400 JSON envelope for malformed JSON payloads', async () => {
    const res = await request(app)
      .post('/api/health')
      .set('Content-Type', 'application/json')
      .send('{"broken":');

    assert.equal(res.status, 400);
    assert.equal(res.body.success, false);
    assert.equal(res.body.error.code, 'INVALID_JSON');
    assert.equal(res.body.error.stack, undefined);
  });
});
