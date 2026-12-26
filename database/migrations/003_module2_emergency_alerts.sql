-- ============================================================================
-- DMEAS — Module 2: Emergency Alerts Schema Migration
-- Migration: 003_module2_emergency_alerts.sql
-- Engine: InnoDB | Charset: utf8mb4_unicode_ci | Timestamps: UTC
-- Safe, additive, idempotent migration (no destructive DDL, zero fake data).
-- ============================================================================

SET time_zone = '+00:00';

CREATE TABLE IF NOT EXISTS emergency_alerts (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  title VARCHAR(160) NOT NULL,
  message TEXT NOT NULL,
  disaster_type ENUM(
    'flood',
    'landslide',
    'cyclone',
    'tsunami',
    'drought',
    'fire',
    'other'
  ) NOT NULL,
  severity ENUM('low', 'moderate', 'high', 'critical') NOT NULL,
  target_districts JSON NOT NULL,
  status ENUM('active', 'resolved', 'cancelled') NOT NULL DEFAULT 'active',
  created_by BIGINT UNSIGNED NOT NULL,
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  resolved_at TIMESTAMP NULL DEFAULT NULL,
  resolved_by BIGINT UNSIGNED NULL DEFAULT NULL,
  PRIMARY KEY (id),
  KEY idx_emergency_alerts_status (status),
  KEY idx_emergency_alerts_severity (severity),
  KEY idx_emergency_alerts_created_at (created_at),
  KEY idx_emergency_alerts_created_by (created_by),
  KEY idx_emergency_alerts_resolved_by (resolved_by),
  CONSTRAINT fk_emergency_alerts_created_by
    FOREIGN KEY (created_by) REFERENCES users (id)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_emergency_alerts_resolved_by
    FOREIGN KEY (resolved_by) REFERENCES users (id)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT chk_emergency_alerts_target_districts_valid
    CHECK (JSON_VALID(target_districts))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
