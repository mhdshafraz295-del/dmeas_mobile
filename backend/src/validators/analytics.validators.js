import { z } from 'zod';

const dateValue = z.string().date();
const districtValue = z.string().trim().min(2).max(80);

const analyticsBaseSchema = z.object({
  from: dateValue.optional(),
  to: dateValue.optional(),
  district: districtValue.optional(),
  category: z.enum(['flood', 'landslide', 'cyclone', 'tsunami', 'drought', 'fire', 'other']).optional(),
  severity: z.enum(['low', 'moderate', 'high', 'critical']).optional(),
  status: z.enum(['pending', 'verified', 'dispatched', 'resolved', 'rejected']).optional(),
  authority_id: z.coerce.number().int().positive().optional(),
  team_id: z.coerce.number().int().positive().optional(),
  search: z.string().trim().max(120).optional(),
  grain: z.enum(['day', 'week', 'month', 'year']).default('month'),
  sort_by: z.enum(['id','category','district','severity','created_at','status']).default('created_at'),
  sort_order: z.enum(['asc','desc']).default('desc'),
  page: z.coerce.number().int().min(1).default(1),
  limit: z.coerce.number().int().min(1).max(100).default(25),
}).strict();

function validateDateOrder(value, context) {
  if (value.from && value.to && value.from > value.to) {
    context.addIssue({ code: 'custom', path: ['to'], message: 'End date must be on or after start date.' });
  }
}

export const analyticsQuerySchema = analyticsBaseSchema.superRefine(validateDateOrder);

export const analyticsExportQuerySchema = analyticsBaseSchema.omit({ page: true, limit: true }).superRefine(validateDateOrder);
