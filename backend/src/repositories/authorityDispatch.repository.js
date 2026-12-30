export class AuthorityDispatchRepository {
  constructor(pool) {
    this.pool = pool;
  }

  async withTransaction(work) {
    const conn = await this.pool.getConnection();
    try {
      await conn.query("SET time_zone = '+00:00'");
      await conn.beginTransaction();
      const result = await work(conn);
      await conn.commit();
      return result;
    } catch (error) {
      await conn.rollback();
      throw error;
    } finally {
      conn.release();
    }
  }

  async getOfficerScope(userId, conn = this.pool) {
    const [rows] = await conn.execute(
      `SELECT oa.district, oa.department
       FROM officer_applications oa
       INNER JOIN users u ON u.id = oa.approved_user_id
       INNER JOIN roles r ON r.id = u.role_id
       WHERE oa.approved_user_id = ? AND oa.application_status = 'approved'
         AND r.name = 'officer' AND u.account_status = 'active'
       ORDER BY oa.id DESC LIMIT 1`,
      [userId]
    );
    return rows[0] ?? null;
  }

  async findIncident(id, conn = this.pool, forUpdate = false) {
    const [rows] = await conn.execute(
      `SELECT i.id, i.reporter_user_id, i.disaster_type, i.target_service,
              i.severity, i.district, i.location_text, i.description,
              i.photo_url, i.latitude, i.longitude, i.status, i.created_at,
              i.reviewed_by, i.reviewed_at, i.review_notes, u.full_name AS reporter_name
       FROM incidents i INNER JOIN users u ON u.id = i.reporter_user_id
       WHERE i.id = ? LIMIT 1 ${forUpdate ? 'FOR UPDATE' : ''}`,
      [id]
    );
    return rows[0] ?? null;
  }

  async listIncidents({ district = null, status = null, limit = 100 }) {
    const filters = [];
    const params = [];
    if (district) { filters.push('i.district = ?'); params.push(district); }
    if (status) { filters.push('i.status = ?'); params.push(status); }
    const where = filters.length ? `WHERE ${filters.join(' AND ')}` : '';
    const [rows] = await this.pool.execute(
      `SELECT i.id, i.reporter_user_id, i.disaster_type, i.target_service,
              i.severity, i.district, i.location_text, i.description,
              i.photo_url, i.latitude, i.longitude, i.status, i.created_at,
              i.reviewed_by, i.reviewed_at, i.review_notes, u.full_name AS reporter_name
       FROM incidents i INNER JOIN users u ON u.id = i.reporter_user_id
       ${where} ORDER BY i.created_at DESC, i.id DESC LIMIT ?`,
      [...params, limit]
    );
    return rows;
  }

  async listAuthorities({ district = null, activeOnly = false }, conn = this.pool) {
    const filters = [];
    const params = [];
    if (district) { filters.push("(a.district = ? OR a.district = 'ALL')"); params.push(district); }
    if (activeOnly) filters.push('a.is_active = 1');
    const [rows] = await conn.execute(
      `SELECT a.*, (SELECT COUNT(*) FROM response_teams t WHERE t.authority_id = a.id AND t.is_active = 1) AS team_count
       FROM authorities a ${filters.length ? `WHERE ${filters.join(' AND ')}` : ''}
       ORDER BY a.district, a.authority_type, a.name`, params
    );
    return rows.map((row) => ({ ...row, categories: parseJson(row.categories) }));
  }

  async findAuthority(id, conn = this.pool, forUpdate = false) {
    const [rows] = await conn.execute(
      `SELECT * FROM authorities WHERE id = ? LIMIT 1 ${forUpdate ? 'FOR UPDATE' : ''}`,
      [id]
    );
    if (!rows[0]) return null;
    return { ...rows[0], categories: parseJson(rows[0].categories) };
  }

  async findRoutedAuthorities({ district, category, severity }, conn = this.pool) {
    const [rows] = await conn.execute(
      `SELECT * FROM authorities
       WHERE is_active = 1 AND (district = ? OR district = 'ALL')
         AND (JSON_CONTAINS(categories, JSON_QUOTE(?)) OR JSON_CONTAINS(categories, JSON_QUOTE('*')))
       ORDER BY (authority_type = 'dmc' AND ? IN ('high','critical')) DESC, authority_type, id`,
      [district, category, severity]
    );
    const all = rows.map((row) => ({ ...row, categories: parseJson(row.categories) }));
    if (severity === 'high' || severity === 'critical') {
      const dmc = await conn.execute(
        `SELECT * FROM authorities WHERE is_active = 1 AND authority_type = 'dmc'
         AND (district = ? OR district = 'ALL')`, [district]
      );
      for (const row of dmc[0]) {
        if (!all.some((item) => Number(item.id) === Number(row.id))) all.push({ ...row, categories: parseJson(row.categories) });
      }
    }
    return all;
  }

  async createAuthority(input, actorId, conn) {
    const [result] = await conn.execute(
      `INSERT INTO authorities (name, authority_type, district, contact_name, contact_email, contact_phone, categories, is_active, created_by)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [input.name, input.authorityType, input.district, input.contactName, input.contactEmail, input.contactPhone, JSON.stringify(input.categories), input.isActive ? 1 : 0, actorId]
    );
    return Number(result.insertId);
  }

  async updateAuthority(id, input, conn) {
    await conn.execute(
      `UPDATE authorities SET name = ?, authority_type = ?, district = ?, contact_name = ?,
       contact_email = ?, contact_phone = ?, categories = ?, is_active = ? WHERE id = ?`,
      [input.name, input.authorityType, input.district, input.contactName, input.contactEmail, input.contactPhone, JSON.stringify(input.categories), input.isActive ? 1 : 0, id]
    );
  }

  async listTeams({ district = null, availableOnly = false }, conn = this.pool) {
    const filters = [];
    const params = [];
    if (district) { filters.push("(a.district = ? OR a.district = 'ALL')"); params.push(district); }
    if (availableOnly) filters.push("t.availability = 'available'", 't.is_active = 1', 'a.is_active = 1');
    const [rows] = await conn.execute(
      `SELECT t.*, a.name AS authority_name, a.authority_type, a.district
       FROM response_teams t INNER JOIN authorities a ON a.id = t.authority_id
       WHERE ${filters.join(' AND ')} ORDER BY a.district, a.name, t.name`, params
    );
    return rows;
  }

  async findTeam(id, conn = this.pool, forUpdate = false) {
    const [rows] = await conn.execute(
      `SELECT t.*, a.district, a.name AS authority_name FROM response_teams t
       INNER JOIN authorities a ON a.id = t.authority_id WHERE t.id = ? LIMIT 1 ${forUpdate ? 'FOR UPDATE' : ''}`,
      [id]
    );
    return rows[0] ?? null;
  }

  async createTeam(input, conn) {
    const [result] = await conn.execute(
      `INSERT INTO response_teams (authority_id, name, team_type, personnel, vehicle, availability, is_active)
       VALUES (?, ?, ?, ?, ?, ?, ?)`,
      [input.authorityId, input.name, input.teamType, input.personnel, input.vehicle, input.availability, input.isActive ? 1 : 0]
    );
    return Number(result.insertId);
  }

  async updateTeam(id, input, conn) {
    await conn.execute(
      `UPDATE response_teams SET authority_id = ?, name = ?, team_type = ?, personnel = ?, vehicle = ?, availability = ?, is_active = ? WHERE id = ?`,
      [input.authorityId, input.name, input.teamType, input.personnel, input.vehicle, input.availability, input.isActive ? 1 : 0, id]
    );
  }

  async findNotification(incidentId, authorityId, kind, conn = this.pool) {
    const [rows] = await conn.execute(
      `SELECT n.*, a.name AS authority_name, a.authority_type, a.contact_email, a.district
       FROM incident_authority_notifications n INNER JOIN authorities a ON a.id = n.authority_id
       WHERE n.incident_id = ? AND n.authority_id = ? AND n.notification_kind = ? LIMIT 1`,
      [incidentId, authorityId, kind]
    );
    return rows[0] ?? null;
  }

  async findNotificationById(incidentId, notificationId, conn = this.pool) {
    const [rows] = await conn.execute(
      `SELECT n.*, a.name AS authority_name, a.authority_type, a.contact_email,
              a.contact_name, a.district
       FROM incident_authority_notifications n
       INNER JOIN authorities a ON a.id = n.authority_id
       WHERE n.incident_id = ? AND n.id = ? LIMIT 1`,
      [incidentId, notificationId]
    );
    return rows[0] ?? null;
  }

  async claimNotification({ incidentId, authorityId, kind, actorId }) {
    try {
      const id = await this.insertNotification(
        { incidentId, authorityId, kind, actorId },
        this.pool
      );
      return { id, created: true };
    } catch (error) {
      if (error.code !== 'ER_DUP_ENTRY') throw error;
      const notification = await this.findNotification(incidentId, authorityId, kind);
      if (!notification) throw error;
      return { id: Number(notification.id), created: false, notification };
    }
  }

  async claimFailedNotificationForRetry(incidentId, notificationId, conn = this.pool) {
    const [result] = await conn.execute(
      `UPDATE incident_authority_notifications
       SET delivery_status = 'queued', delivery_error = NULL
       WHERE incident_id = ? AND id = ? AND delivery_status = 'failed'`,
      [incidentId, notificationId]
    );
    return result.affectedRows === 1;
  }

  async findAnyNotification(incidentId, authorityId, conn = this.pool) {
    const [rows] = await conn.execute(
      `SELECT id, notification_kind, delivery_status FROM incident_authority_notifications
       WHERE incident_id = ? AND authority_id = ? AND notification_kind IN ('routed','forwarded')
       ORDER BY id LIMIT 1`, [incidentId, authorityId]
    );
    return rows[0] ?? null;
  }

  async findLatestRoutedNotification(incidentId, authorityId, conn = this.pool) {
    const [rows] = await conn.execute(
      `SELECT n.*, a.name AS authority_name, a.authority_type, a.contact_email, a.district
       FROM incident_authority_notifications n INNER JOIN authorities a ON a.id = n.authority_id
       WHERE n.incident_id = ? AND n.authority_id = ? AND n.notification_kind IN ('routed','forwarded')
       ORDER BY n.id DESC LIMIT 1`, [incidentId, authorityId]
    );
    return rows[0] ?? null;
  }

  async insertNotification({ incidentId, authorityId, kind, actorId }, conn) {
    const [result] = await conn.execute(
      `INSERT INTO incident_authority_notifications (incident_id, authority_id, notification_kind, delivery_status, notified_by)
       VALUES (?, ?, ?, 'queued', ?)`, [incidentId, authorityId, kind, actorId]
    );
    return Number(result.insertId);
  }

  async updateNotificationDelivery(id, { status, respondedAt = null, responseBy = null, reason = null, deliveryError = null }, conn = this.pool) {
    await conn.execute(
      `UPDATE incident_authority_notifications SET delivery_status = ?, notified_at = IF(? = 'sent', UTC_TIMESTAMP(), notified_at),
       responded_at = ?, response_by = ?, response_reason = ?, delivery_error = COALESCE(?, delivery_error) WHERE id = ?`,
      [status, status, respondedAt, responseBy, reason, deliveryError, id]
    );
  }

  async listNotifications(incidentId, conn = this.pool) {
    const [rows] = await conn.execute(
      `SELECT n.*, a.name AS authority_name, a.authority_type, a.district
       FROM incident_authority_notifications n INNER JOIN authorities a ON a.id = n.authority_id
       WHERE n.incident_id = ? ORDER BY n.created_at DESC, n.id DESC`, [incidentId]
    );
    return rows;
  }

  async assignTeam({ incidentId, teamId, actorId, responsibleOfficerId, notes }, conn) {
    const [result] = await conn.execute(
      `INSERT INTO incident_team_assignments (incident_id, team_id, assigned_by, responsible_officer_id, notes)
       VALUES (?, ?, ?, ?, ?)`, [incidentId, teamId, actorId, responsibleOfficerId, notes]
    );
    return Number(result.insertId);
  }

  async hasActiveTeamAssignment(incidentId, teamId, conn) {
    const [rows] = await conn.execute(
      `SELECT id FROM incident_team_assignments WHERE team_id = ?
       AND assignment_status IN ('assigned','dispatched','arrived') LIMIT 1`, [teamId]
    );
    return Boolean(rows.length);
  }

  async hasActiveAssignments(incidentId, conn = this.pool) {
    const [rows] = await conn.execute(
      `SELECT id FROM incident_team_assignments WHERE incident_id = ?
       AND assignment_status IN ('assigned','dispatched','arrived') LIMIT 1`, [incidentId]
    );
    return Boolean(rows.length);
  }

  async findAssignment(id, conn = this.pool, forUpdate = false) {
    const [rows] = await conn.execute(
      `SELECT a.*, t.name AS team_name, t.team_type, t.vehicle, t.personnel,
              u.full_name AS responsible_officer_name
       FROM incident_team_assignments a INNER JOIN response_teams t ON t.id = a.team_id
       INNER JOIN users u ON u.id = a.responsible_officer_id WHERE a.id = ? LIMIT 1 ${forUpdate ? 'FOR UPDATE' : ''}`,
      [id]
    );
    return rows[0] ?? null;
  }

  async listAssignments(incidentId, conn = this.pool) {
    const [rows] = await conn.execute(
      `SELECT a.*, t.name AS team_name, t.team_type, t.vehicle, t.personnel,
              u.full_name AS responsible_officer_name, ass.full_name AS assigned_by_name
       FROM incident_team_assignments a INNER JOIN response_teams t ON t.id = a.team_id
       INNER JOIN users u ON u.id = a.responsible_officer_id INNER JOIN users ass ON ass.id = a.assigned_by
       WHERE a.incident_id = ? ORDER BY a.assigned_at DESC, a.id DESC`, [incidentId]
    );
    return rows;
  }

  async updateAssignmentStatus(id, status, conn) {
    const timestampColumn = { dispatched: 'dispatched_at', arrived: 'arrived_at', completed: 'completed_at' }[status];
    const timestampUpdate = timestampColumn ? `, ${timestampColumn} = UTC_TIMESTAMP()` : '';
    await conn.execute(
      `UPDATE incident_team_assignments SET assignment_status = ?${timestampUpdate} WHERE id = ?`, [status, id]
    );
  }

  async updateTeamAvailability(teamId, availability, conn) {
    await conn.execute('UPDATE response_teams SET availability = ? WHERE id = ?', [availability, teamId]);
  }

  async createEscalation({ incidentId, authorityId, reason, actorId }, conn) {
    const [result] = await conn.execute(
      `INSERT INTO incident_escalations (incident_id, authority_id, escalation_reason, escalated_by)
       VALUES (?, ?, ?, ?)`, [incidentId, authorityId, reason, actorId]
    );
    return Number(result.insertId);
  }

  async listEscalations(incidentId, conn = this.pool) {
    const [rows] = await conn.execute(
      `SELECT e.*, a.name AS authority_name, u.full_name AS escalated_by_name
       FROM incident_escalations e LEFT JOIN authorities a ON a.id = e.authority_id
       LEFT JOIN users u ON u.id = e.escalated_by WHERE e.incident_id = ? ORDER BY e.escalated_at DESC, e.id DESC`,
      [incidentId]
    );
    return rows;
  }

  async findEscalation(id, conn = this.pool, forUpdate = false) {
    const [rows] = await conn.execute(
      `SELECT e.*, a.name AS authority_name, u.full_name AS escalated_by_name
       FROM incident_escalations e LEFT JOIN authorities a ON a.id = e.authority_id
       LEFT JOIN users u ON u.id = e.escalated_by
       WHERE e.id = ? LIMIT 1 ${forUpdate ? 'FOR UPDATE' : ''}`,
      [id]
    );
    return rows[0] ?? null;
  }

  async updateEscalationStatus(id, status, actorId, conn) {
    if (status === 'acknowledged') {
      await conn.execute(
        `UPDATE incident_escalations
         SET escalation_status = 'acknowledged', acknowledged_by = ?, acknowledged_at = UTC_TIMESTAMP()
         WHERE id = ?`,
        [actorId, id]
      );
      return;
    }
    await conn.execute(
      `UPDATE incident_escalations SET escalation_status = 'closed' WHERE id = ?`,
      [id]
    );
  }

  async findOpenEscalation(incidentId, conn = this.pool) {
    const [rows] = await conn.execute(
      `SELECT id FROM incident_escalations WHERE incident_id = ? AND escalation_status = 'open' LIMIT 1`,
      [incidentId]
    );
    return rows[0] ?? null;
  }

  async listDueEscalations(minutes, conn = this.pool) {
    const [rows] = await conn.execute(
      `SELECT i.id, i.district
       FROM incidents i
       INNER JOIN incident_authority_notifications routed
         ON routed.incident_id = i.id AND routed.notification_kind = 'routed'
       WHERE i.status = 'pending'
         AND NOT EXISTS (
           SELECT 1 FROM incident_authority_notifications n
           WHERE n.incident_id = i.id AND n.notification_kind = 'routed'
             AND n.delivery_status = 'acknowledged'
         )
         AND NOT EXISTS (
           SELECT 1 FROM incident_escalations e
           WHERE e.incident_id = i.id AND e.escalation_status = 'open'
         )
       GROUP BY i.id, i.district
       HAVING MIN(COALESCE(routed.notified_at, routed.created_at)) <= DATE_SUB(UTC_TIMESTAMP(), INTERVAL ? MINUTE)
       ORDER BY MIN(COALESCE(routed.notified_at, routed.created_at)) ASC LIMIT 100`, [minutes]
    );
    return rows;
  }

  async findSupervisorAuthority(district, conn = this.pool) {
    const [rows] = await conn.execute(
      `SELECT * FROM authorities WHERE is_active = 1 AND authority_type = 'dmc'
       AND (district = ? OR district = 'ALL') ORDER BY district = ? DESC LIMIT 1`,
      [district, district]
    );
    return rows[0] ? { ...rows[0], categories: parseJson(rows[0].categories) } : null;
  }

  async listAuditActions(incidentId, conn = this.pool) {
    const [rows] = await conn.execute(
      `SELECT l.id, l.action, l.actor_user_id, u.full_name AS actor_name,
              l.resource_type, l.resource_id, l.created_at
       FROM audit_logs l LEFT JOIN users u ON u.id = l.actor_user_id
       WHERE l.resource_type = 'incident' AND l.resource_id = ?
       ORDER BY l.created_at DESC, l.id DESC`, [String(incidentId)]
    );
    return rows.map((row) => ({
      id: Number(row.id), action: row.action,
      actorUserId: row.actor_user_id ? Number(row.actor_user_id) : null,
      actorName: row.actor_name ?? null, resourceType: row.resource_type,
      resourceId: row.resource_id, createdAt: row.created_at instanceof Date ? row.created_at.toISOString() : String(row.created_at),
    }));
  }
}

function parseJson(value) {
  if (Array.isArray(value)) return value;
  if (typeof value !== 'string') return [];
  try { const parsed = JSON.parse(value); return Array.isArray(parsed) ? parsed : []; } catch { return []; }
}
