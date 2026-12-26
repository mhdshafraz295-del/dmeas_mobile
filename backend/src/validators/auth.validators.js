import { z } from 'zod';

const normalizedEmail = z
  .string()
  .trim()
  .min(3, 'Email address is required.')
  .max(255, 'Email address is too long.')
  .email('Enter a valid email address.')
  .transform((value) => value.toLowerCase());

const fullNameSchema = z
  .string()
  .trim()
  .min(2, 'Full name must be at least 2 characters.')
  .max(120, 'Full name must not exceed 120 characters.');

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

const tokenSchema = z
  .string()
  .trim()
  .min(32, 'Invalid token format.')
  .max(256, 'Invalid token format.');

export const registerBodySchema = z
  .object({
    fullName: fullNameSchema,
    email: normalizedEmail,
    phone: phoneSchema,
    password: strongPasswordSchema,
  })
  .strict();

export const verifyEmailBodySchema = z
  .object({
    token: tokenSchema,
  })
  .strict();

export const resendVerificationBodySchema = z
  .object({
    email: normalizedEmail,
  })
  .strict();

export const loginBodySchema = z
  .object({
    email: normalizedEmail,
    password: z.string().min(1, 'Password is required.').max(128),
  })
  .strict();

export const forgotPasswordBodySchema = z
  .object({
    email: normalizedEmail,
  })
  .strict();

export const resetPasswordBodySchema = z
  .object({
    token: tokenSchema,
    newPassword: strongPasswordSchema,
  })
  .strict();

export const refreshBodySchema = z
  .object({
    refreshToken: tokenSchema.optional(),
  })
  .strict()
  .optional()
  .default({});

export const logoutBodySchema = z
  .object({
    refreshToken: tokenSchema.optional(),
  })
  .strict()
  .optional()
  .default({});

export const updateProfileBodySchema = z
  .object({
    fullName: fullNameSchema.optional(),
    phone: phoneSchema.optional(),
  })
  .strict()
  .refine((data) => data.fullName !== undefined || data.phone !== undefined, {
    message: 'Provide at least one allowed profile field (fullName or phone).',
  });

export const changePasswordBodySchema = z
  .object({
    currentPassword: z
      .string()
      .min(1, 'Current password is required.')
      .max(128),
    newPassword: strongPasswordSchema,
  })
  .strict();

export const updateAuthLocationBodySchema = z
  .object({
    latitude: z.coerce.number().min(-90).max(90),
    longitude: z.coerce.number().min(-180).max(180),
  })
  .strict();
