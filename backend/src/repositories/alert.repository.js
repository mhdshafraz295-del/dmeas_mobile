const HAVERSINE_ALERTS_KM = `(
  6371 * ACOS(
    LEAST(1.0, GREATEST(-1.0,
      COS(RADIANS(?)) * COS(RADIANS(a.latitude)) *
      COS(RADIANS(a.longitude) - RADIANS(?)) +
      SIN(RADIANS(?)) * SIN(RADIANS(a.latitude))
    ))
  )
)`;

/**
 * Parameterized SQL repository for Module 2: Emergency Alerts.
 */
export class AlertRepository {
  constructor(pool, databaseName) {
    this.pool = pool;
    this.databaseName = databaseName;
    this._usersHasDistrictCol = null;
  }

  async withTransaction(work) {
    const connection = await this.pool.getConnection();
    try {
      await connection.query("SET time_zone = '+00:00'");
      await connection.beginTransaction();
      const result = await work(connection);
      await connection.commit();
      return result;
    } catch (error) {
      await connection.rollback();
      throw error;
    } finally {
      connection.release();
    }
  }

  async listAlerts({
    status,
    excludeCancelled = false,
    severity,
    disasterType,
    district,
    lat = null,
    lng = null,
    viewerRole = null,
    viewerUserId = null,
    search,
    page,
    limit,
  }) {
    const where = [];
    const params = [];
    const hasCoords =
      lat !== null &&
      lat !== undefined &&
      lng !== null &&
      lng !== undefined;

    if (status) {
      where.push('a.status = ?');
      params.push(status);
    } else if (excludeCancelled) {
      where.push("a.status <> 'cancelled'");
    }
    if (severity) {
      where.push('a.severity = ?');
      params.push(severity);
    }
    if (disasterType) {
      where.push('a.disaster_type = ?');
      params.push(disasterType);
    }
    if (viewerRole === 'civilian') {
      if (hasCoords) {
        where.push(
          `(a.alert_scope = 'district' OR (a.alert_scope = 'nearby_help' AND a.latitude IS NOT NULL AND a.longitude IS NOT NULL AND a.created_by <> ? AND ${HAVERSINE_ALERTS_KM} <= COALESCE(a.radius_km, 0.6)))`
        );
        params.push(viewerUserId ?? 0, lat, lng, lat);
      } else {
        where.push("a.alert_scope = 'district'");
      }
    }
    if (district) {
      if (district === 'ALL') {
        where.push(
          "(a.alert_scope = 'nearby_help' OR JSON_CONTAINS(a.target_districts, '\"ALL\"'))"
        );
      } else {
        where.push(
          "(a.alert_scope = 'nearby_help' OR JSON_CONTAINS(a.target_districts, JSON_QUOTE(?)) OR JSON_CONTAINS(a.target_districts, '\"ALL\"'))"
        );
        params.push(district);
      }
    }
    if (search) {
      where.push(
        '(a.title LIKE ? OR a.message LIKE ? OR a.title_si LIKE ? OR a.message_si LIKE ? OR a.title_ta LIKE ? OR a.message_ta LIKE ?)'
      );
      const pattern = `%${search}%`;
      params.push(pattern, pattern, pattern, pattern, pattern, pattern);
    }

    const whereClause = where.length > 0 ? `WHERE ${where.join(' AND ')}` : '';
    const offset = (page - 1) * limit;

    const [countRows] = await this.pool.execute(
      `SELECT COUNT(*) AS total FROM emergency_alerts a ${whereClause}`,
      params
    );
    const total = Number(countRows[0]?.total ?? 0);

    const [summaryRows] = await this.pool.execute(
      `SELECT
         SUM(CASE WHEN status = 'active' THEN 1 ELSE 0 END) AS active_count,
         SUM(CASE WHEN status = 'active' AND severity = 'critical' THEN 1 ELSE 0 END) AS critical_count,
         SUM(CASE WHEN status = 'resolved' THEN 1 ELSE 0 END) AS resolved_count
       FROM emergency_alerts`
    );

    const distanceSelect = hasCoords
      ? `CASE WHEN a.latitude IS NOT NULL AND a.longitude IS NOT NULL THEN ${HAVERSINE_ALERTS_KM} ELSE NULL END AS distance_km`
      : 'NULL AS distance_km';
    const selectParams = hasCoords
      ? [lat, lng, lat, viewerUserId ?? 0]
      : [viewerUserId ?? 0];

    const [rows] = await this.pool.execute(
      `SELECT a.id,
              a.title,
              a.title_si,
              a.title_ta,
              a.message,
              a.message_si,
              a.message_ta,
              a.disaster_type,
              a.severity,
              a.target_districts,
              a.status,
              a.alert_scope,
              a.latitude,
              a.longitude,
              a.radius_km,
              a.source_incident_id,
              ${distanceSelect},
              (SELECT COUNT(*) FROM alert_safe_checkins s WHERE s.alert_id = a.id) AS safe_count,
              EXISTS(SELECT 1 FROM alert_safe_checkins s WHERE s.alert_id = a.id AND s.user_id = ?) AS marked_safe_by_me,
              a.created_by,
              u_created.full_name AS created_by_name,
              u_created.email AS created_by_email,
              a.created_at,
              a.resolved_at,
              a.resolved_by,
              u_resolved.full_name AS resolved_by_name,
              u_resolved.email AS resolved_by_email
       FROM emergency_alerts a
       INNER JOIN users u_created ON u_created.id = a.created_by
       LEFT JOIN users u_resolved ON u_resolved.id = a.resolved_by
       ${whereClause}
       ORDER BY a.created_at DESC, a.id DESC
       LIMIT ? OFFSET ?`,
      [...selectParams, ...params, limit, offset]
    );

    return {
      rows,
      total,
      summary: {
        activeCount: Number(summaryRows[0]?.active_count ?? 0),
        criticalCount: Number(summaryRows[0]?.critical_count ?? 0),
        resolvedCount: Number(summaryRows[0]?.resolved_count ?? 0),
      },
    };
  }

  async findAlertById(id, connection = null, viewerUserId = null) {
    const executor = connection ?? this.pool;
    const [rows] = await executor.execute(
      `SELECT a.id,
              a.title,
              a.title_si,
              a.title_ta,
              a.message,
              a.message_si,
              a.message_ta,
              a.disaster_type,
              a.severity,
              a.target_districts,
              a.status,
              a.alert_scope,
              a.latitude,
              a.longitude,
              a.radius_km,
              a.source_incident_id,
              (SELECT COUNT(*) FROM alert_safe_checkins s WHERE s.alert_id = a.id) AS safe_count,
              EXISTS(SELECT 1 FROM alert_safe_checkins s WHERE s.alert_id = a.id AND s.user_id = ?) AS marked_safe_by_me,
              a.created_by,
              u_created.full_name AS created_by_name,
              u_created.email AS created_by_email,
              a.created_at,
              a.resolved_at,
              a.resolved_by,
              u_resolved.full_name AS resolved_by_name,
              u_resolved.email AS resolved_by_email
       FROM emergency_alerts a
       INNER JOIN users u_created ON u_created.id = a.created_by
       LEFT JOIN users u_resolved ON u_resolved.id = a.resolved_by
       WHERE a.id = ?
       LIMIT 1`,
      [viewerUserId ?? 0, id]
    );
    return rows[0] ?? null;
  }

  async findAlertByIdForUpdate(id, connection) {
    const [rows] = await connection.execute(
      `SELECT id, title, disaster_type, severity, target_districts, status, created_by
       FROM emergency_alerts
       WHERE id = ?
       LIMIT 1
       FOR UPDATE`,
      [id]
    );
    return rows[0] ?? null;
  }

  async findOfficerAssignedDistrict(userId, connection = null) {
    const executor = connection ?? this.pool;
    const [rows] = await executor.execute(
      `SELECT district
       FROM officer_applications
       WHERE approved_user_id = ? AND application_status = 'approved'
       ORDER BY id DESC
       LIMIT 1`,
      [userId]
    );
    return rows[0]?.district ?? null;
  }

  async createAlert(
    {
      title,
      titleSi = null,
      titleTa = null,
      message,
      messageSi = null,
      messageTa = null,
      disasterType,
      severity,
      targetDistricts,
      alertScope = 'district',
      latitude = null,
      longitude = null,
      radiusKm = null,
      sourceIncidentId = null,
      createdBy,
    },
    connection
  ) {
    const [result] = await connection.execute(
      `INSERT INTO emergency_alerts (
         title, title_si, title_ta, message, message_si, message_ta,
         disaster_type, severity, target_districts,
         status, alert_scope, latitude, longitude, radius_km, source_incident_id,
         created_by, created_at
       )
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'active', ?, ?, ?, ?, ?, ?, UTC_TIMESTAMP())`,
      [
        title,
        titleSi,
        titleTa,
        message,
        messageSi,
        messageTa,
        disasterType,
        severity,
        JSON.stringify(targetDistricts),
        alertScope,
        latitude,
        longitude,
        radiusKm,
        sourceIncidentId,
        createdBy,
      ]
    );
    return Number(result.insertId);
  }

  async resolveNearbyHelpAlertsForIncident(
    { sourceIncidentId, resolvedBy },
    connection
  ) {
    await connection.execute(
      `UPDATE emergency_alerts
       SET status = 'resolved', resolved_at = UTC_TIMESTAMP(), resolved_by = ?
       WHERE source_incident_id = ?
         AND alert_scope = 'nearby_help'
         AND status = 'active'`,
      [resolvedBy, sourceIncidentId]
    );
  }

  async updateAlertStatus({ id, status, resolvedBy }, connection) {
    await connection.execute(
      `UPDATE emergency_alerts
       SET status = ?, resolved_at = UTC_TIMESTAMP(), resolved_by = ?
       WHERE id = ?`,
      [status, resolvedBy, id]
    );
  }

  async deleteAlertById(id, connection) {
    const [result] = await connection.execute(
      `DELETE FROM emergency_alerts WHERE id = ?`,
      [id]
    );
    return Number(result.affectedRows || 0);
  }

  async markAlertSafe({ alertId, userId }, connection) {
    const [insertRes] = await connection.execute(
      `INSERT IGNORE INTO alert_safe_checkins (alert_id, user_id, checked_in_at)
       VALUES (?, ?, UTC_TIMESTAMP())`,
      [alertId, userId]
    );
    const [countRows] = await connection.execute(
      `SELECT COUNT(*) AS safe_count
       FROM alert_safe_checkins
       WHERE alert_id = ?`,
      [alertId]
    );
    return {
      inserted: Number(insertRes.affectedRows || 0) > 0,
      safeCount: Number(countRows[0]?.safe_count ?? 0),
    };
  }

  async #usersTableHasDistrictColumn() {
    if (this._usersHasDistrictCol !== null) {
      return this._usersHasDistrictCol;
    }
    const [rows] = await this.pool.execute(
      `SELECT COUNT(*) AS cnt
       FROM information_schema.COLUMNS
       WHERE TABLE_SCHEMA = ? AND TABLE_NAME = 'users' AND COLUMN_NAME = 'district'`,
      [this.databaseName]
    );
    this._usersHasDistrictCol = Number(rows[0]?.cnt ?? 0) > 0;
    return this._usersHasDistrictCol;
  }

  /**
   * Returns active, non-deactivated users with valid emails for alert delivery.
   * Falls back cleanly to all active users (with a console warning) if the users
   * table does not yet have a district column.
   */
  async listActiveEmailRecipients(targetDistricts) {
    const isNational =
      Array.isArray(targetDistricts) && targetDistricts.includes('ALL');

    if (isNational) {
      const [rows] = await this.pool.execute(
        `SELECT id, full_name, email
         FROM users
         WHERE account_status = 'active'
           AND email IS NOT NULL
           AND email <> ''`
      );
      return { recipients: rows, districtFiltered: false };
    }

    const hasDistrictCol = await this.#usersTableHasDistrictColumn();
    if (hasDistrictCol) {
      const placeholders = targetDistricts.map(() => '?').join(', ');
      const [rows] = await this.pool.execute(
        `SELECT id, full_name, email
         FROM users
         WHERE account_status = 'active'
           AND email IS NOT NULL
           AND email <> ''
           AND district IN (${placeholders})`,
        targetDistricts
      );
      return { recipients: rows, districtFiltered: true };
    }

    console.warn(
      '[DMEAS] users.district column not present yet; falling back to all active users for alert email dispatch.'
    );
    const [rows] = await this.pool.execute(
      `SELECT id, full_name, email
       FROM users
       WHERE account_status = 'active'
         AND email IS NOT NULL
         AND email <> ''`
    );
    return { recipients: rows, districtFiltered: false };
  }
}
