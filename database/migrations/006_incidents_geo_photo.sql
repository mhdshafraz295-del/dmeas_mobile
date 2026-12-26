-- DMEAS Step 1: Geo-location, Photo Upload, SOS, and 2-Way Live Tracking Migration
-- Safe idempotent ALTER statements for MariaDB 10.4+ (InnoDB + utf8mb4, UTC).

ALTER TABLE incidents
  MODIFY COLUMN disaster_type ENUM(
    'flood', 'landslide', 'cyclone', 'tsunami', 'drought', 'fire',
    'medical', 'accident', 'other'
  ) NOT NULL,
  ADD COLUMN IF NOT EXISTS target_service ENUM('ambulance', 'fire', 'police', 'dmc') NOT NULL DEFAULT 'dmc' AFTER disaster_type,
  ADD COLUMN IF NOT EXISTS is_sos TINYINT(1) NOT NULL DEFAULT 0 AFTER severity,
  ADD COLUMN IF NOT EXISTS photo_url VARCHAR(255) NULL DEFAULT NULL AFTER description,
  ADD COLUMN IF NOT EXISTS latitude DECIMAL(10,7) NULL DEFAULT NULL AFTER photo_url,
  ADD COLUMN IF NOT EXISTS longitude DECIMAL(10,7) NULL DEFAULT NULL AFTER latitude,
  ADD COLUMN IF NOT EXISTS live_tracking_active TINYINT(1) NOT NULL DEFAULT 0 AFTER longitude,
  ADD COLUMN IF NOT EXISTS reporter_location_updated_at DATETIME NULL DEFAULT NULL AFTER live_tracking_active,
  ADD COLUMN IF NOT EXISTS help_radius_km DECIMAL(4,2) NOT NULL DEFAULT 1.00 AFTER reporter_location_updated_at,
  ADD COLUMN IF NOT EXISTS route_alert_radius_km DECIMAL(4,2) NOT NULL DEFAULT 5.00 AFTER help_radius_km,
  ADD COLUMN IF NOT EXISTS road_blocked TINYINT(1) NOT NULL DEFAULT 0 AFTER route_alert_radius_km,
  ADD COLUMN IF NOT EXISTS suggested_route_note TEXT NULL DEFAULT NULL AFTER road_blocked,
  ADD COLUMN IF NOT EXISTS responder_lat DECIMAL(10,7) NULL DEFAULT NULL AFTER suggested_route_note,
  ADD COLUMN IF NOT EXISTS responder_lng DECIMAL(10,7) NULL DEFAULT NULL AFTER responder_lat,
  ADD COLUMN IF NOT EXISTS responder_updated_at DATETIME NULL DEFAULT NULL AFTER responder_lng;

ALTER TABLE users
  ADD COLUMN IF NOT EXISTS last_latitude DECIMAL(10,7) NULL DEFAULT NULL AFTER phone,
  ADD COLUMN IF NOT EXISTS last_longitude DECIMAL(10,7) NULL DEFAULT NULL AFTER last_latitude,
  ADD COLUMN IF NOT EXISTS last_location_at DATETIME NULL DEFAULT NULL AFTER last_longitude;
