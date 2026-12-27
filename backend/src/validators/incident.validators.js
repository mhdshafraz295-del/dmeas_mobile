import { z } from 'zod';
import { ALERT_SEVERITIES } from './alert.validators.js';
import { SRI_LANKA_DISTRICTS } from './officerApplication.validators.js';

export const INCIDENT_DISASTER_TYPES = Object.freeze([
  'flood',
  'landslide',
  'cyclone',
  'tsunami',
  'drought',
  'fire',
  'medical',
  'accident',
  'other',
]);

export const TARGET_SERVICES = Object.freeze([
  'ambulance',
  'fire',
  'police',
  'dmc',
]);

export const INCIDENT_STATUSES = Object.freeze([
  'pending',
  'verified',
  'dispatched',
  'resolved',
  'rejected',
]);

const districtSet = new Set(SRI_LANKA_DISTRICTS);

const coercedBoolean = z.preprocess((val) => {
  if (typeof val === 'boolean') return val;
  if (typeof val === 'string') {
    const lower = val.trim().toLowerCase();
    if (lower === 'true' || lower === '1') return true;
    if (lower === 'false' || lower === '0' || lower === '') return false;
  }
  if (typeof val === 'number') return val !== 0;
  return val;
}, z.boolean());

const optionalCoordinate = (min, max) =>
  z.preprocess((val) => {
    if (val === undefined || val === null || val === '') return undefined;
    const num = Number(val);
    return Number.isNaN(num) ? val : num;
  }, z.number().min(min).max(max).optional());

const requiredCoordinate = (min, max) =>
  z.preprocess((val) => {
    if (val === undefined || val === null || val === '') return val;
    const num = Number(val);
    return Number.isNaN(num) ? val : num;
  }, z.number().min(min).max(max));

export const listIncidentsQuerySchema = z
  .object({
    status: z.enum(INCIDENT_STATUSES).optional(),
    severity: z.enum(ALERT_SEVERITIES).optional(),
    disaster_type: z.enum(INCIDENT_DISASTER_TYPES).optional(),
    target_service: z.enum(TARGET_SERVICES).optional(),
    district: z
      .string()
      .trim()
      .refine((v) => districtSet.has(v), {
        message: 'Select a valid Sri Lankan district.',
      })
      .optional(),
    lat: optionalCoordinate(-90, 90),
    lng: optionalCoordinate(-180, 180),
    page: z.coerce.number().int().min(1).default(1),
    limit: z.coerce.number().int().min(1).max(100).default(25),
  })
  .strict();

export const incidentIdParamsSchema = z
  .object({
    id: z.coerce.number().int().positive(),
  })
  .strict();

export const createIncidentBodySchema = z
  .object({
    disaster_type: z.enum(INCIDENT_DISASTER_TYPES).default('other'),
    severity: z.enum(ALERT_SEVERITIES).optional(),
    is_sos: coercedBoolean.optional().default(false),
    district: z.string().trim().max(80).optional(),
    location_text: z.string().trim().max(200).optional(),
    description: z.string().trim().max(3000).optional(),
    latitude: optionalCoordinate(-90, 90),
    longitude: optionalCoordinate(-180, 180),
    road_blocked: coercedBoolean.optional().default(false),
    suggested_route_note: z
      .union([z.string().trim().max(500), z.null()])
      .optional()
      .transform((v) => (v && v.length > 0 ? v : null)),
  })
  .strict()
  .superRefine((data, ctx) => {
    if (!data.is_sos) {
      if (!data.severity) {
        ctx.addIssue({
          code: z.ZodIssueCode.custom,
          path: ['severity'],
          message: 'Severity is required.',
        });
      }
      if (!data.district || !districtSet.has(data.district)) {
        ctx.addIssue({
          code: z.ZodIssueCode.custom,
          path: ['district'],
          message: 'Select a valid Sri Lankan district.',
        });
      }
      if (!data.location_text || data.location_text.length < 3) {
        ctx.addIssue({
          code: z.ZodIssueCode.custom,
          path: ['location_text'],
          message: 'Location or landmark must be at least 3 characters.',
        });
      }
      if (!data.description || data.description.length < 10) {
        ctx.addIssue({
          code: z.ZodIssueCode.custom,
          path: ['description'],
          message: 'Description must be at least 10 characters.',
        });
      }
    } else if (data.district && data.district.length > 0 && !districtSet.has(data.district)) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ['district'],
        message: 'Select a valid Sri Lankan district.',
      });
    }
  });

export const updateIncidentStatusBodySchema = z
  .object({
    status: z.enum(['verified', 'dispatched', 'resolved', 'rejected']),
    review_notes: z
      .union([z.string().trim().max(500), z.null()])
      .optional()
      .transform((v) => (v && v.length > 0 ? v : null)),
    road_blocked: coercedBoolean.optional(),
    suggested_route_note: z
      .union([z.string().trim().max(500), z.null()])
      .optional()
      .transform((v) => (v && v.length > 0 ? v : null)),
    broadcast_alert: coercedBoolean.optional(),
  })
  .strict();

export const updateLocationBodySchema = z
  .object({
    latitude: requiredCoordinate(-90, 90),
    longitude: requiredCoordinate(-180, 180),
  })
  .strict();
