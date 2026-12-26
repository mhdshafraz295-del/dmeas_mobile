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
    search,
    page,
    limit,
  }) {
    const where = [];
    const params = [];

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
    if (district) {
      if (district === 'ALL') {
        where.push("JSON_CONTAINS(a.target_districts, '\"ALL\"')");
      } else {
        where.push(
          "(JSON_CONTAINS(a.target_districts, JSON_QUOTE(?)) OR JSON_CONTAINS(a.target_districts, '\"ALL\"'))"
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
      [...params, limit, offset]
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

  async findAlertById(id, connection = null) {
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
      [id]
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
      createdBy,
    },
    connection
  ) {
    const [result] = await connection.execute(
      `INSERT INTO emergency_alerts (
         title, title_si, title_ta, message, message_si, message_ta,
         disaster_type, severity, target_districts,
         status, created_by, created_at
       )
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'active', ?, UTC_TIMESTAMP())`,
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
        createdBy,
      ]
    );
    return Number(result.insertId);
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
