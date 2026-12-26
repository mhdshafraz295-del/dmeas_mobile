/**
 * Parameterized SQL repository for officer applications, proof documents,
 * applicant verification/status tokens, and officer approval transactions.
 */
export class OfficerApplicationRepository {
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

  async findActiveApplicationByEmail(email, connection = null) {
    const executor = connection ?? this.pool;
    const [rows] = await executor.execute(
      `SELECT id, full_name, email, phone, officer_id, department, district,
              email_verified_at, application_status, reviewed_by, reviewed_at,
              rejection_reason, approved_user_id, previous_application_id,
              created_at, updated_at
       FROM officer_applications
       WHERE active_application_email = LOWER(TRIM(?))
       LIMIT 1`,
      [email]
    );
    return rows[0] ?? null;
  }

  async findLatestApplicationByEmail(email, connection = null) {
    const executor = connection ?? this.pool;
    const [rows] = await executor.execute(
      `SELECT id, full_name, email, phone, officer_id, department, district,
              email_verified_at, application_status, reviewed_by, reviewed_at,
              rejection_reason, approved_user_id, previous_application_id,
              created_at, updated_at
       FROM officer_applications
       WHERE email = ?
       ORDER BY id DESC
       LIMIT 1`,
      [email]
    );
    return rows[0] ?? null;
  }

  async findById(id, connection = null) {
    const executor = connection ?? this.pool;
    const [rows] = await executor.execute(
      `SELECT oa.id, oa.full_name, oa.email, oa.phone, oa.officer_id,
              oa.department, oa.district, oa.email_verified_at,
              oa.application_status, oa.reviewed_by, oa.reviewed_at,
              oa.rejection_reason, oa.approved_user_id,
              oa.previous_application_id, oa.created_at, oa.updated_at,
              reviewer.full_name AS reviewer_name,
              reviewer.email AS reviewer_email
       FROM officer_applications oa
       LEFT JOIN users reviewer ON reviewer.id = oa.reviewed_by
       WHERE oa.id = ?
       LIMIT 1`,
      [id]
    );
    return rows[0] ?? null;
  }

  async findByIdForUpdate(id, connection) {
    const [rows] = await connection.execute(
      `SELECT id, full_name, email, phone, officer_id, department, district,
              email_verified_at, application_status, reviewed_by, reviewed_at,
              rejection_reason, approved_user_id, previous_application_id,
              created_at, updated_at
       FROM officer_applications
       WHERE id = ?
       LIMIT 1
       FOR UPDATE`,
      [id]
    );
    return rows[0] ?? null;
  }

  async findApprovedByUserIdForUpdate(userId, connection) {
    const [rows] = await connection.execute(
      `SELECT id, email_verified_at, application_status, reviewed_by, approved_user_id
       FROM officer_applications
       WHERE approved_user_id = ?
       LIMIT 1
       FOR UPDATE`,
      [userId]
    );
    return rows[0] ?? null;
  }

  async createApplication(
    { fullName, email, phone, officerId, department, district, previousApplicationId = null },
    connection
  ) {
    const [result] = await connection.execute(
      `INSERT INTO officer_applications
         (full_name, email, phone, officer_id, department, district,
          email_verified_at, application_status, previous_application_id,
          created_at, updated_at)
       VALUES (?, ?, ?, ?, ?, ?, NULL, 'pending_email_verification', ?, UTC_TIMESTAMP(), UTC_TIMESTAMP())`,
      [fullName, email, phone, officerId, department, district, previousApplicationId]
    );
    return Number(result.insertId);
  }

  async markApplicationEmailVerified(applicationId, connection) {
    await connection.execute(
      `UPDATE officer_applications
       SET email_verified_at = COALESCE(email_verified_at, UTC_TIMESTAMP()),
           application_status = 'email_verified_draft',
           updated_at = UTC_TIMESTAMP()
       WHERE id = ? AND application_status = 'pending_email_verification'`,
      [applicationId]
    );
  }

  async markApplicationPendingReview(applicationId, connection) {
    await connection.execute(
      `UPDATE officer_applications
       SET application_status = 'pending_review',
           updated_at = UTC_TIMESTAMP()
       WHERE id = ? AND application_status = 'email_verified_draft' AND email_verified_at IS NOT NULL`,
      [applicationId]
    );
  }

  async markApplicationApproved({ applicationId, reviewedBy, approvedUserId }, connection) {
    await connection.execute(
      `UPDATE officer_applications
       SET application_status = 'approved',
           reviewed_by = ?,
           reviewed_at = UTC_TIMESTAMP(),
           approved_user_id = ?,
           rejection_reason = NULL,
           updated_at = UTC_TIMESTAMP()
       WHERE id = ? AND application_status = 'pending_review' AND email_verified_at IS NOT NULL`,
      [reviewedBy, approvedUserId, applicationId]
    );
  }

  async markApplicationRejected({ applicationId, reviewedBy, rejectionReason }, connection) {
    await connection.execute(
      `UPDATE officer_applications
       SET application_status = 'rejected',
           reviewed_by = ?,
           reviewed_at = UTC_TIMESTAMP(),
           rejection_reason = ?,
           updated_at = UTC_TIMESTAMP()
       WHERE id = ? AND application_status = 'pending_review'`,
      [reviewedBy, rejectionReason, applicationId]
    );
  }

  async listApplications({ status, district, search, page, limit }) {
    const where = [];
    const params = [];

    if (status) {
      where.push('oa.application_status = ?');
      params.push(status);
    }
    if (district) {
      where.push('oa.district = ?');
      params.push(district);
    }
    if (search) {
      where.push(
        '(oa.full_name LIKE ? OR oa.email LIKE ? OR oa.officer_id LIKE ? OR oa.department LIKE ?)'
      );
      const pattern = `%${search}%`;
      params.push(pattern, pattern, pattern, pattern);
    }

    const whereClause = where.length > 0 ? `WHERE ${where.join(' AND ')}` : '';
    const offset = (page - 1) * limit;

    const [countRows] = await this.pool.execute(
      `SELECT COUNT(*) AS total FROM officer_applications oa ${whereClause}`,
      params
    );
    const total = Number(countRows[0]?.total ?? 0);

    const [rows] = await this.pool.execute(
      `SELECT oa.id, oa.full_name, oa.email, oa.phone, oa.officer_id,
              oa.department, oa.district, oa.email_verified_at,
              oa.application_status, oa.reviewed_by, oa.reviewed_at,
              oa.rejection_reason, oa.approved_user_id,
              oa.previous_application_id, oa.created_at, oa.updated_at,
              (SELECT COUNT(*) FROM officer_application_documents d WHERE d.application_id = oa.id) AS document_count
       FROM officer_applications oa
       ${whereClause}
       ORDER BY oa.created_at DESC, oa.id DESC
       LIMIT ? OFFSET ?`,
      [...params, limit, offset]
    );

    return { rows, total };
  }

  async getApplicationHistoryChain(startPreviousId) {
    const history = [];
    let currentId = startPreviousId;
    const seen = new Set();

    while (currentId && !seen.has(currentId) && history.length < 20) {
      seen.add(currentId);
      const row = await this.findById(currentId);
      if (!row) {
        break;
      }
      history.push(row);
      currentId = row.previous_application_id;
    }

    return history;
  }

  // ---- Proof documents ----

  async countDocumentsByApplicationId(applicationId, connection = null) {
    const executor = connection ?? this.pool;
    const [rows] = await executor.execute(
      'SELECT COUNT(*) AS cnt FROM officer_application_documents WHERE application_id = ?',
      [applicationId]
    );
    return Number(rows[0]?.cnt ?? 0);
  }

  async insertDocument(
    { applicationId, originalFilename, storageKey, mimeType, fileSize },
    connection
  ) {
    const [result] = await connection.execute(
      `INSERT INTO officer_application_documents
         (application_id, original_filename, storage_key, mime_type, file_size, created_at)
       VALUES (?, ?, ?, ?, ?, UTC_TIMESTAMP())`,
      [applicationId, originalFilename, storageKey, mimeType, fileSize]
    );
    return Number(result.insertId);
  }

  async listDocumentsByApplicationId(applicationId, connection = null) {
    const executor = connection ?? this.pool;
    const [rows] = await executor.execute(
      `SELECT id, application_id, original_filename, mime_type, file_size, created_at
       FROM officer_application_documents
       WHERE application_id = ?
       ORDER BY id ASC`,
      [applicationId]
    );
    return rows;
  }

  async findDocumentForDownload({ applicationId, documentId }, connection = null) {
    const executor = connection ?? this.pool;
    const [rows] = await executor.execute(
      `SELECT id, application_id, original_filename, storage_key, mime_type, file_size, created_at
       FROM officer_application_documents
       WHERE id = ? AND application_id = ?
       LIMIT 1`,
      [documentId, applicationId]
    );
    return rows[0] ?? null;
  }

  // ---- Applicant verification & status tokens ----

  async invalidateUnusedAppTokens(applicationId, connection) {
    await connection.execute(
      `UPDATE officer_application_verification_tokens
       SET used_at = UTC_TIMESTAMP()
       WHERE application_id = ? AND used_at IS NULL`,
      [applicationId]
    );
  }

  async createAppToken({ applicationId, tokenHash, ttlMinutes }, connection) {
    await connection.execute(
      `INSERT INTO officer_application_verification_tokens
         (application_id, token_hash, expires_at, used_at, created_at)
       VALUES (?, ?, DATE_ADD(UTC_TIMESTAMP(), INTERVAL ? MINUTE), NULL, UTC_TIMESTAMP())`,
      [applicationId, tokenHash, ttlMinutes]
    );
  }

  async findAppTokenByHashForUpdate(tokenHash, connection) {
    const [rows] = await connection.execute(
      `SELECT id, application_id, token_hash, expires_at, used_at, created_at,
              (expires_at <= UTC_TIMESTAMP()) AS is_expired
       FROM officer_application_verification_tokens
       WHERE token_hash = ?
       LIMIT 1
       FOR UPDATE`,
      [tokenHash]
    );
    return rows[0] ?? null;
  }

  async markAppTokenUsed(tokenId, connection) {
    await connection.execute(
      `UPDATE officer_application_verification_tokens
       SET used_at = UTC_TIMESTAMP()
       WHERE id = ? AND used_at IS NULL`,
      [tokenId]
    );
  }

  // ---- Officer user provisioning & activation ----

  async findUserByEmailForUpdate(email, connection) {
    const [rows] = await connection.execute(
      `SELECT u.id, u.role_id, r.name AS role_name, u.email, u.account_status
       FROM users u
       INNER JOIN roles r ON r.id = u.role_id
       WHERE u.email = ?
       LIMIT 1
       FOR UPDATE`,
      [email]
    );
    return rows[0] ?? null;
  }

  async createPendingActivationOfficerUser(
    { roleId, fullName, email, phone, emailVerifiedAt },
    connection
  ) {
    const [result] = await connection.execute(
      `INSERT INTO users
         (role_id, full_name, email, phone, password_hash, account_status,
          email_verified_at, created_at, updated_at)
       VALUES (?, ?, ?, ?, NULL, 'pending_activation', ?, UTC_TIMESTAMP(), UTC_TIMESTAMP())`,
      [roleId, fullName, email, phone, emailVerifiedAt]
    );
    return Number(result.insertId);
  }

  async activateOfficerUser({ userId, passwordHash }, connection) {
    await connection.execute(
      `UPDATE users
       SET password_hash = ?,
           account_status = 'active',
           updated_at = UTC_TIMESTAMP()
       WHERE id = ? AND account_status = 'pending_activation' AND email_verified_at IS NOT NULL`,
      [passwordHash, userId]
    );
  }
}
