import { z } from 'zod';

const coordinate = (min,max) => z.coerce.number().min(min).max(max);
const district = z.string().trim().min(2).max(80);
const polygon = z.array(z.tuple([coordinate(-90,90),coordinate(-180,180)])).min(3).max(500);

export const gisIdParamsSchema = z.object({ id:z.coerce.number().int().positive() }).strict();
export const gisLocationBodySchema = z.object({
  latitude:coordinate(-90,90), longitude:coordinate(-180,180),
  team_id:z.coerce.number().int().positive().optional(),
  sharing_active:z.boolean().optional().default(true),
}).strict();
export const gisHistoryQuerySchema = z.object({
  history:z.preprocess((v)=>v==='true'||v===true,(z.boolean())).optional(),
  from:z.string().datetime().optional(), to:z.string().datetime().optional(),
}).strict();
export const gisZoneBodySchema = z.object({
  name:z.string().trim().min(2).max(160), zone_type:z.enum(['emergency','restricted']),
  shape_type:z.enum(['circle','polygon']), district,
  center_latitude:coordinate(-90,90).optional(), center_longitude:coordinate(-180,180).optional(),
  radius_meters:z.coerce.number().positive().max(100000).optional(),
  polygon_coordinates:polygon.optional(), description:z.string().trim().max(1000).nullable().optional(),
  is_active:z.boolean().optional(),
}).strict().superRefine((v,ctx)=>{
  if(v.shape_type==='circle' && (v.center_latitude===undefined || v.center_longitude===undefined || v.radius_meters===undefined)) ctx.addIssue({code:'custom',message:'A circular zone needs center coordinates and radius.'});
  if(v.shape_type==='polygon' && !v.polygon_coordinates) ctx.addIssue({code:'custom',message:'A polygon zone needs at least three coordinate points.'});
});
export const gisPlaceBodySchema = z.object({
  name:z.string().trim().min(2).max(160), place_type:z.enum(['shelter','hospital','safe_point','affected_area']),
  district, latitude:coordinate(-90,90), longitude:coordinate(-180,180),
  address:z.string().trim().max(300).nullable().optional(), contact_name:z.string().trim().max(160).nullable().optional(),
  contact_phone:z.string().trim().max(32).nullable().optional(), contact_email:z.string().email().max(254).nullable().optional(),
  notes:z.string().trim().max(1000).nullable().optional(),is_active:z.boolean().optional(),
}).strict();
