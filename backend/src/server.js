import { createApp } from './app.js';
import { createDatabasePool } from './config/database.js';
import { getEnv } from './config/env.js';

const env = getEnv();
const dbPool = createDatabasePool(env);
const app = createApp({ env, dbPool });

const server = app.listen(env.PORT, env.HOST, () => {
  console.log(
    `[DMEAS] Backend listening on http://${env.HOST}:${env.PORT} (${env.NODE_ENV})`
  );
});

const escalationTimer = setInterval(() => {
  app.locals.authorityDispatchService.processDueEscalations().catch((error) => {
    console.error(`[DMEAS][Escalation] Scheduler error: ${error.message}`);
  });
}, 60_000);
escalationTimer.unref();

async function shutdown(signal) {
  console.log(`[DMEAS] Received ${signal}. Shutting down gracefully...`);
  server.close(async () => {
    clearInterval(escalationTimer);
    try {
      await dbPool.end();
    } finally {
      process.exit(0);
    }
  });
}

process.on('SIGINT', () => shutdown('SIGINT'));
process.on('SIGTERM', () => shutdown('SIGTERM'));
