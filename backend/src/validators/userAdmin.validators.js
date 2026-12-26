import { z } from 'zod';

const normalizedEmail = z
  .string()
  .trim()
  .min(3)
  .max(255)
  .email('Enter a valid email address.')
  .transform((v) => v.toLowerCase());

const phoneSchema = z
  .string()
  .trim()
  .regex(/^\+?[0-9\s\-()]{9,20}$/, 'Enter a valid phone number.')
  .refine(
    (value) => {
      const digits = value.replace(/\D/g, '');
      return digits.length >= 9 && digits.length <= 15;
    },
    { message: 'Phone number must contain between 9 and 15 digits.' }
  );

const strongPasswordSchema = z
  .string()
  .min(8, 'Password must be at least 8 characters.')
  .max(128, 'Password must not exceed 128 characters.')
  .refine((val) => /[A-Za-z]/.test(val) && /[0-9]/.test(val), {
    message: 'Password must contain at least one letter and one number.',
  });

export const listUsersQuerySchema = z
  .object({
    role: z.enum(['civilian', 'officer', 'admin']).optional(),
    status: z
      .enum([
        'pending_verification',
        'pending_activation',
        'active',
        'suspended',
        'deactivated',
      ])
      .optional(),
    search: z.string().trim().max(120).optional(),
    page: z.coerce.number().int().min(1).default(1),
    limit: z.coerce.number().int().min(1).max(100).default(20),
  })
  .strict();

export const userIdParamsSchema = z
  .object({
    id: z.coerce.number().int().positive(),
  })
  .strict();

export const createUserBodySchema = z
  .object({
    full_name: z.string().trim().min(2, 'Full name must be at least 2 characters.').max(120),
    email: normalizedEmail,
    phone: phoneSchema,
    role: z.enum(['civilian', 'officer', 'admin']),
    password: strongPasswordSchema,
  })
  .strict();

export const updateUserBodySchema = z
  .object({
    full_name: z.string().trim().min(2, 'Full name must be at least 2 characters.').max(120).optional(),
    phone: phoneSchema.optional(),
    role: z.enum(['civilian', 'officer', 'admin']).optional(),
  })
  .strict()
  .refine(
    (data) =>
      data.full_name !== undefined ||
      data.phone !== undefined ||
      data.role !== undefined,
    { message: 'Provide at least one field to update (full_name, phone, or role).' }
  );

export const updateUserStatusBodySchema = z
  .object({
    status: z.enum(['active', 'suspended', 'deactivated']),
  })
  .strict();
