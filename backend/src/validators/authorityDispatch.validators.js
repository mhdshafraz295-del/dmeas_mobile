import { z } from 'zod';
import { SRI_LANKA_DISTRICTS } from './officerApplication.validators.js';

const categories = ['flood','landslide','cyclone','tsunami','drought','fire','medical','accident','other'];
const routingCategories = ['*', ...categories];
const district = z.string().trim().refine((value) => value === 'ALL' || SRI_LANKA_DISTRICTS.includes(value), 'Select a valid district.');
const nullableText = (max) => z.union([z.string().trim().max(max), z.null()]).optional().transform((value) => typeof value === 'string' && value ? value : null);

export const coordinationListQuerySchema = z.object({
  status: z.enum(['pending','verified','dispatched','resolved','rejected']).optional(),
}).strict();
export const coordinationIdParamsSchema = z.object({ id: z.coerce.number().int().positive() }).strict();
export const authorityParamsSchema = z.object({ authorityId: z.coerce.number().int().positive() }).strict();
export const assignmentParamsSchema = z.object({ assignmentId: z.coerce.number().int().positive() }).strict();
export const notificationParamsSchema = z.object({ notificationId: z.coerce.number().int().positive() }).strict();
export const escalationParamsSchema = z.object({ escalationId: z.coerce.number().int().positive() }).strict();
export const saveAuthorityBodySchema = z.object({
  name: z.string().trim().min(2).max(160),
  authority_type: z.enum(['dmc','police','fire_rescue','hospital_ambulance','local_government']),
  district,
  contact_name: nullableText(160),
  contact_email: z.union([z.string().trim().email().max(254), z.null()]).optional().transform((value) => value || null),
  contact_phone: nullableText(32),
  categories: z.array(z.enum(routingCategories)).min(1).max(routingCategories.length),
  is_active: z.boolean().optional().default(true),
}).strict().transform((value) => ({ name: value.name, authorityType: value.authority_type, district: value.district, contactName: value.contact_name, contactEmail: value.contact_email, contactPhone: value.contact_phone, categories: [...new Set(value.categories)], isActive: value.is_active }));
export const saveTeamBodySchema = z.object({
  authority_id: z.coerce.number().int().positive(),
  name: z.string().trim().min(2).max(160),
  team_type: z.string().trim().min(2).max(80),
  personnel: nullableText(1000),
  vehicle: nullableText(160),
  availability: z.enum(['available','busy','unavailable']).default('available'),
  is_active: z.boolean().optional().default(true),
}).strict().transform((value) => ({ authorityId: value.authority_id, name: value.name, teamType: value.team_type, personnel: value.personnel, vehicle: value.vehicle, availability: value.availability, isActive: value.is_active }));
export const forwardIncidentBodySchema = z.object({ authority_id: z.coerce.number().int().positive() }).strict();
export const authorityResponseBodySchema = z.object({ response: z.enum(['accept','decline']), reason: nullableText(500) }).strict().superRefine((value, ctx) => {
  if (value.response === 'decline' && !value.reason) ctx.addIssue({ code: 'custom', path: ['reason'], message: 'A reason is required when declining an incident.' });
});
export const assignTeamBodySchema = z.object({
  team_id: z.coerce.number().int().positive(),
  responsible_officer_id: z.coerce.number().int().positive().optional(),
  notes: nullableText(500),
}).strict();
export const assignmentStatusBodySchema = z.object({ status: z.enum(['dispatched','arrived','completed','cancelled']) }).strict();
export const escalationStatusBodySchema = z.object({ status: z.enum(['acknowledged','closed']) }).strict();
export const escalationBodySchema = z.object({ authority_id: z.coerce.number().int().positive().nullable().optional(), reason: z.string().trim().min(5).max(500) }).strict();
