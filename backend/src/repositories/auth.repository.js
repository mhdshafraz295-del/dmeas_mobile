/**
 * Parameterized SQL repository for authentication, token lifecycle, sessions,
 * and user profile operations.
 */
export class AuthRepository {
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

  async getRoleByName(roleName, connection = null) {
    const executor = connection ?? this.pool;
    const [rows] = await executor.execute(
      'SELECT id, name FROM roles WHERE name = ? LIMIT 1',
      [roleName]
    );
    return rows[0] ?? null;
  }

  async findUserByEmail(email, connection = null) {
    const executor = connection ?? this.pool;
    const [rows] = await executor.execute(
      `SELECT u.id, u.role_id, r.name AS role_name, u.full_name, u.email, u.phone,
              u.password_hash, u.account_status, u.email_verified_at, u.created_at, u.updated_at
       FROM users u
       INNER JOIN roles r ON r.id = u.role_id
       WHERE u.email = ?
       LIMIT 1`,
      [email]
    );
    return rows[0] ?? null;
  }

  async findUserById(userId, connection = null) {
    const executor = connection ?? this.pool;
    const [rows] = await executor.execute(
      `SELECT u.id, u.role_id, r.name AS role_name, u.full_name, u.email, u.phone,
              u.password_hash, u.account_status, u.email_verified_at, u.created_at, u.updated_at
       FROM users u
       INNER JOIN roles r ON r.id = u.role_id
       WHERE u.id = ?
       LIMIT 1`,
      [userId]
    );
    return rows[0] ?? null;
  }

  async createCivilianUser({ roleId, fullName, email, phone, passwordHash }, connection) {
    const [result] = await connection.execute(
      `INSERT INTO users (role_id, full_name, email, phone, password_hash, account_status, email_verified_at, created_at, updated_at)
       VALUES (?, ?, ?, ?, ?, 'pending_verification', NULL, UTC_TIMESTAMP(), UTC_TIMESTAMP())`,
      [roleId, fullName, email, phone, passwordHash]
    );
    return Number(result.insertId);
  }

  async updateUserProfile({ userId, fullName, phone }, connection = null) {
    const executor = connection ?? this.pool;
    await executor.execute(
      `UPDATE users
       SET full_name = ?, phone = ?, updated_at = UTC_TIMESTAMP()
       WHERE id = ?`,
      [fullName, phone, userId]
    );
  }

  async updateUserLocation({ userId, latitude, longitude }, connection = null) {
    const executor = connection ?? this.pool;
    await executor.execute(
      `UPDATE users
       SET last_latitude = ?,
           last_longitude = ?,
           last_location_at = UTC_TIMESTAMP(),
           updated_at = UTC_TIMESTAMP()
       WHERE id = ?`,
      [latitude, longitude, userId]
    );
  }

  // ---- Civilian email verification tokens (account_activation_tokens) ----

  async invalidateUnusedActivationTokens({ userId, purpose }, connection) {
    await connection.execute(
      `UPDATE account_activation_tokens
       SET used_at = UTC_TIMESTAMP()
       WHERE user_id = ? AND purpose = ? AND used_at IS NULL`,
      [userId, purpose]
    );
  }

  async createActivationToken({ userId, tokenHash, purpose, ttlMinutes }, connection) {
    await connection.execute(
      `INSERT INTO account_activation_tokens (user_id, token_hash, purpose, expires_at, used_at, created_at)
       VALUES (?, ?, ?, DATE_ADD(UTC_TIMESTAMP(), INTERVAL ? MINUTE), NULL, UTC_TIMESTAMP())`,
      [userId, tokenHash, purpose, ttlMinutes]
    );
  }

  async findActivationTokenForUpdate({ tokenHash, purpose }, connection) {
    const [rows] = await connection.execute(
      `SELECT id, user_id, token_hash, purpose, expires_at, used_at, created_at,
              (expires_at <= UTC_TIMESTAMP()) AS is_expired
       FROM account_activation_tokens
       WHERE token_hash = ? AND purpose = ?
       LIMIT 1
       FOR UPDATE`,
      [tokenHash, purpose]
    );
    return rows[0] ?? null;
  }

  async markActivationTokenUsed(tokenId, connection) {
    await connection.execute(
      `UPDATE account_activation_tokens
       SET used_at = UTC_TIMESTAMP()
       WHERE id = ? AND used_at IS NULL`,
      [tokenId]
    );
  }

  async activateVerifiedCivilian(userId, connection) {
    await connection.execute(
      `UPDATE users
       SET account_status = 'active',
           email_verified_at = COALESCE(email_verified_at, UTC_TIMESTAMP()),
           updated_at = UTC_TIMESTAMP()
       WHERE id = ? AND account_status = 'pending_verification'`,
      [userId]
    );
  }

  // ---- Password reset tokens ----

  async invalidateUnusedPasswordResetTokens(userId, connection) {
    await connection.execute(
      `UPDATE password_reset_tokens
       SET used_at = UTC_TIMESTAMP()
       WHERE user_id = ? AND used_at IS NULL`,
      [userId]
    );
  }

  async createPasswordResetToken({ userId, tokenHash, ttlMinutes }, connection) {
    await connection.execute(
      `INSERT INTO password_reset_tokens (user_id, token_hash, expires_at, used_at, created_at)
       VALUES (?, ?, DATE_ADD(UTC_TIMESTAMP(), INTERVAL ? MINUTE), NULL, UTC_TIMESTAMP())`,
      [userId, tokenHash, ttlMinutes]
    );
  }

  async findPasswordResetTokenForUpdate(tokenHash, connection) {
    const [rows] = await connection.execute(
      `SELECT id, user_id, token_hash, expires_at, used_at, created_at,
              (expires_at <= UTC_TIMESTAMP()) AS is_expired
       FROM password_reset_tokens
       WHERE token_hash = ?
       LIMIT 1
       FOR UPDATE`,
      [tokenHash]
    );
    return rows[0] ?? null;
  }

  async markPasswordResetTokenUsed(tokenId, connection) {
    await connection.execute(
      `UPDATE password_reset_tokens
       SET used_at = UTC_TIMESTAMP()
       WHERE id = ? AND used_at IS NULL`,
      [tokenId]
    );
  }

  async updatePasswordHash({ userId, passwordHash }, connection) {
    await connection.execute(
      `UPDATE users
       SET password_hash = ?, updated_at = UTC_TIMESTAMP()
       WHERE id = ?`,
      [passwordHash, userId]
    );
  }

  // ---- Refresh token sessions (auth_sessions) ----

  async createSession({ userId, refreshTokenHash, ttlDays }, connection) {
    const [result] = await connection.execute(
      `INSERT INTO auth_sessions (user_id, refresh_token_hash, expires_at, revoked_at, created_at)
       VALUES (?, ?, DATE_ADD(UTC_TIMESTAMP(), INTERVAL ? DAY), NULL, UTC_TIMESTAMP())`,
      [userId, refreshTokenHash, ttlDays]
    );
    return Number(result.insertId);
  }

  async findSessionByHashForUpdate(refreshTokenHash, connection) {
    const [rows] = await connection.execute(
      `SELECT id, user_id, refresh_token_hash, expires_at, revoked_at, created_at,
              (expires_at <= UTC_TIMESTAMP()) AS is_expired
       FROM auth_sessions
       WHERE refresh_token_hash = ?
       LIMIT 1
       FOR UPDATE`,
      [refreshTokenHash]
    );
    return rows[0] ?? null;
  }

  async findActiveSessionById({ sessionId, userId }, connection = null) {
    const executor = connection ?? this.pool;
    const [rows] = await executor.execute(
      `SELECT id, user_id, expires_at, revoked_at
       FROM auth_sessions
       WHERE id = ? AND user_id = ? AND revoked_at IS NULL AND expires_at > UTC_TIMESTAMP()
       LIMIT 1`,
      [sessionId, userId]
    );
    return rows[0] ?? null;
  }

  async revokeSessionById(sessionId, connection) {
    await connection.execute(
      `UPDATE auth_sessions
       SET revoked_at = UTC_TIMESTAMP()
       WHERE id = ? AND revoked_at IS NULL`,
      [sessionId]
    );
  }

  async revokeAllUserSessions(userId, connection) {
    await connection.execute(
      `UPDATE auth_sessions
       SET revoked_at = UTC_TIMESTAMP()
       WHERE user_id = ? AND revoked_at IS NULL`,
      [userId]
    );
  }

  async revokeOtherUserSessions({ userId, currentSessionId }, connection) {
    const [result] = await connection.execute(
      `UPDATE auth_sessions
       SET revoked_at = UTC_TIMESTAMP()
       WHERE user_id = ?
         AND id <> ?
         AND revoked_at IS NULL
         AND expires_at > UTC_TIMESTAMP()`,
      [userId, currentSessionId]
    );
    return Number(result.affectedRows ?? 0);
  }
}
