-- DMEAS Migration 007: Geo-Scoped Emergency Alerts (600m Nearby Help & Verified Danger Zones)
-- Safe to run on MariaDB 10.4+ / MySQL 8+

ALTER TABLE emergency_alerts
  ADD COLUMN IF NOT EXISTS alert_scope ENUM('district', 'nearby_help') NOT NULL DEFAULT 'district' AFTER status,
  ADD COLUMN IF NOT EXISTS latitude DECIMAL(10,7) NULL DEFAULT NULL AFTER alert_scope,
  ADD COLUMN IF NOT EXISTS longitude DECIMAL(10,7) NULL DEFAULT NULL AFTER latitude,
  ADD COLUMN IF NOT EXISTS radius_km DECIMAL(4,2) NULL DEFAULT NULL AFTER longitude,
  ADD COLUMN IF NOT EXISTS source_incident_id BIGINT UNSIGNED NULL DEFAULT NULL AFTER radius_km;

CREATE INDEX IF NOT EXISTS idx_emergency_alerts_scope_status
  ON emergency_alerts (alert_scope, status);

CREATE INDEX IF NOT EXISTS idx_emergency_alerts_source_incident
  ON emergency_alerts (source_incident_id);
