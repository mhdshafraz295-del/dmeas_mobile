import path from 'node:path';
import { fileURLToPath } from 'node:url';
import cookieParser from 'cookie-parser';
import cors from 'cors';
import express from 'express';
import helmet from 'helmet';
import { AlertController } from './controllers/alert.controller.js';
import { AnalyticsController } from './controllers/analytics.controller.js';
import { AuthorityDispatchController } from './controllers/authorityDispatch.controller.js';
import { AuditLogController } from './controllers/auditLog.controller.js';
import { AuthController } from './controllers/auth.controller.js';
import { HealthController } from './controllers/health.controller.js';
import { GisController } from './controllers/gis.controller.js';
import { IncidentController } from './controllers/incident.controller.js';
import { OfficerApplicationController } from './controllers/officerApplication.controller.js';
import { UserAdminController } from './controllers/userAdmin.controller.js';
import { UserController } from './controllers/user.controller.js';
import { createAuthenticateMiddleware } from './middleware/authenticate.js';
import { createAuthenticateApplicantMiddleware } from './middleware/authenticateApplicant.js';
import { errorHandler, notFoundHandler } from './middleware/errorHandler.js';
import {
  createApiRateLimiter,
  createAuthRateLimiters,
} from './middleware/rateLimiter.js';
import { createDocumentUploadMiddleware } from './middleware/uploadDocument.js';
import { createIncidentPhotoUploadMiddleware } from './middleware/uploadIncidentPhoto.js';
import { AlertRepository } from './repositories/alert.repository.js';
import { AnalyticsRepository } from './repositories/analytics.repository.js';
import { AuthorityDispatchRepository } from './repositories/authorityDispatch.repository.js';
import { AuditRepository } from './repositories/audit.repository.js';
import { AuthRepository } from './repositories/auth.repository.js';
import { HealthRepository } from './repositories/health.repository.js';
import { IncidentRepository } from './repositories/incident.repository.js';
import { GisRepository } from './repositories/gis.repository.js';
import { OfficerApplicationRepository } from './repositories/officerApplication.repository.js';
import { UserAdminRepository } from './repositories/userAdmin.repository.js';
import { createApiRouter } from './routes/index.js';
import { AlertService } from './services/alert.service.js';
import { AnalyticsService } from './services/analytics.service.js';
import { AuthorityDispatchService } from './services/authorityDispatch.service.js';
import { AuthService } from './services/auth.service.js';
import { DocumentStorageService } from './services/documentStorage.service.js';
import { EmailService } from './services/email.service.js';
import { HealthService } from './services/health.service.js';
import { IncidentService } from './services/incident.service.js';
import { GisService } from './services/gis.service.js';
import { OfficerApplicationService } from './services/officerApplication.service.js';
import { UserAdminService } from './services/userAdmin.service.js';
import { UserService } from './services/user.service.js';
import { JwtService } from './utils/jwt.js';

export function createApp({
  env,
  dbPool,
  healthRepository,
  emailService,
  documentStorage,
  rateLimitOptions,
  disableAuthRateLimits = false,
}) {
  const app = express();
  app.disable('x-powered-by');

  app.use(helmet());

  const allowedOrigins = new Set(env.ALLOWED_ORIGINS);
  app.use(
    cors({
      origin(origin, callback) {
        if (!origin) {
          return callback(null, true);
        }
        let isLocalFlutterWebOrigin = false;
        try {
          const parsedOrigin = new URL(origin);
          isLocalFlutterWebOrigin =
            parsedOrigin.protocol === 'http:' &&
            (parsedOrigin.hostname === 'localhost' ||
              parsedOrigin.hostname === '127.0.0.1');
        } catch {
          isLocalFlutterWebOrigin = false;
        }
        if (allowedOrigins.has(origin) || isLocalFlutterWebOrigin) {
          return callback(null, true);
        }
        const corsError = new Error('Origin denied by CORS policy.');
        corsError.code = 'CORS_ORIGIN_DENIED';
        return callback(corsError);
      },
      methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'],
      allowedHeaders: ['Content-Type', 'Authorization', 'X-CSRF-Token'],
      exposedHeaders: ['Content-Disposition'],
      credentials: true,
      optionsSuccessStatus: 204,
    })
  );

  app.use(cookieParser());
  app.use(express.json({ limit: '100kb', strict: true }));
  app.use(express.urlencoded({ extended: false, limit: '100kb' }));

  const isProduction = env.NODE_ENV === 'production';

  app.use(
    '/api',
    createApiRateLimiter({
      isProduction,
      ...rateLimitOptions,
    })
  );

  const resolvedHealthRepo =
    healthRepository ?? new HealthRepository(dbPool, env.DB_NAME);
  const healthService = new HealthService(resolvedHealthRepo);
  const healthController = new HealthController(healthService);

  const authRepository = new AuthRepository(dbPool);
  const auditRepository = new AuditRepository(dbPool);
  const officerAppRepository = new OfficerApplicationRepository(dbPool);
  const userAdminRepository = new UserAdminRepository(dbPool);
  const alertRepository = new AlertRepository(dbPool, env.DB_NAME);
  const incidentRepository = new IncidentRepository(dbPool);
  const authorityDispatchRepository = new AuthorityDispatchRepository(dbPool);
  const gisRepository = new GisRepository(dbPool);
  const analyticsRepository = new AnalyticsRepository(dbPool);

  const jwtService = new JwtService(env);
  const resolvedEmailService = emailService ?? new EmailService(env);
  const resolvedDocumentStorage =
    documentStorage ?? new DocumentStorageService(env.OFFICER_DOCUMENTS_DIR);

  const authService = new AuthService({
    env,
    authRepository,
    auditRepository,
    jwtService,
    emailService: resolvedEmailService,
  });
  const userService = new UserService({ authRepository, auditRepository });
  const userAdminService = new UserAdminService({
    userAdminRepository,
    authRepository,
    auditRepository,
  });
  const officerApplicationService = new OfficerApplicationService({
    env,
    officerAppRepository,
    authRepository,
    auditRepository,
    documentStorage: resolvedDocumentStorage,
    jwtService,
    emailService: resolvedEmailService,
  });

  const alertService = new AlertService({
    alertRepository,
    auditRepository,
    emailService: resolvedEmailService,
  });
  const incidentService = new IncidentService({
    incidentRepository,
    alertRepository,
    auditRepository,
    emailService: resolvedEmailService,
  });
  const authorityDispatchService = new AuthorityDispatchService({
    repository: authorityDispatchRepository,
    incidentService,
    emailService: resolvedEmailService,
    auditRepository,
    escalationMinutes: env.MODULE3_ESCALATION_MINUTES,
  });
  incidentService.authorityDispatchService = authorityDispatchService;
  const gisService = new GisService({ repository: gisRepository });
  const analyticsService = new AnalyticsService(analyticsRepository);

  const authenticate = createAuthenticateMiddleware({
    jwtService,
    authRepository,
  });
  const authenticateApplicant = createAuthenticateApplicantMiddleware({
    jwtService,
  });
  const uploadDocument = createDocumentUploadMiddleware({
    maxBytes: env.OFFICER_DOCUMENT_MAX_BYTES,
  });
  const backendRootDir = path.resolve(
    path.dirname(fileURLToPath(import.meta.url)),
    '..'
  );
  const incidentUploadsDir = path.join(backendRootDir, 'uploads', 'incidents');
  const uploadIncidentPhoto = createIncidentPhotoUploadMiddleware({
    uploadsDir: incidentUploadsDir,
  });

  app.use(
    '/uploads/incidents',
    express.static(incidentUploadsDir, {
      fallthrough: false,
      index: false,
      setHeaders: (res) => {
        res.setHeader('Cross-Origin-Resource-Policy', 'cross-origin');
      },
    })
  );
  const authRateLimiters = createAuthRateLimiters({
    disabled: disableAuthRateLimits,
    isProduction,
  });

  const authController = new AuthController({ env, authService, jwtService });
  const userController = new UserController({ userService });
  const userAdminController = new UserAdminController({ userAdminService });
  const officerApplicationController = new OfficerApplicationController({
    officerApplicationService,
  });
  const auditLogController = new AuditLogController({ auditRepository });
  const alertController = new AlertController({ alertService });
  const incidentController = new IncidentController({ incidentService });
  const authorityDispatchController = new AuthorityDispatchController({ service: authorityDispatchService });
  const gisController = new GisController({ service: gisService });
  const analyticsController = new AnalyticsController(analyticsService);

  app.use(
    '/api',
    createApiRouter({
      healthController,
      authController,
      userController,
      userAdminController,
      officerApplicationController,
      auditLogController,
      alertController,
      analyticsController,
      incidentController,
      authorityDispatchController,
      gisController,
      authenticate,
      authenticateApplicant,
      uploadDocument,
      uploadIncidentPhoto,
      authRateLimiters,
    })
  );

  app.locals.authorityDispatchService = authorityDispatchService;

  app.use(notFoundHandler);
  app.use(errorHandler);

  return app;
}
