/**
 * Parameterized SQL repository for Civilian Incident Reports,
 * Haversine 3-tier geo-alerts, and 2-way live location tracking.
 */
const INCIDENT_SELECT_COLUMNS = `
  i.id,
  i.reporter_user_id,
  u_rep.full_name AS reporter_name,
  u_rep.phone AS reporter_phone,
  i.disaster_type,
  i.target_service,
  i.severity,
  i.is_sos,
  i.district,
  i.location_text,
  i.description,
  i.photo_url,
  i.latitude,
  i.longitude,
  i.live_tracking_active,
  i.reporter_location_updated_at,
  i.help_radius_km,
  i.route_alert_radius_km,
  i.road_blocked,
  i.suggested_route_note,
  i.responder_lat,
  i.responder_lng,
  i.responder_updated_at,
  i.status,
  i.reviewed_by,
  u_rev.full_name AS reviewed_by_name,
  i.reviewed_at,
  i.review_notes,
  i.created_at,
  i.updated_at
`;

const HAVERSINE_USERS_KM = `(
  6371 * ACOS(
    LEAST(1, GREATEST(-1,
      COS(RADIANS(?)) * COS(RADIANS(u.last_latitude)) *
      COS(RADIANS(u.last_longitude) - RADIANS(?)) +
      SIN(RADIANS(?)) * SIN(RADIANS(u.last_latitude))
    ))
  )
)`;

const HAVERSINE_INCIDENTS_KM = `(
  6371 * ACOS(
    LEAST(1, GREATEST(-1,
      COS(RADIANS(?)) * COS(RADIANS(i.latitude)) *
      COS(RADIANS(i.longitude) - RADIANS(?)) +
      SIN(RADIANS(?)) * SIN(RADIANS(i.latitude))
    ))
  )
)`;

export class IncidentRepository {
  constructor(pool) {
    this.pool = pool;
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

  async listIncidents({
    reporterUserId = null,
    status,
    severity,
    disasterType,
    targetService,
    district,
    page,
    limit,
  }) {
    const where = [];
    const params = [];

    if (reporterUserId !== null) {
      where.push('i.reporter_user_id = ?');
      params.push(reporterUserId);
    }
    if (status) {
      where.push('i.status = ?');
      params.push(status);
    }
    if (severity) {
      where.push('i.severity = ?');
      params.push(severity);
    }
    if (disasterType) {
      where.push('i.disaster_type = ?');
      params.push(disasterType);
    }
    if (targetService) {
      where.push('i.target_service = ?');
      params.push(targetService);
    }
    if (district) {
      where.push('i.district = ?');
      params.push(district);
    }

    const whereClause = where.length > 0 ? `WHERE ${where.join(' AND ')}` : '';
    const offset = (page - 1) * limit;

    const [countRows] = await this.pool.execute(
      `SELECT COUNT(*) AS total FROM incidents i ${whereClause}`,
      params
    );
    const total = Number(countRows[0]?.total ?? 0);

    const [rows] = await this.pool.execute(
      `SELECT ${INCIDENT_SELECT_COLUMNS}
       FROM incidents i
       INNER JOIN users u_rep ON u_rep.id = i.reporter_user_id
       LEFT JOIN users u_rev ON u_rev.id = i.reviewed_by
       ${whereClause}
       ORDER BY i.is_sos DESC, i.created_at DESC, i.id DESC
       LIMIT ? OFFSET ?`,
      [...params, limit, offset]
    );

    return { rows, total };
  }

  /**
   * Returns active incidents reported by other users within route_alert_radius_km
   * of (lat, lng), ordered by distance ascending.
   */
  async listNearbyActiveIncidents({
    excludeReporterUserId,
    latitude,
    longitude,
    maxRadiusKm = 5.0,
    limit = 30,
  }) {
    const [rows] = await this.pool.execute(
      `SELECT ${INCIDENT_SELECT_COLUMNS},
              ${HAVERSINE_INCIDENTS_KM} AS distance_km
       FROM incidents i
       INNER JOIN users u_rep ON u_rep.id = i.reporter_user_id
       LEFT JOIN users u_rev ON u_rev.id = i.reviewed_by
       WHERE i.status IN ('pending', 'verified', 'dispatched')
         AND i.reporter_user_id <> ?
         AND i.latitude IS NOT NULL
         AND i.longitude IS NOT NULL
       HAVING distance_km <= GREATEST(i.route_alert_radius_km, ?)
       ORDER BY distance_km ASC, i.created_at DESC
       LIMIT ?`,
      [latitude, longitude, latitude, excludeReporterUserId, maxRadiusKm, limit]
    );
    return rows;
  }

  /**
   * Counts active users (excluding the reporter) with known GPS coordinates
   * in non-overlapping 0..helpRadiusKm and (helpRadiusKm..routeRadiusKm] bands.
   */
  async countNearbyUsers({
    excludeUserId,
    latitude,
    longitude,
    helpRadiusKm = 1.0,
    routeAlertRadiusKm = 5.0,
  }) {
    const [rows] = await this.pool.execute(
      `SELECT
         SUM(CASE WHEN dist_km <= ? THEN 1 ELSE 0 END) AS help_nearby_count,
         SUM(CASE WHEN dist_km > ? AND dist_km <= ? THEN 1 ELSE 0 END) AS route_alert_nearby_count
       FROM (
         SELECT ${HAVERSINE_USERS_KM} AS dist_km
         FROM users u
         WHERE u.id <> ?
           AND u.account_status = 'active'
           AND u.last_latitude IS NOT NULL
           AND u.last_longitude IS NOT NULL
       ) nearby`,
      [
        helpRadiusKm,
        helpRadiusKm,
        routeAlertRadiusKm,
        latitude,
        longitude,
        latitude,
        excludeUserId,
      ]
    );
    return {
      helpNearbyCount: Number(rows[0]?.help_nearby_count ?? 0),
      routeAlertNearbyCount: Number(rows[0]?.route_alert_nearby_count ?? 0),
    };
  }

  /**
   * Finds active officers matching the incident's district (and optionally
   * department/service keyword) plus active admins for dispatch email alerts.
   */
  async listDispatchRecipients({ district, targetService }) {
    const serviceKeyword =
      targetService === 'ambulance'
        ? '%ambulance%'
        : targetService === 'fire'
          ? '%fire%'
          : targetService === 'police'
            ? '%police%'
            : '%';

    const [rows] = await this.pool.execute(
      `SELECT DISTINCT u.id, u.full_name, u.email, r.name AS role_name
       FROM users u
       INNER JOIN roles r ON r.id = u.role_id
       LEFT JOIN officer_applications oa
         ON oa.approved_user_id = u.id AND oa.application_status = 'approved'
       WHERE u.account_status = 'active'
         AND u.email IS NOT NULL
         AND u.email <> ''
         AND (
           r.name = 'admin'
           OR (
             r.name = 'officer'
             AND (oa.district = ? OR ? = 'Unknown')
             AND (LOWER(COALESCE(oa.department, '')) LIKE ? OR ? = 'dmc')
           )
         )`,
      [district, district, serviceKeyword, targetService]
    );
    return rows;
  }

  async findIncidentById(id, connection = null) {
    const executor = connection ?? this.pool;
    const [rows] = await executor.execute(
      `SELECT ${INCIDENT_SELECT_COLUMNS}
       FROM incidents i
       INNER JOIN users u_rep ON u_rep.id = i.reporter_user_id
       LEFT JOIN users u_rev ON u_rev.id = i.reviewed_by
       WHERE i.id = ?
       LIMIT 1`,
      [id]
    );
    return rows[0] ?? null;
  }

  async findIncidentByIdForUpdate(id, connection) {
    const [rows] = await connection.execute(
      `SELECT id, reporter_user_id, disaster_type, severity, district,
              location_text, latitude, longitude, help_radius_km,
              status, live_tracking_active
       FROM incidents
       WHERE id = ?
       LIMIT 1
       FOR UPDATE`,
      [id]
    );
    return rows[0] ?? null;
  }

  async createIncident(
    {
      reporterUserId,
      disasterType,
      targetService,
      severity,
      isSos,
      district,
      locationText,
      description,
      photoUrl,
      latitude,
      longitude,
      liveTrackingActive,
      roadBlocked,
      suggestedRouteNote,
    },
    connection
  ) {
    const hasCoords = latitude !== null && longitude !== null;
    const [result] = await connection.execute(
      `INSERT INTO incidents (
         reporter_user_id, disaster_type, target_service, severity, is_sos,
         district, location_text, description, photo_url,
         latitude, longitude, live_tracking_active, reporter_location_updated_at,
         road_blocked, suggested_route_note,
         status, created_at, updated_at
       )
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ${hasCoords ? 'UTC_TIMESTAMP()' : 'NULL'}, ?, ?, 'pending', UTC_TIMESTAMP(), UTC_TIMESTAMP())`,
      [
        reporterUserId,
        disasterType,
        targetService,
        severity,
        isSos ? 1 : 0,
        district,
        locationText,
        description,
        photoUrl,
        latitude,
        longitude,
        liveTrackingActive ? 1 : 0,
        roadBlocked ? 1 : 0,
        suggestedRouteNote,
      ]
    );
    return Number(result.insertId);
  }

  async updateIncidentStatus(
    {
      id,
      status,
      reviewedBy,
      reviewNotes,
      roadBlocked,
      suggestedRouteNote,
      stopLiveTracking,
    },
    connection
  ) {
    const sets = [
      'status = ?',
      'reviewed_by = ?',
      'reviewed_at = UTC_TIMESTAMP()',
      'review_notes = ?',
      'updated_at = UTC_TIMESTAMP()',
    ];
    const params = [status, reviewedBy, reviewNotes];

    if (stopLiveTracking) {
      sets.push('live_tracking_active = 0');
    }
    if (roadBlocked !== undefined) {
      sets.push('road_blocked = ?');
      params.push(roadBlocked ? 1 : 0);
    }
    if (suggestedRouteNote !== undefined) {
      sets.push('suggested_route_note = ?');
      params.push(suggestedRouteNote);
    }

    params.push(id);
    await connection.execute(
      `UPDATE incidents SET ${sets.join(', ')} WHERE id = ?`,
      params
    );
  }

  async updateReporterLocation({ id, latitude, longitude }, connection) {
    await connection.execute(
      `UPDATE incidents
       SET latitude = ?,
           longitude = ?,
           live_tracking_active = 1,
           reporter_location_updated_at = UTC_TIMESTAMP(),
           updated_at = UTC_TIMESTAMP()
       WHERE id = ?`,
      [latitude, longitude, id]
    );
  }

  async updateResponderLocation({ id, latitude, longitude }, connection) {
    await connection.execute(
      `UPDATE incidents
       SET responder_lat = ?,
           responder_lng = ?,
           responder_updated_at = UTC_TIMESTAMP(),
           updated_at = UTC_TIMESTAMP()
       WHERE id = ?`,
      [latitude, longitude, id]
    );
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

  async deleteIncidentById(id, connection) {
    const [result] = await connection.execute(
      `DELETE FROM incidents WHERE id = ?`,
      [id]
    );
    return Number(result.affectedRows || 0);
  }
}
