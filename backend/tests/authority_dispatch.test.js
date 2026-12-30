import test from 'node:test';
import assert from 'node:assert/strict';
import { AuthorityDispatchService } from '../src/services/authorityDispatch.service.js';
import { AuthorityDispatchRepository } from '../src/repositories/authorityDispatch.repository.js';

const incident = { id: 41, reporter_name: 'Reporter', disaster_type: 'flood', target_service: 'dmc', severity: 'high', district: 'Colombo', location_text: 'Town', description: 'Flood water rising', status: 'pending', created_at: new Date('2026-01-01T00:00:00Z') };
const authority = { id: 8, name: 'Colombo DMC', authority_type: 'dmc', district: 'Colombo', contact_email: null, is_active: 1, categories: '["flood"]' };

function service(overrides = {}) {
  const state = { inserts: 0, updates: [], audit: [], notification: null };
  const repository = {
    withTransaction: async (work) => work({}),
    findIncident: async () => incident,
    getOfficerScope: async () => ({ district: 'Colombo', department: 'DMC' }),
    findRoutedAuthorities: async () => [authority],
    findNotification: async () => state.notification,
    insertNotification: async ({ incidentId, authorityId, kind }) => { state.inserts += 1; state.notification = { id: 99, incident_id: incidentId, authority_id: authorityId, authority_name: authority.name, authority_type: authority.authority_type, district: authority.district, notification_kind: kind, delivery_status: 'queued' }; return 99; },
    updateNotificationDelivery: async (_id, value) => { state.updates.push(value); if (state.notification) state.notification.delivery_status = value.status; },
    claimNotification: async ({ incidentId, authorityId, kind }) => {
      if (state.notification) return { id: state.notification.id, created: false, notification: state.notification };
      state.inserts += 1;
      state.notification = { id: 99, incident_id: incidentId, authority_id: authorityId, authority_name: authority.name, authority_type: authority.authority_type, district: authority.district, notification_kind: kind, delivery_status: 'queued' };
      return { id: 99, created: true };
    },
    ...overrides.repository,
  };
  const auditRepository = { record: async (entry) => state.audit.push(entry) };
  return { service: new AuthorityDispatchService({ repository, auditRepository, emailService: overrides.emailService ?? { isConfigured: false }, incidentService: { updateIncidentStatus: async () => ({ status: 'verified' }) } }), state };
}

test('routes an incident to category and district matches and records delivery outcome', async () => {
  const { service: subject, state } = service();
  const result = await subject.routeIncident(41, { role: 'system', userId: null });
  assert.equal(result.length, 1);
  assert.equal(result[0].authorityName, 'Colombo DMC');
  assert.equal(result[0].deliveryStatus, 'failed');
  assert.equal(state.inserts, 1);
  assert.equal(state.updates[0].status, 'failed');
});

test('officers cannot inspect incidents outside their approved district', async () => {
  const { service: subject } = service({ repository: { getOfficerScope: async () => ({ district: 'Kandy' }) } });
  await assert.rejects(() => subject.getIncident(41, { role: 'officer', userId: 12 }), (error) => error.code === 'INCIDENT_DISTRICT_FORBIDDEN');
});

test('notification uniqueness prevents sending the same routed authority notice twice', async () => {
  const { service: subject, state } = service({ repository: {
    findNotification: async () => ({ id: 99, incident_id: 41, authority_id: 8, authority_name: 'Colombo DMC', authority_type: 'dmc', district: 'Colombo', notification_kind: 'routed', delivery_status: 'sent', notified_at: new Date('2026-01-01T00:00:00Z') }),
    claimNotification: async () => ({ id: 99, created: false, notification: { id: 99, incident_id: 41, authority_id: 8, authority_name: 'Colombo DMC', authority_type: 'dmc', district: 'Colombo', notification_kind: 'routed', delivery_status: 'sent', notified_at: new Date('2026-01-01T00:00:00Z') } }),
  } });
  const result = await subject.routeIncident(41, { role: 'system', userId: null });
  assert.equal(result[0].deliveryStatus, 'sent');
  assert.equal(state.inserts, 0);
});

test('concurrent routing only sends one authority email', async () => {
  let claimed = false;
  let sends = 0;
  const mailAuthority = { ...authority, contact_email: 'dispatch@example.test', contact_name: 'DMC' };
  const row = { id: 99, incident_id: 41, authority_id: 8, authority_name: authority.name, authority_type: authority.authority_type, district: authority.district, notification_kind: 'routed', delivery_status: 'queued' };
  const { service: subject } = service({
    repository: {
      findRoutedAuthorities: async () => [mailAuthority],
      claimNotification: async () => {
        if (claimed) return { id: row.id, created: false, notification: row };
        claimed = true;
        return { id: row.id, created: true };
      },
      findNotification: async () => row,
    },
    emailService: { isConfigured: true, sendIncidentDispatchEmail: async () => { sends += 1; await Promise.resolve(); } },
  });
  await Promise.all([
    subject.routeIncident(41, { role: 'system', userId: null }),
    subject.routeIncident(41, { role: 'system', userId: null }),
  ]);
  assert.equal(sends, 1);
});

test('notification claim treats a database uniqueness conflict as already claimed', async () => {
  const existing = { id: 99, incident_id: 41, authority_id: 8, authority_name: authority.name, authority_type: authority.authority_type, contact_email: null, district: authority.district, notification_kind: 'routed', delivery_status: 'queued' };
  let inserts = 0;
  const pool = { execute: async (sql) => {
    if (sql.startsWith('INSERT INTO incident_authority_notifications')) {
      inserts += 1;
      const error = new Error('duplicate');
      error.code = 'ER_DUP_ENTRY';
      throw error;
    }
    return [[existing]];
  } };
  const repository = new AuthorityDispatchRepository(pool);
  const claim = await repository.claimNotification({ incidentId: 41, authorityId: 8, kind: 'routed', actorId: null });
  assert.equal(inserts, 1);
  assert.equal(claim.created, false);
  assert.equal(claim.notification.id, 99);
});

test('authority acceptance uses the existing verified incident status', async () => {
  let status = null;
  const { service: subject } = service({ repository: {
    findLatestRoutedNotification: async () => ({ id: 99, incident_id: 41, authority_id: 8, authority_name: 'Colombo DMC', authority_type: 'dmc', district: 'Colombo', notification_kind: 'routed', delivery_status: 'sent' }),
  } });
  subject.incidentService.updateIncidentStatus = async (input) => { status = input.status; return { status }; };
  const result = await subject.respondToNotification({ incidentId: 41, authorityId: 8, response: 'accept', reason: null, actor: { userId: 12, role: 'officer' } });
  assert.equal(status, 'verified');
  assert.equal(result.incident.status, 'verified');
});

test('forwarded authority notification can be accepted', async () => {
  let status = null;
  const forwarded = { id: 100, incident_id: 41, authority_id: 9, authority_name: 'Police', authority_type: 'police', district: 'Colombo', notification_kind: 'forwarded', delivery_status: 'sent' };
  const { service: subject } = service({ repository: {
    findLatestRoutedNotification: async () => forwarded,
    updateNotificationDelivery: async (_id, value) => { forwarded.delivery_status = value.status; },
  } });
  subject.incidentService.updateIncidentStatus = async ({ status: next }) => { status = next; return { status }; };
  const result = await subject.respondToNotification({ incidentId: 41, authorityId: 9, response: 'accept', reason: null, actor: { userId: 12, role: 'officer' } });
  assert.equal(status, 'verified');
  assert.equal(result.notification.kind, 'forwarded');
});

test('failed notification retry sends again and records sent status', async () => {
  let sends = 0;
  const row = { id: 99, incident_id: 41, authority_id: 8, authority_name: authority.name, authority_type: authority.authority_type, district: authority.district, contact_email: 'dispatch@example.test', contact_name: 'DMC', notification_kind: 'routed', delivery_status: 'failed' };
  const { service: subject } = service({
    repository: {
      findNotificationById: async () => row,
      claimFailedNotificationForRetry: async () => { row.delivery_status = 'queued'; return true; },
      updateNotificationDelivery: async (_id, value) => { row.delivery_status = value.status; },
      findNotification: async () => row,
    },
    emailService: { isConfigured: true, sendIncidentDispatchEmail: async () => { sends += 1; } },
  });
  const result = await subject.retryNotification({ incidentId: 41, notificationId: 99, actor: { userId: 12, role: 'officer' } });
  assert.equal(sends, 1);
  assert.equal(result.deliveryStatus, 'sent');
});

test('notification retry rejects records that are not failed', async () => {
  const { service: subject } = service({ repository: {
    findNotificationById: async () => ({ id: 99, incident_id: 41, delivery_status: 'sent' }),
  } });
  await assert.rejects(() => subject.retryNotification({ incidentId: 41, notificationId: 99, actor: { userId: 12, role: 'officer' } }), (error) => error.code === 'NOTIFICATION_NOT_RETRYABLE');
});

test('only one concurrent request can claim a failed notification retry', async () => {
  let claimed = false;
  let sends = 0;
  const row = { id: 99, incident_id: 41, authority_id: 8, authority_name: authority.name, authority_type: authority.authority_type, district: authority.district, contact_email: 'dispatch@example.test', notification_kind: 'routed', delivery_status: 'failed' };
  const { service: subject } = service({
    repository: {
      findNotificationById: async () => ({ ...row }),
      claimFailedNotificationForRetry: async () => {
        if (claimed) return false;
        claimed = true;
        return true;
      },
      updateNotificationDelivery: async (_id, value) => { row.delivery_status = value.status; },
      findNotification: async () => row,
    },
    emailService: { isConfigured: true, sendIncidentDispatchEmail: async () => { sends += 1; await Promise.resolve(); } },
  });
  const attempts = await Promise.allSettled([
    subject.retryNotification({ incidentId: 41, notificationId: 99, actor: { userId: 12, role: 'officer' } }),
    subject.retryNotification({ incidentId: 41, notificationId: 99, actor: { userId: 12, role: 'officer' } }),
  ]);
  assert.equal(attempts.filter((attempt) => attempt.status === 'fulfilled').length, 1);
  assert.equal(sends, 1);
});

test('active response team assignments cannot be duplicated', async () => {
  const { service: subject } = service({ repository: {
    findIncident: async () => ({ ...incident, status: 'verified' }),
    findTeam: async () => ({ id: 3, is_active: 1, availability: 'available', district: 'Colombo' }),
    hasActiveTeamAssignment: async () => true,
  } });
  await assert.rejects(() => subject.assignTeam({
    incidentId: 41,
    input: { teamId: 3, responsibleOfficerId: 12 },
    actor: { userId: 12, role: 'officer' },
  }), (error) => error.code === 'TEAM_ALREADY_ASSIGNED');
});

test('an open escalation cannot be duplicated', async () => {
  const { service: subject } = service({ repository: { findOpenEscalation: async () => ({ id: 1 }), findSupervisorAuthority: async () => authority } });
  await assert.rejects(() => subject.createEscalation({
    incidentId: 41, reason: 'No response', actor: { userId: 12, role: 'officer' },
  }), (error) => error.code === 'ESCALATION_ALREADY_OPEN');
});

test('escalations can be acknowledged and then closed', async () => {
  const escalation = { id: 6, incident_id: 41, authority_id: 8, authority_name: authority.name, escalation_reason: 'No authority response', escalation_status: 'open', escalated_at: new Date(), acknowledged_at: null };
  const { service: subject } = service({ repository: {
    findEscalation: async () => ({ ...escalation }),
    updateEscalationStatus: async (_id, status, actorId) => {
      escalation.escalation_status = status;
      if (status === 'acknowledged') { escalation.acknowledged_by = actorId; escalation.acknowledged_at = new Date(); }
    },
  } });
  const acknowledged = await subject.updateEscalation({ escalationId: 6, status: 'acknowledged', actor: { userId: 12, role: 'officer' } });
  assert.equal(acknowledged.status, 'acknowledged');
  assert.ok(acknowledged.acknowledgedAt);
  const closed = await subject.updateEscalation({ escalationId: 6, status: 'closed', actor: { userId: 12, role: 'officer' } });
  assert.equal(closed.status, 'closed');
});

test('assignment cancellation updates status without a timestamp column', async () => {
  let query = '';
  const repository = new AuthorityDispatchRepository({});
  await repository.updateAssignmentStatus(7, 'cancelled', { execute: async (sql) => { query = sql; return [{}]; } });
  assert.match(query, /SET assignment_status = \?/);
  assert.doesNotMatch(query, /undefined/);
});

test('dispatch, arrival, and completion set their matching timestamps', async () => {
  const queries = [];
  const repository = new AuthorityDispatchRepository({});
  for (const [status, column] of [['dispatched','dispatched_at'],['arrived','arrived_at'],['completed','completed_at']]) {
    await repository.updateAssignmentStatus(7, status, { execute: async (sql) => { queries.push(sql); return [{}]; } });
    assert.match(queries.at(-1), new RegExp(`${column} = UTC_TIMESTAMP\\(\\)`));
  }
});
