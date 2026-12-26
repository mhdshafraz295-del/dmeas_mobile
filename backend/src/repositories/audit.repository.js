/**
 * Append-only audit log repository (INSERT only for runtime account).
 * Never stores passwords, raw tokens, or secrets.
 */
export class AuditRepository {
  constructor(pool) {
    this.pool = pool;
  }

  async record(
    { actorUserId = null, action, resourceType, resourceId = null, ipAddress = null },
    connection = null
  ) {
    const executor = connection ?? this.pool;
    await executor.execute(
      `INSERT INTO audit_logs (actor_user_id, action, resource_type, resource_id, ip_address, created_at)
       VALUES (?, ?, ?, ?, ?, UTC_TIMESTAMP())`,
      [
        actorUserId,
        action,
        resourceType,
        resourceId !== null && resourceId !== undefined ? String(resourceId) : null,
        ipAddress ? String(ipAddress).slice(0, 45) : null,
      ]
    );
  }

  buildFilterClause({ search, action, from, to } = {}) {
    const where = [];
    const params = [];

    if (search) {
      where.push(
        '(u.full_name LIKE ? OR u.email LIKE ? OR a.action LIKE ? OR a.resource_type LIKE ? OR a.resource_id LIKE ?)'
      );
      const pattern = `%${search}%`;
      params.push(pattern, pattern, pattern, pattern, pattern);
    }

    if (action) {
      if (action.endsWith('.*')) {
        where.push('a.action LIKE ?');
        params.push(`${action.slice(0, -1)}%`);
      } else {
        where.push('a.action = ?');
        params.push(action);
      }
    }

    if (from) {
      where.push('a.created_at >= ?');
      params.push(`${from} 00:00:00`);
    }

    if (to) {
      where.push('a.created_at <= ?');
      params.push(`${to} 23:59:59`);
    }

    const whereClause = where.length > 0 ? `WHERE ${where.join(' AND ')}` : '';
    return { whereClause, params };
  }

  async listRecent({ page, limit, search, action, from, to }) {
    const { whereClause, params } = this.buildFilterClause({
      search,
      action,
      from,
      to,
    });
    const offset = (page - 1) * limit;

    const [countRows] = await this.pool.execute(
      `SELECT COUNT(*) AS total
       FROM audit_logs a
       LEFT JOIN users u ON u.id = a.actor_user_id
       ${whereClause}`,
      params
    );
    const total = Number(countRows[0]?.total ?? 0);

    const [rows] = await this.pool.execute(
      `SELECT a.id,
              a.actor_user_id,
              u.full_name AS actor_name,
              u.email AS actor_email,
              a.action,
              a.resource_type,
              a.resource_id,
              a.ip_address,
              a.created_at
       FROM audit_logs a
       LEFT JOIN users u ON u.id = a.actor_user_id
       ${whereClause}
       ORDER BY a.created_at DESC, a.id DESC
       LIMIT ? OFFSET ?`,
      [...params, limit, offset]
    );

    return { rows, total };
  }

  async listAllForExport({ search, action, from, to } = {}) {
    const { whereClause, params } = this.buildFilterClause({
      search,
      action,
      from,
      to,
    });

    const [rows] = await this.pool.execute(
      `SELECT a.id,
              a.actor_user_id,
              u.full_name AS actor_name,
              u.email AS actor_email,
              a.action,
              a.resource_type,
              a.resource_id,
              a.ip_address,
              a.created_at
       FROM audit_logs a
       LEFT JOIN users u ON u.id = a.actor_user_id
       ${whereClause}
       ORDER BY a.created_at DESC, a.id DESC`,
      params
    );

    return rows;
  }
}
