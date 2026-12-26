import { Router } from 'express';

export function createHealthRouter(healthController) {
  const router = Router();
  router.get('/', healthController.getHealth);
  router.get('/ready', healthController.getReadiness);
  return router;
}
