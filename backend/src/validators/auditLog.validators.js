import { z } from 'zod';

const isoDateOnly = z
  .string()
  .trim()
  .regex(/^\d{4}-\d{2}-\d{2}$/, 'Date must use YYYY-MM-DD format.');

export const listAuditLogsQuerySchema = z
  .object({
    page: z.coerce.number().int().min(1).default(1),
    limit: z.coerce.number().int().min(1).max(50).default(8),
    search: z.string().trim().max(120).optional(),
    action: z.string().trim().max(80).optional(),
    from: isoDateOnly.optional(),
    to: isoDateOnly.optional(),
  })
  .strict();

export const exportAuditLogsQuerySchema = z
  .object({
    search: z.string().trim().max(120).optional(),
    action: z.string().trim().max(80).optional(),
    from: isoDateOnly.optional(),
    to: isoDateOnly.optional(),
  })
  .strict();
