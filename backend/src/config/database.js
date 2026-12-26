import mysql from 'mysql2/promise';

/**
 * Creates a least-privilege mysql2/promise connection pool with UTC enforced
 * on every newly established connection.
 */
export function createDatabasePool(env) {
  const pool = mysql.createPool({
    host: env.DB_HOST,
    port: env.DB_PORT,
    database: env.DB_NAME,
    user: env.DB_USER,
    password: env.DB_PASSWORD,
    waitForConnections: true,
    connectionLimit: 10,
    maxIdle: 5,
    idleTimeout: 60000,
    queueLimit: 0,
    enableKeepAlive: true,
    timezone: 'Z',
    dateStrings: false,
    multipleStatements: false,
  });

  // Enforce UTC session timezone on every connection created by the pool.
  pool.on('connection', (connection) => {
    connection.query("SET time_zone = '+00:00'");
  });

  return pool;
}
