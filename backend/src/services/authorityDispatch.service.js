import { AppError } from '../utils/appError.js';

const AUTHORITY_LABEL = Object.freeze({
  dmc: 'DMC',
  police: 'Police',
  fire_rescue: 'Fire and Rescue',
  hospital_ambulance: 'Hospitals / Ambulance',
  local_government: 'Local Government',
});

function mapAuthority(row) {
  return {
    id: Number(row.id), name: row.name, authorityType: row.authority_type,
    authorityLabel: AUTHORITY_LABEL[row.authority_type] ?? row.authority_type,
    district: row.district, contactName: row.contact_name ?? null,
    contactEmail: row.contact_email ?? null, contactPhone: row.contact_phone ?? null,
    categories: row.categories ?? [], isActive: Boolean(Number(row.is_active)),
    teamCount: Number(row.team_count ?? 0),
  };
}
function mapTeam(row) {
  return {
    id: Number(row.id), authorityId: Number(row.authority_id),
    authorityName: row.authority_name, authorityType: row.authority_type,
    district: row.district, name: row.name, teamType: row.team_type,
    personnel: row.personnel ?? null, vehicle: row.vehicle ?? null,
    availability: row.availability, isActive: Boolean(Number(row.is_active)),
  };
}
function mapNotification(row) {
  return {
    id: Number(row.id), incidentId: Number(row.incident_id),
    authorityId: Number(row.authority_id), authorityName: row.authority_name,
    authorityType: row.authority_type, district: row.district,
    kind: row.notification_kind, deliveryStatus: row.delivery_status,
    deliveryError: row.delivery_error ?? null,
    responseReason: row.response_reason ?? null,
    notifiedAt: iso(row.notified_at), respondedAt: iso(row.responded_at),
    createdAt: iso(row.created_at),
  };
}
function mapAssignment(row) {
  return {
    id: Number(row.id), incidentId: Number(row.incident_id), teamId: Number(row.team_id),
    teamName: row.team_name, teamType: row.team_type, vehicle: row.vehicle ?? null,
    personnel: row.personnel ?? null, responsibleOfficerId: Number(row.responsible_officer_id),
    responsibleOfficerName: row.responsible_officer_name,
    assignedByName: row.assigned_by_name ?? null, status: row.assignment_status,
    assignedAt: iso(row.assigned_at), dispatchedAt: iso(row.dispatched_at),
    arrivedAt: iso(row.arrived_at), completedAt: iso(row.completed_at), notes: row.notes ?? null,
  };
}
function mapEscalation(row) {
  return {
    id: Number(row.id), incidentId: Number(row.incident_id), authorityId: row.authority_id ? Number(row.authority_id) : null,
    authorityName: row.authority_name ?? null, reason: row.escalation_reason,
    status: row.escalation_status, escalatedAt: iso(row.escalated_at), escalatedByName: row.escalated_by_name ?? null,
    acknowledgedAt: iso(row.acknowledged_at),
  };
}
function iso(value) { return value ? (value instanceof Date ? value.toISOString() : String(value)) : null; }
function mapIncident(row) {
  return {
    id: Number(row.id), reporterName: row.reporter_name, disasterType: row.disaster_type,
    targetService: row.target_service, severity: row.severity, district: row.district,
    locationText: row.location_text, description: row.description, photoUrl: row.photo_url ?? null,
    latitude: row.latitude === null ? null : Number(row.latitude), longitude: row.longitude === null ? null : Number(row.longitude),
    status: row.status, createdAt: iso(row.created_at), reviewedAt: iso(row.reviewed_at), reviewNotes: row.review_notes ?? null,
  };
}

export class AuthorityDispatchService {
  constructor({ repository, incidentService, emailService, auditRepository, escalationMinutes = 10 }) {
    this.repository = repository;
    this.incidentService = incidentService;
    this.emailService = emailService;
    this.auditRepository = auditRepository;
    this.escalationMinutes = escalationMinutes;
  }

  async #assertIncidentAccess(incidentId, actor) {
    const row = await this.repository.findIncident(incidentId);
    if (!row) throw new AppError('Incident report not found.', { statusCode: 404, code: 'INCIDENT_NOT_FOUND' });
    if (actor.role === 'officer') {
      const scope = await this.repository.getOfficerScope(actor.userId);
      if (!scope?.district || scope.district !== row.district) {
        throw new AppError('Officers can only access incidents in their assigned district.', { statusCode: 403, code: 'INCIDENT_DISTRICT_FORBIDDEN' });
      }
    } else if (actor.role !== 'admin' && actor.role !== 'system') {
      throw new AppError('You do not have permission to coordinate incidents.', { statusCode: 403, code: 'FORBIDDEN' });
    }
    return row;
  }

  async listIncidents({ actor, status }) {
    const district = actor.role === 'officer' ? (await this.repository.getOfficerScope(actor.userId))?.district : null;
    if (actor.role === 'officer' && !district) return [];
    return (await this.repository.listIncidents({ district, status })).map(mapIncident);
  }

  async getIncident(incidentId, actor) {
    const row = await this.#assertIncidentAccess(incidentId, actor);
    const [notifications, assignments, escalations, actions] = await Promise.all([
      this.repository.listNotifications(incidentId), this.repository.listAssignments(incidentId),
      this.repository.listEscalations(incidentId), this.repository.listAuditActions(incidentId),
    ]);
    return { incident: mapIncident(row), notifications: notifications.map(mapNotification), assignments: assignments.map(mapAssignment), escalations: escalations.map(mapEscalation), actions };
  }

  async listAuthorities(actor) {
    const district = actor.role === 'officer' ? (await this.repository.getOfficerScope(actor.userId))?.district : null;
    if (actor.role === 'officer' && !district) return [];
    return (await this.repository.listAuthorities({ district, activeOnly: actor.role === 'officer' })).map(mapAuthority);
  }

  async saveAuthority({ id, input, actor }) {
    if (actor.role !== 'admin') throw new AppError('Only administrators can manage authorities.', { statusCode: 403, code: 'FORBIDDEN' });
    const savedId = await this.repository.withTransaction(async (conn) => {
      if (id) {
        if (!(await this.repository.findAuthority(id, conn, true))) throw new AppError('Authority not found.', { statusCode: 404, code: 'AUTHORITY_NOT_FOUND' });
        await this.repository.updateAuthority(id, input, conn);
        return id;
      }
      return this.repository.createAuthority(input, actor.userId, conn);
    });
    await this.#audit(actor, id ? 'admin.authority.updated' : 'admin.authority.created', 'authority', savedId);
    return mapAuthority(await this.repository.findAuthority(savedId));
  }

  async listTeams(actor, availableOnly = false) {
    const district = actor.role === 'officer' ? (await this.repository.getOfficerScope(actor.userId))?.district : null;
    if (actor.role === 'officer' && !district) return [];
    return (await this.repository.listTeams({ district, availableOnly: actor.role === 'officer' || availableOnly })).map(mapTeam);
  }

  async saveTeam({ id, input, actor }) {
    if (actor.role !== 'admin') throw new AppError('Only administrators can manage response teams.', { statusCode: 403, code: 'FORBIDDEN' });
    const authority = await this.repository.findAuthority(input.authorityId);
    if (!authority) throw new AppError('Authority not found.', { statusCode: 404, code: 'AUTHORITY_NOT_FOUND' });
    const savedId = await this.repository.withTransaction(async (conn) => {
      if (id) {
        if (!(await this.repository.findTeam(id, conn, true))) throw new AppError('Response team not found.', { statusCode: 404, code: 'TEAM_NOT_FOUND' });
        await this.repository.updateTeam(id, input, conn); return id;
      }
      return this.repository.createTeam(input, conn);
    });
    await this.#audit(actor, id ? 'admin.response_team.updated' : 'admin.response_team.created', 'response_team', savedId);
    return mapTeam(await this.repository.findTeam(savedId));
  }

  async routeIncident(incidentId, actor) {
    const incident = await this.#assertIncidentAccess(incidentId, actor);
    if (['resolved', 'rejected'].includes(incident.status)) throw new AppError('Closed incidents cannot be routed.', { statusCode: 409, code: 'INCIDENT_ALREADY_CLOSED' });
    const authorities = await this.repository.findRoutedAuthorities({ district: incident.district, category: incident.disaster_type, severity: incident.severity });
    if (!authorities.length) throw new AppError('No active authority is configured for this incident category and district.', { statusCode: 409, code: 'NO_ROUTED_AUTHORITY' });
    const items = [];
    for (const authority of authorities) items.push(await this.#notifyAuthority(incident, authority, 'routed', actor.userId));
    return items;
  }

  async forwardIncident(incidentId, authorityId, actor) {
    const incident = await this.#assertIncidentAccess(incidentId, actor);
    if (['resolved', 'rejected'].includes(incident.status)) throw new AppError('Closed incidents cannot be forwarded.', { statusCode: 409, code: 'INCIDENT_ALREADY_CLOSED' });
    const authority = await this.repository.findAuthority(authorityId);
    if (!authority || !authority.is_active || (authority.district !== incident.district && authority.district !== 'ALL')) {
      throw new AppError('Authority is unavailable for this incident district.', { statusCode: 400, code: 'AUTHORITY_NOT_ROUTABLE' });
    }
    if (await this.repository.findAnyNotification(incidentId, authorityId)) {
      throw new AppError('This authority has already been notified for this incident.', { statusCode: 409, code: 'AUTHORITY_ALREADY_NOTIFIED' });
    }
    return this.#notifyAuthority(incident, authority, 'forwarded', actor.userId);
  }

  async #notifyAuthority(incident, authority, kind, actorId) {
    const claim = await this.repository.claimNotification({
      incidentId: incident.id,
      authorityId: authority.id,
      kind,
      actorId,
    });
    if (!claim.created) return mapNotification(claim.notification);
    return this.#deliverNotification({ incident, authority, id: claim.id, kind, actorId });
  }

  async retryNotification({ incidentId, notificationId, actor }) {
    const incident = await this.#assertIncidentAccess(incidentId, actor);
    const notification = await this.repository.findNotificationById(incidentId, notificationId);
    if (!notification) throw new AppError('Incident notification not found.', { statusCode: 404, code: 'NOTIFICATION_NOT_FOUND' });
    if (notification.delivery_status !== 'failed') {
      throw new AppError('Only failed notifications can be retried.', { statusCode: 409, code: 'NOTIFICATION_NOT_RETRYABLE' });
    }
    const claimed = await this.repository.claimFailedNotificationForRetry(incidentId, notificationId);
    if (!claimed) {
      throw new AppError('This failed notification is already being retried.', { statusCode: 409, code: 'NOTIFICATION_RETRY_IN_PROGRESS' });
    }
    return this.#deliverNotification({
      incident,
      authority: notification,
      id: notificationId,
      kind: notification.notification_kind,
      actorId: actor.userId,
    });
  }

  async #deliverNotification({ incident, authority, id, kind, actorId }) {
    let deliveryStatus = 'failed';
    let deliveryError = !authority.contact_email
      ? 'Authority contact email is not configured.'
      : !this.emailService?.isConfigured
        ? 'Email service is not configured.'
        : null;
    if (authority.contact_email && this.emailService?.isConfigured) {
      try {
        await this.emailService.sendIncidentDispatchEmail({
          to: authority.contact_email, recipientName: authority.contact_name || authority.name,
          incident: mapIncident(incident), matchedService: authority.authority_type,
          helpNearbyCount: 0, routeAlertNearbyCount: 0,
        });
        deliveryStatus = 'sent';
      } catch {
        deliveryStatus = 'failed';
        deliveryError = 'Email delivery failed.';
      }
    }
    await this.repository.updateNotificationDelivery(id, { status: deliveryStatus, deliveryError });
    await this.#audit({ userId: actorId }, `incident.authority.${kind}`, 'incident', incident.id);
    const row = await this.repository.findNotification(incident.id, authority.id, kind);
    return mapNotification(row);
  }

  async respondToNotification({ incidentId, authorityId, response, reason, actor }) {
    await this.#assertIncidentAccess(incidentId, actor);
    const notification = await this.repository.findLatestRoutedNotification(incidentId, authorityId);
    if (!notification) throw new AppError('No routed notification exists for this authority.', { statusCode: 404, code: 'NOTIFICATION_NOT_FOUND' });
    if (notification.delivery_status === 'acknowledged' || notification.delivery_status === 'declined') throw new AppError('This authority notification already has a response.', { statusCode: 409, code: 'NOTIFICATION_ALREADY_RESPONDED' });
    const status = response === 'accept' ? 'verified' : 'rejected';
    const result = await this.incidentService.updateIncidentStatus({ id: incidentId, status, reviewNotes: reason ?? null, actorUserId: actor.userId, actorRole: actor.role, ipAddress: actor.ipAddress });
    await this.repository.updateNotificationDelivery(notification.id, { status: response === 'accept' ? 'acknowledged' : 'declined', respondedAt: new Date(), responseBy: actor.userId, reason });
    await this.#audit(actor, `incident.authority.${response}`, 'incident', incidentId);
    return { incident: result, notification: mapNotification(await this.repository.findLatestRoutedNotification(incidentId, authorityId)) };
  }

  async assignTeam({ incidentId, input, actor }) {
    const incident = await this.#assertIncidentAccess(incidentId, actor);
    if (!['verified', 'dispatched'].includes(incident.status)) throw new AppError('Verify the incident before assigning a response team.', { statusCode: 409, code: 'INCIDENT_NOT_VERIFIED' });
    const responsibleOfficerId = input.responsibleOfficerId ?? (actor.role === 'officer' ? actor.userId : null);
    if (!responsibleOfficerId) throw new AppError('Select a responsible officer for this team assignment.', { statusCode: 400, code: 'RESPONSIBLE_OFFICER_REQUIRED' });
    const result = await this.repository.withTransaction(async (conn) => {
      await this.repository.findIncident(incidentId, conn, true);
      const team = await this.repository.findTeam(input.teamId, conn, true);
      if (!team || !team.is_active || team.availability !== 'available' || (actor.role === 'officer' && team.district !== incident.district && team.district !== 'ALL')) throw new AppError('Response team is unavailable for this incident.', { statusCode: 409, code: 'TEAM_UNAVAILABLE' });
      const responsibleScope = await this.repository.getOfficerScope(responsibleOfficerId, conn);
      if (!responsibleScope || responsibleScope.district !== incident.district) throw new AppError('Responsible officer must be active and assigned to this incident district.', { statusCode: 400, code: 'INVALID_RESPONSIBLE_OFFICER' });
      if (await this.repository.hasActiveTeamAssignment(incidentId, input.teamId, conn)) throw new AppError('This team is already assigned to the incident.', { statusCode: 409, code: 'TEAM_ALREADY_ASSIGNED' });
      const id = await this.repository.assignTeam({ incidentId, teamId: input.teamId, actorId: actor.userId, responsibleOfficerId, notes: input.notes }, conn);
      await this.repository.updateTeamAvailability(input.teamId, 'busy', conn);
      return this.repository.findAssignment(id, conn);
    });
    await this.#audit(actor, 'incident.response_team.assigned', 'incident', incidentId);
    return mapAssignment(result);
  }

  async updateAssignment({ assignmentId, status, actor }) {
    const assignment = await this.repository.findAssignment(assignmentId);
    if (!assignment) throw new AppError('Team assignment not found.', { statusCode: 404, code: 'ASSIGNMENT_NOT_FOUND' });
    const incident = await this.#assertIncidentAccess(assignment.incident_id, actor);
    const allowed = { assigned: ['dispatched','cancelled'], dispatched: ['arrived','cancelled'], arrived: ['completed','cancelled'] };
    if (!allowed[assignment.assignment_status]?.includes(status)) throw new AppError('Invalid response team assignment transition.', { statusCode: 409, code: 'INVALID_ASSIGNMENT_TRANSITION' });
    if (status === 'dispatched' && !['verified', 'dispatched'].includes(incident.status)) throw new AppError('Incident must be verified before team dispatch.', { statusCode: 409, code: 'INCIDENT_NOT_VERIFIED' });
    const updated = await this.repository.withTransaction(async (conn) => {
      await this.repository.updateAssignmentStatus(assignmentId, status, conn);
      if (status === 'completed' || status === 'cancelled') {
        await this.repository.updateTeamAvailability(assignment.team_id, 'available', conn);
      }
      return this.repository.findAssignment(assignmentId, conn);
    });
    if (status === 'dispatched' && incident.status === 'verified') {
      await this.incidentService.updateIncidentStatus({ id: assignment.incident_id, status: 'dispatched', actorUserId: actor.userId, actorRole: actor.role, ipAddress: actor.ipAddress });
    }
    if (status === 'completed' && incident.status === 'dispatched' && !(await this.repository.hasActiveAssignments(assignment.incident_id))) {
      await this.incidentService.updateIncidentStatus({ id: assignment.incident_id, status: 'resolved', actorUserId: actor.userId, actorRole: actor.role, ipAddress: actor.ipAddress });
    }
    await this.#audit(actor, `incident.response_team.${status}`, 'incident', assignment.incident_id);
    return mapAssignment(updated);
  }

  async updateEscalation({ escalationId, status, actor }) {
    const existing = await this.repository.findEscalation(escalationId);
    if (!existing) throw new AppError('Escalation not found.', { statusCode: 404, code: 'ESCALATION_NOT_FOUND' });
    await this.#assertIncidentAccess(existing.incident_id, actor);
    const updated = await this.repository.withTransaction(async (conn) => {
      const current = await this.repository.findEscalation(escalationId, conn, true);
      const allowed = { open: ['acknowledged'], acknowledged: ['closed'], closed: [] };
      if (!allowed[current?.escalation_status]?.includes(status)) {
        throw new AppError('Invalid escalation status transition.', { statusCode: 409, code: 'INVALID_ESCALATION_TRANSITION' });
      }
      await this.repository.updateEscalationStatus(escalationId, status, actor.userId, conn);
      return this.repository.findEscalation(escalationId, conn);
    });
    await this.#audit(actor, `incident.escalation.${status}`, 'incident', existing.incident_id);
    return mapEscalation(updated);
  }

  async createEscalation({ incidentId, reason, authorityId = null, actor }) {
    const incident = await this.#assertIncidentAccess(incidentId, actor);
    if (['resolved', 'rejected'].includes(incident.status)) throw new AppError('Closed incidents cannot be escalated.', { statusCode: 409, code: 'INCIDENT_ALREADY_CLOSED' });
    const authority = authorityId
      ? await this.repository.findAuthority(authorityId)
      : await this.repository.findSupervisorAuthority(incident.district);
    if (authorityId && (!authority || !authority.is_active || authority.authority_type !== 'dmc' || (authority.district !== incident.district && authority.district !== 'ALL'))) {
      throw new AppError('Escalation target must be an active DMC authority serving this district.', { statusCode: 400, code: 'INVALID_ESCALATION_AUTHORITY' });
    }
    let id;
    try {
      id = await this.repository.withTransaction(async (conn) => {
        if (await this.repository.findOpenEscalation(incidentId, conn)) throw new AppError('An open escalation already exists for this incident.', { statusCode: 409, code: 'ESCALATION_ALREADY_OPEN' });
        return this.repository.createEscalation({ incidentId, authorityId, reason, actorId: actor.userId }, conn);
      });
    } catch (error) {
      if (error.code === 'ER_DUP_ENTRY') throw new AppError('An open escalation already exists for this incident.', { statusCode: 409, code: 'ESCALATION_ALREADY_OPEN' });
      throw error;
    }
    if (authority) await this.#notifyAuthority(incident, authority, 'escalated', actor.userId);
    await this.#audit(actor, 'incident.escalated', 'incident', incidentId);
    return mapEscalation((await this.repository.listEscalations(incidentId)).find((row) => Number(row.id) === id));
  }

  async processDueEscalations() {
    const rows = await this.repository.listDueEscalations(this.escalationMinutes);
    for (const incident of rows) {
      const authority = await this.repository.findSupervisorAuthority(incident.district);
      try {
        await this.createEscalation({ incidentId: incident.id, reason: `No routed authority accepted within ${this.escalationMinutes} minutes.`, authorityId: authority?.id ?? null, actor: { userId: null, role: 'system' } });
      } catch (error) {
        if (error.code !== 'ESCALATION_ALREADY_OPEN') throw error;
      }
    }
  }

  async #audit(actor, action, resourceType, resourceId) {
    if (actor.userId) await this.auditRepository.record({ actorUserId: actor.userId, action, resourceType, resourceId, ipAddress: actor.ipAddress ?? null });
  }
}
