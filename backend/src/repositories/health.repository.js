const REQUIRED_MODULE7_TABLES = Object.freeze([
  'roles',
  'users',
  'officer_applications',
  'officer_application_documents',
  'officer_application_verification_tokens',
  'account_activation_tokens',
  'password_reset_tokens',
  'auth_sessions',
  'audit_logs',
]);

/**
 * Read-only parameterized database checks for readiness verification.
 */
export class HealthRepository {
  constructor(pool, databaseName) {
    this.pool = pool;
    this.databaseName = databaseName;
  }

  async checkDatabaseHealth() {
    const [pingRows] = await this.pool.execute(
      'SELECT 1 AS ok, @@session.time_zone AS session_time_zone, UTC_TIMESTAMP() AS server_utc_time'
    );

    const placeholders = REQUIRED_MODULE7_TABLES.map(() => '?').join(', ');
    const [tableRows] = await this.pool.execute(
      `SELECT TABLE_NAME AS table_name
       FROM information_schema.TABLES
       WHERE TABLE_SCHEMA = ?
         AND TABLE_NAME IN (${placeholders})`,
      [this.databaseName, ...REQUIRED_MODULE7_TABLES]
    );

    const presentTables = new Set(tableRows.map((row) => row.table_name));
    const missingTables = REQUIRED_MODULE7_TABLES.filter(
      (tableName) => !presentTables.has(tableName)
    );

    return {
      connected: pingRows[0]?.ok === 1,
      sessionTimeZone: pingRows[0]?.session_time_zone ?? null,
      expectedTableCount: REQUIRED_MODULE7_TABLES.length,
      verifiedTableCount: presentTables.size,
      missingTables,
    };
  }
}
