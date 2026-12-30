import { Router } from 'express';
import { requireRoles } from '../middleware/authenticate.js';
import { validateRequest } from '../middleware/validateRequest.js';
import { gisHistoryQuerySchema,gisIdParamsSchema,gisLocationBodySchema,gisPlaceBodySchema,gisZoneBodySchema } from '../validators/gis.validators.js';

export function createGisRouter({controller,authenticate}) {
  const router=Router(); router.use(authenticate);
  const viewer=requireRoles('admin','officer'); const publicMapViewer=requireRoles('admin','officer','civilian'); const officer=requireRoles('officer'); const admin=requireRoles('admin');
  router.get('/zones',publicMapViewer,controller.listZones);
  router.post('/zones',admin,validateRequest({body:gisZoneBodySchema}),controller.createZone);
  router.patch('/zones/:id',admin,validateRequest({params:gisIdParamsSchema,body:gisZoneBodySchema}),controller.updateZone);
  router.get('/places',publicMapViewer,controller.listPlaces);
  router.post('/places',admin,validateRequest({body:gisPlaceBodySchema}),controller.createPlace);
  router.patch('/places/:id',admin,validateRequest({params:gisIdParamsSchema,body:gisPlaceBodySchema}),controller.updatePlace);
  router.post('/locations',officer,validateRequest({body:gisLocationBodySchema}),controller.shareLocation);
  router.get('/locations',viewer,validateRequest({query:gisHistoryQuerySchema}),controller.listLocations);
  router.get('/zone-events',viewer,validateRequest({query:gisHistoryQuerySchema}),controller.listZoneEvents);
  return router;
}
