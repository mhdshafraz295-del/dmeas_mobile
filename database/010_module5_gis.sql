-- Module 5: GIS zones, safe places, and consent-based location history.
-- Additive migration. Existing incident, user, and dispatch records are preserved.

CREATE TABLE IF NOT EXISTS gis_zones (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  name VARCHAR(160) NOT NULL,
  zone_type ENUM('emergency','restricted') NOT NULL,
  shape_type ENUM('circle','polygon') NOT NULL,
  district VARCHAR(80) NOT NULL,
  center_latitude DECIMAL(10,7) NULL,
  center_longitude DECIMAL(10,7) NULL,
  radius_meters DECIMAL(10,2) NULL,
  polygon_coordinates JSON NULL,
  description VARCHAR(1000) NULL,
  is_active TINYINT(1) NOT NULL DEFAULT 1,
  created_by BIGINT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_gis_zones_active_district (is_active, district, zone_type),
  CONSTRAINT fk_gis_zones_created_by FOREIGN KEY (created_by) REFERENCES users (id)
    ON DELETE SET NULL ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS gis_places (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  name VARCHAR(160) NOT NULL,
  place_type ENUM('shelter','hospital','safe_point','affected_area') NOT NULL,
  district VARCHAR(80) NOT NULL,
  latitude DECIMAL(10,7) NOT NULL,
  longitude DECIMAL(10,7) NOT NULL,
  address VARCHAR(300) NULL,
  contact_name VARCHAR(160) NULL,
  contact_phone VARCHAR(32) NULL,
  contact_email VARCHAR(254) NULL,
  notes VARCHAR(1000) NULL,
  is_active TINYINT(1) NOT NULL DEFAULT 1,
  created_by BIGINT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_gis_places_active_type (is_active, place_type, district),
  CONSTRAINT fk_gis_places_created_by FOREIGN KEY (created_by) REFERENCES users (id)
    ON DELETE SET NULL ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS gis_location_updates (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NOT NULL,
  response_team_id BIGINT UNSIGNED NULL,
  latitude DECIMAL(10,7) NOT NULL,
  longitude DECIMAL(10,7) NOT NULL,
  sharing_active TINYINT(1) NOT NULL DEFAULT 1,
  recorded_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_gis_location_user_time (user_id, recorded_at),
  KEY idx_gis_location_team_time (response_team_id, recorded_at),
  KEY idx_gis_location_latest (sharing_active, recorded_at),
  CONSTRAINT fk_gis_location_user FOREIGN KEY (user_id) REFERENCES users (id)
    ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_gis_location_team FOREIGN KEY (response_team_id) REFERENCES response_teams (id)
    ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS gis_zone_events (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  zone_id BIGINT UNSIGNED NOT NULL,
  user_id BIGINT UNSIGNED NOT NULL,
  response_team_id BIGINT UNSIGNED NULL,
  event_type ENUM('entered','exited') NOT NULL,
  latitude DECIMAL(10,7) NOT NULL,
  longitude DECIMAL(10,7) NOT NULL,
  occurred_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_gis_zone_events_history (zone_id, occurred_at),
  KEY idx_gis_zone_events_actor (user_id, occurred_at),
  CONSTRAINT fk_gis_zone_events_zone FOREIGN KEY (zone_id) REFERENCES gis_zones (id)
    ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_gis_zone_events_user FOREIGN KEY (user_id) REFERENCES users (id)
    ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_gis_zone_events_team FOREIGN KEY (response_team_id) REFERENCES response_teams (id)
    ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
