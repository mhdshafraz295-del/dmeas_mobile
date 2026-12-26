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

async function shutdown(signal) {
  console.log(`[DMEAS] Received ${signal}. Shutting down gracefully...`);
  server.close(async () => {
    try {
      await dbPool.end();
    } finally {
      process.exit(0);
    }
  });
}

process.on('SIGINT', () => shutdown('SIGINT'));
process.on('SIGTERM', () => shutdown('SIGTERM'));
