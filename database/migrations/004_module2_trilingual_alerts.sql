-- ============================================================================
-- DMEAS — Module 2: Optional Tri-Lingual Emergency Alert Fields (SI / TA)
-- Migration: 004_module2_trilingual_alerts.sql
-- Safe, additive, idempotent migration (no destructive DDL, zero fake data).
-- ============================================================================

SET time_zone = '+00:00';

ALTER TABLE emergency_alerts
  ADD COLUMN IF NOT EXISTS title_si VARCHAR(160) NULL DEFAULT NULL AFTER title,
  ADD COLUMN IF NOT EXISTS title_ta VARCHAR(160) NULL DEFAULT NULL AFTER title_si,
  ADD COLUMN IF NOT EXISTS message_si TEXT NULL DEFAULT NULL AFTER message,
  ADD COLUMN IF NOT EXISTS message_ta TEXT NULL DEFAULT NULL AFTER message_si;
