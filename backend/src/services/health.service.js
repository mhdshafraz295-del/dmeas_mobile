import { AppError } from '../utils/appError.js';

export class HealthService {
  constructor(healthRepository) {
    this.healthRepository = healthRepository;
  }

  getLiveness() {
    return {
      status: 'ok',
      service: 'dmeas-backend',
      uptimeSeconds: Number(process.uptime().toFixed(2)),
    };
  }

  async getReadiness() {
    let dbStatus;
    try {
      dbStatus = await this.healthRepository.checkDatabaseHealth();
    } catch {
      throw new AppError('Database connectivity check failed.', {
        statusCode: 503,
        code: 'SERVICE_UNAVAILABLE',
      });
    }

    const isUtc = dbStatus.sessionTimeZone === '+00:00';
    const hasAllTables = dbStatus.missingTables.length === 0;

    if (!dbStatus.connected || !hasAllTables || !isUtc) {
      throw new AppError('Database readiness requirements are not satisfied.', {
        statusCode: 503,
        code: 'SERVICE_UNAVAILABLE',
        details: {
          databaseConnected: dbStatus.connected,
          utcEnforced: isUtc,
          verifiedTables: dbStatus.verifiedTableCount,
          expectedTables: dbStatus.expectedTableCount,
        },
      });
    }

    return {
      status: 'ready',
      database: {
        connected: true,
        utcEnforced: true,
        verifiedTables: dbStatus.verifiedTableCount,
        expectedTables: dbStatus.expectedTableCount,
      },
    };
  }
}
