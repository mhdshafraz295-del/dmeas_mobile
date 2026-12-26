/**
 * Parameterized SQL repository for Admin User Management endpoints.
 */
export class UserAdminRepository {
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

  async listUsers({ role, status, search, page, limit }) {
    const where = [];
    const params = [];

    if (role) {
      where.push('r.name = ?');
      params.push(role);
    }
    if (status) {
      where.push('u.account_status = ?');
      params.push(status);
    } else {
      // Exclude soft-deleted (deactivated) accounts from the default directory view.
      where.push("u.account_status <> 'deactivated'");
    }
    if (search) {
      where.push('(u.full_name LIKE ? OR u.email LIKE ? OR u.phone LIKE ?)');
      const pattern = `%${search}%`;
      params.push(pattern, pattern, pattern);
    }

    const whereClause = where.length > 0 ? `WHERE ${where.join(' AND ')}` : '';
    const offset = (page - 1) * limit;

    const [countRows] = await this.pool.execute(
      `SELECT COUNT(*) AS total
       FROM users u
       INNER JOIN roles r ON r.id = u.role_id
       ${whereClause}`,
      params
    );
    const total = Number(countRows[0]?.total ?? 0);

    const [rows] = await this.pool.execute(
      `SELECT u.id, u.role_id, r.name AS role_name, u.full_name, u.email,
              u.phone, u.account_status, u.email_verified_at,
              u.created_at, u.updated_at
       FROM users u
       INNER JOIN roles r ON r.id = u.role_id
       ${whereClause}
       ORDER BY u.created_at DESC, u.id DESC
       LIMIT ? OFFSET ?`,
      [...params, limit, offset]
    );

    return { rows, total };
  }

  async findUserByIdForUpdate(userId, connection) {
    const [rows] = await connection.execute(
      `SELECT u.id, u.role_id, r.name AS role_name, u.full_name, u.email,
              u.phone, u.password_hash, u.account_status, u.email_verified_at,
              u.created_at, u.updated_at
       FROM users u
       INNER JOIN roles r ON r.id = u.role_id
       WHERE u.id = ?
       LIMIT 1
       FOR UPDATE`,
      [userId]
    );
    return rows[0] ?? null;
  }

  async countActiveAdminsForUpdate(connection) {
    // Lock the 'admin' role row first to serialize concurrent admin status
    // updates in a single deterministic lock order (prevents AB/BA deadlocks).
    await connection.execute(
      "SELECT id FROM roles WHERE name = 'admin' LIMIT 1 FOR UPDATE"
    );
    const [rows] = await connection.execute(
      `SELECT u.id
       FROM users u
       INNER JOIN roles r ON r.id = u.role_id
       WHERE r.name = 'admin' AND u.account_status = 'active'
       ORDER BY u.id ASC
       FOR UPDATE`
    );
    return rows.length;
  }

  async updateUserAccountStatus({ userId, status }, connection) {
    await connection.execute(
      `UPDATE users
       SET account_status = ?, updated_at = UTC_TIMESTAMP()
       WHERE id = ?`,
      [status, userId]
    );
  }

  async findRoleByName(roleName, connection) {
    const executor = connection ?? this.pool;
    const [rows] = await executor.execute(
      `SELECT id, name FROM roles WHERE name = ? LIMIT 1`,
      [roleName]
    );
    return rows[0] ?? null;
  }

  async findUserByEmail(email, connection) {
    const executor = connection ?? this.pool;
    const [rows] = await executor.execute(
      `SELECT id, email FROM users WHERE email = ? LIMIT 1`,
      [email]
    );
    return rows[0] ?? null;
  }

  async createUser(
    { roleId, fullName, email, phone, passwordHash },
    connection
  ) {
    const [result] = await connection.execute(
      `INSERT INTO users (
         role_id, full_name, email, phone, password_hash,
         account_status, email_verified_at, created_at, updated_at
       )
       VALUES (?, ?, ?, ?, ?, 'active', UTC_TIMESTAMP(), UTC_TIMESTAMP(), UTC_TIMESTAMP())`,
      [roleId, fullName, email, phone, passwordHash]
    );
    return Number(result.insertId);
  }

  async updateUserDetails({ userId, fullName, phone, roleId }, connection) {
    await connection.execute(
      `UPDATE users
       SET full_name = ?, phone = ?, role_id = ?, updated_at = UTC_TIMESTAMP()
       WHERE id = ?`,
      [fullName, phone, roleId, userId]
    );
  }
}
