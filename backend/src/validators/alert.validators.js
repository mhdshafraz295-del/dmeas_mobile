import { z } from 'zod';
import { SRI_LANKA_DISTRICTS } from './officerApplication.validators.js';

export const DISASTER_TYPES = Object.freeze([
  'flood',
  'landslide',
  'cyclone',
  'tsunami',
  'drought',
  'fire',
  'other',
]);

export const ALERT_SEVERITIES = Object.freeze([
  'low',
  'moderate',
  'high',
  'critical',
]);

export const ALERT_STATUSES = Object.freeze([
  'active',
  'resolved',
  'cancelled',
]);

const districtSet = new Set(SRI_LANKA_DISTRICTS);

const optionalAlertCoord = (min, max) =>
  z.preprocess((val) => {
    if (val === undefined || val === null || val === '') return undefined;
    const num = Number(val);
    return Number.isNaN(num) ? val : num;
  }, z.number().min(min).max(max).optional());

export const listAlertsQuerySchema = z
  .object({
    status: z.enum(ALERT_STATUSES).optional(),
    severity: z.enum(ALERT_SEVERITIES).optional(),
    disaster_type: z.enum(DISASTER_TYPES).optional(),
    district: z
      .string()
      .trim()
      .refine((v) => v === 'ALL' || districtSet.has(v), {
        message: 'Select a valid Sri Lankan district.',
      })
      .optional(),
    lat: optionalAlertCoord(-90, 90),
    lng: optionalAlertCoord(-180, 180),
    search: z.string().trim().max(120).optional(),
    page: z.coerce.number().int().min(1).default(1),
    limit: z.coerce.number().int().min(1).max(100).default(15),
  })
  .strict();

export const alertIdParamsSchema = z
  .object({
    id: z.coerce.number().int().positive(),
  })
  .strict();

const optionalTranslatedTitle = z
  .union([z.string().trim().max(160), z.null()])
  .optional()
  .transform((v) => (v && v.length > 0 ? v : null));

const optionalTranslatedMessage = z
  .union([z.string().trim().max(5000), z.null()])
  .optional()
  .transform((v) => (v && v.length > 0 ? v : null));

export const createAlertBodySchema = z
  .object({
    title: z
      .string()
      .trim()
      .min(3, 'Alert title must be at least 3 characters.')
      .max(160, 'Alert title must not exceed 160 characters.'),
    title_si: optionalTranslatedTitle,
    title_ta: optionalTranslatedTitle,
    message: z
      .string()
      .trim()
      .min(10, 'Alert message must be at least 10 characters.')
      .max(5000, 'Alert message must not exceed 5000 characters.'),
    message_si: optionalTranslatedMessage,
    message_ta: optionalTranslatedMessage,
    disaster_type: z.enum(DISASTER_TYPES),
    severity: z.enum(ALERT_SEVERITIES),
    target_districts: z
      .array(z.string().trim().min(1))
      .min(1, 'Select at least one target district or ALL.')
      .max(25, 'Too many districts selected.')
      .refine(
        (arr) => arr.every((d) => d === 'ALL' || districtSet.has(d)),
        { message: 'Target districts must contain valid Sri Lankan districts or ALL.' }
      )
      .transform((arr) => {
        if (arr.includes('ALL')) {
          return ['ALL'];
        }
        return Array.from(new Set(arr));
      }),
  })
  .strict();

export const updateAlertStatusBodySchema = z
  .object({
    status: z.enum(['resolved', 'cancelled']),
  })
  .strict();
