-- ============================================================================
-- DMEAS — Disaster Management and Emergency Alert System
-- Module 7: User and Security Management
-- Migration: 002_required_roles.sql
--
-- Purpose:
-- Seeds ONLY the three legitimate system reference roles required by DMEAS.
-- ZERO fake users, officers, administrators, applications, or demo credentials.
-- Idempotent: safe to re-run without overwriting existing records.
-- ============================================================================

SET time_zone = '+00:00';

USE `dmeas`;

INSERT IGNORE INTO `roles` (`name`) VALUES
  ('civilian'),
  ('officer'),
  ('admin');
