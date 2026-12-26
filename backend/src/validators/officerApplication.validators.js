import { z } from 'zod';

export const SRI_LANKA_DISTRICTS = Object.freeze([
  'Ampara',
  'Anuradhapura',
  'Badulla',
  'Batticaloa',
  'Colombo',
  'Galle',
  'Gampaha',
  'Hambantota',
  'Jaffna',
  'Kalutara',
  'Kandy',
  'Kegalle',
  'Kilinochchi',
  'Kurunegala',
  'Mannar',
  'Matale',
  'Matara',
  'Monaragala',
  'Mullaitivu',
  'Nuwara Eliya',
  'Polonnaruwa',
  'Puttalam',
  'Ratnapura',
  'Trincomalee',
  'Vavuniya',
]);

const districtSet = new Set(SRI_LANKA_DISTRICTS);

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

const tokenSchema = z.string().trim().min(32).max(256);

const strongPasswordSchema = z
  .string()
  .min(8, 'Password must be at least 8 characters.')
  .max(128, 'Password must not exceed 128 characters.')
  .refine((val) => /[A-Za-z]/.test(val) && /[0-9]/.test(val), {
    message: 'Password must contain at least one letter and one number.',
  });

export const createOfficerApplicationBodySchema = z
  .object({
    fullName: z.string().trim().min(2).max(120),
    email: normalizedEmail,
    phone: phoneSchema,
    officerId: z.string().trim().min(3).max(64),
    department: z.string().trim().min(2).max(150),
    district: z
      .string()
      .trim()
      .refine((v) => districtSet.has(v), {
        message: 'Select a valid Sri Lankan district.',
      }),
  })
  .strict();

export const officerEmailTokenBodySchema = z
  .object({
    token: tokenSchema,
  })
  .strict();

export const officerEmailOnlyBodySchema = z
  .object({
    email: normalizedEmail,
  })
  .strict();

export const applicationIdParamsSchema = z
  .object({
    id: z.coerce.number().int().positive(),
  })
  .strict();

export const applicationDocumentParamsSchema = z
  .object({
    id: z.coerce.number().int().positive(),
    documentId: z.coerce.number().int().positive(),
  })
  .strict();

export const listOfficerApplicationsQuerySchema = z
  .object({
    status: z
      .enum([
        'pending_email_verification',
        'email_verified_draft',
        'pending_review',
        'approved',
        'rejected',
      ])
      .optional(),
    district: z.string().trim().max(80).optional(),
    search: z.string().trim().max(120).optional(),
    page: z.coerce.number().int().min(1).default(1),
    limit: z.coerce.number().int().min(1).max(100).default(20),
  })
  .strict();

export const reviewOfficerApplicationBodySchema = z
  .object({
    decision: z.enum(['approve', 'reject']),
    rejectionReason: z.string().trim().max(2000).optional(),
  })
  .strict()
  .superRefine((data, ctx) => {
    if (
      data.decision === 'reject' &&
      (!data.rejectionReason || data.rejectionReason.trim().length < 5)
    ) {
      ctx.addIssue({
        code: 'custom',
        path: ['rejectionReason'],
        message: 'Rejection reason (at least 5 characters) is required when rejecting.',
      });
    }
  });

export const activateOfficerBodySchema = z
  .object({
    token: tokenSchema,
    newPassword: strongPasswordSchema,
  })
  .strict();
