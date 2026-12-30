import fs from 'node:fs';
import path from 'node:path';
import dotenv from 'dotenv';
import { z } from 'zod';

const DEFAULT_EXTERNAL_ENV_PATH = 'C:\\xampp\\dmeas-secrets\\backend.env';

/**
 * Loads environment variables from an external file outside Apache's htdocs
 * document root (never commits or relies on secrets inside the repository).
 */
export function loadEnvFile(customPath) {
  const configuredPath = customPath || process.env.DMEAS_ENV_FILE?.trim();
  const targetPath = configuredPath || DEFAULT_EXTERNAL_ENV_PATH;

  if (fs.existsSync(targetPath)) {
    dotenv.config({ path: path.resolve(targetPath), override: false, quiet: true });
  }
}

const optionalTrimmedString = z
  .string()
  .optional()
  .transform((value) => {
    const trimmed = value?.trim();
    return trimmed && trimmed.length > 0 ? trimmed : undefined;
  });

const envSchema = z.object({
  NODE_ENV: z.enum(['development', 'test', 'production']).default('development'),
  HOST: z.string().trim().min(1).default('127.0.0.1'),
  PORT: z.coerce.number().int().min(1).max(65535).default(5000),
  DB_HOST: z.string().trim().min(1),
  DB_PORT: z.coerce.number().int().min(1).max(65535).default(3306),
  DB_NAME: z.string().trim().min(1),
  DB_USER: z
    .string()
    .trim()
    .min(1)
    .refine((value) => value.toLowerCase() !== 'root', {
      message: 'DB_USER must be a dedicated least-privilege account, never root.',
    }),
  DB_PASSWORD: z.string().min(1),
  ALLOWED_ORIGINS: z
    .string()
    .trim()
    .min(1)
    .transform((raw) =>
      raw
        .split(',')
        .map((origin) => origin.trim())
        .filter(Boolean)
    )
    .refine((origins) => origins.length > 0 && !origins.includes('*'), {
      message: 'ALLOWED_ORIGINS must contain explicit origins and must not use wildcard "*".',
    }),

  // JWT & Token Security
  JWT_ACCESS_SECRET: z
    .string()
    .min(32, 'JWT_ACCESS_SECRET must be at least 32 characters long.'),
  JWT_ISSUER: z.string().trim().min(1).default('dmeas-api'),
  JWT_ACCESS_TTL_SECONDS: z.coerce.number().int().min(60).max(3600).default(900),
  REFRESH_TOKEN_TTL_DAYS: z.coerce.number().int().min(1).max(30).default(7),
  EMAIL_TOKEN_TTL_MINUTES: z.coerce.number().int().min(5).max(1440).default(60),
  RESET_TOKEN_TTL_MINUTES: z.coerce.number().int().min(5).max(180).default(30),

  // Trusted public application URL for email verification & password reset links
  APP_PUBLIC_BASE_URL: z
    .string()
    .trim()
    .url('APP_PUBLIC_BASE_URL must be a valid URL.')
    .transform((url) => url.replace(/\/+$/, ''))
    .default('http://127.0.0.1:8088'),

  // Private officer proof document storage (outside htdocs & Git)
  OFFICER_DOCUMENTS_DIR: z
    .string()
    .trim()
    .min(1)
    .default('C:\\xampp\\dmeas-private\\officer-documents'),
  OFFICER_DOCUMENT_MAX_BYTES: z.coerce
    .number()
    .int()
    .min(1024)
    .max(20 * 1024 * 1024)
    .default(5 * 1024 * 1024),
  OFFICER_MAX_DOCUMENTS_PER_APP: z.coerce.number().int().min(1).max(10).default(3),
  OFFICER_ACTIVATION_TTL_HOURS: z.coerce.number().int().min(1).max(168).default(24),
  MODULE3_ESCALATION_MINUTES: z.coerce.number().int().min(1).max(1440).default(10),

  // Optional real SMTP provider configuration (honest 503 if unconfigured)
  SMTP_HOST: optionalTrimmedString,
  SMTP_PORT: z.coerce.number().int().min(1).max(65535).optional(),
  SMTP_SECURE: z
    .string()
    .optional()
    .transform((v) => v?.trim().toLowerCase() === 'true'),
  SMTP_USER: optionalTrimmedString,
  SMTP_PASS: optionalTrimmedString,
  SMTP_FROM: optionalTrimmedString,
});

export function getEnv(source = process.env, { envFilePath } = {}) {
  loadEnvFile(envFilePath);
  const parsed = envSchema.safeParse(source);
  if (!parsed.success) {
    const details = parsed.error.issues
      .map((issue) => `${issue.path.join('.') || 'env'}: ${issue.message}`)
      .join('; ');
    throw new Error(`Invalid backend environment configuration: ${details}`);
  }
  return Object.freeze(parsed.data);
}
