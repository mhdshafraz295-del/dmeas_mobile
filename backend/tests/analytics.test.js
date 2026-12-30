import test from 'node:test';
import assert from 'node:assert/strict';
import express from 'express';
import request from 'supertest';
import { createAnalyticsRouter } from '../src/routes/analytics.routes.js';
import { AnalyticsController } from '../src/controllers/analytics.controller.js';
import { AnalyticsService } from '../src/services/analytics.service.js';
import { AnalyticsRepository, buildIncidentWhere } from '../src/repositories/analytics.repository.js';
import { analyticsQuerySchema } from '../src/validators/analytics.validators.js';
import { errorHandler } from '../src/middleware/errorHandler.js';

test('analytics query accepts known filters and rejects reversed dates or unknown fields', () => {
  const valid = analyticsQuerySchema.safeParse({ from: '2026-01-01', to: '2026-01-31', district: 'Colombo', category: 'flood', page: '2' });
  assert.equal(valid.success, true);
  assert.equal(valid.data.page, 2);
  assert.equal(analyticsQuerySchema.safeParse({ from: '2026-02-02', to: '2026-02-01' }).success, false);
  assert.equal(analyticsQuerySchema.safeParse({ orderBy: 'id; DROP TABLE incidents' }).success, false);
});

test('analytics service passes validated filters to the repository', async () => {
  const filters = { district: 'Colombo', page: 2, limit: 25 };
  let received;
  const service = new AnalyticsService({ getDashboard: async (value) => { received = value; return { summary: { totalIncidents: 3 } }; } });
  assert.deepEqual(await service.getDashboard(filters), { summary: { totalIncidents: 3 } });
  assert.equal(received, filters);
});

test('analytics repository passes user values only as SQL parameters', () => {
  const attack = "Colombo' OR 1=1 --";
  const result = buildIncidentWhere({ district: attack, search: attack, team_id: 4 });
  assert.match(result.sql, /i\.district = \?/);
  assert.match(result.sql, /CAST\(i\.id AS CHAR\) LIKE \?/);
  assert.match(result.sql, /ft\.team_id = \?/);
  assert.equal(result.sql.includes(attack), false);
  assert.deepEqual(result.params, [attack, 4, `%${attack}%`, `%${attack}%`, `%${attack}%`]);
});

test('period comparison uses equal-length UTC windows and preserves zero-baseline semantics', async () => {
  let statement; let values;
  const repository = new AnalyticsRepository({ execute: async (sql, params) => { statement = sql; values = params; return [[{ currentCount: '10', previousCount: '5' }]]; } });
  const comparison = await repository.getPeriodComparison({ from: '2026-01-10', to: '2026-01-19', district: 'Colombo' });
  assert.equal(comparison.periodDays, 10);
  assert.equal(comparison.previousFrom, '2025-12-31');
  assert.equal(comparison.previousTo, '2026-01-09');
  assert.equal(comparison.changePercent, 100);
  assert.match(statement, /i\.created_at >= \?/);
  assert.deepEqual(values.slice(0, 4), ['2026-01-10 00:00:00','2026-01-20 00:00:00','2025-12-31 00:00:00','2026-01-10 00:00:00']);
  const emptyRepository = new AnalyticsRepository({ execute: async () => [[{ currentCount: '0', previousCount: null }]] });
  assert.equal((await emptyRepository.getPeriodComparison({ from: '2026-01-10', to: '2026-01-19' })).changePercent, null);
});

test('analytics API requires an admin role and returns consistent success data', async () => {
  const app = express();
  const service = { getDashboard: async (filters) => ({ summary: { totalIncidents: 7 }, filters }), getExport: async (filters) => ({ total: 7, filters, items: [] }) };
  const controller = new AnalyticsController(service);
  const authenticate = (req, _res, next) => { req.auth = { role: req.get('x-test-role') ?? 'civilian' }; next(); };
  app.use('/api/analytics', createAnalyticsRouter({ controller, authenticate }));
  app.use(errorHandler);

  const forbidden = await request(app).get('/api/analytics').set('x-test-role', 'officer');
  assert.equal(forbidden.status, 403);
  const success = await request(app).get('/api/analytics?district=Colombo&page=2').set('x-test-role', 'admin');
  assert.equal(success.status, 200);
  assert.equal(success.body.data.summary.totalIncidents, 7);
  assert.equal(success.body.data.filters.district, 'Colombo');
  assert.equal(success.body.data.filters.page, 2);
  const exportResponse = await request(app).get('/api/analytics/export?district=Colombo').set('x-test-role', 'admin');
  assert.equal(exportResponse.status, 200);
  assert.equal(exportResponse.body.data.total, 7);
  const invalid = await request(app).get('/api/analytics?from=2026-03-10&to=2026-03-01').set('x-test-role', 'admin');
  assert.equal(invalid.status, 400);
});
