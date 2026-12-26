-- DMEAS Civilian Incident Reporting Table
-- InnoDB + utf8mb4, UTC timestamps, foreign keys to users.

CREATE TABLE IF NOT EXISTS incidents (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  reporter_user_id BIGINT UNSIGNED NOT NULL,
  disaster_type ENUM('flood', 'landslide', 'cyclone', 'tsunami', 'drought', 'fire', 'other') NOT NULL,
  severity ENUM('low', 'moderate', 'high', 'critical') NOT NULL,
  district VARCHAR(80) NOT NULL,
  location_text VARCHAR(200) NOT NULL,
  description TEXT NOT NULL,
  status ENUM('pending', 'verified', 'dispatched', 'resolved', 'rejected') NOT NULL DEFAULT 'pending',
  reviewed_by BIGINT UNSIGNED NULL DEFAULT NULL,
  reviewed_at TIMESTAMP NULL DEFAULT NULL,
  review_notes VARCHAR(500) NULL DEFAULT NULL,
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_incidents_reporter (reporter_user_id),
  KEY idx_incidents_status_created (status, created_at),
  KEY idx_incidents_district (district),
  CONSTRAINT fk_incidents_reporter
    FOREIGN KEY (reporter_user_id) REFERENCES users (id)
    ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_incidents_reviewer
    FOREIGN KEY (reviewed_by) REFERENCES users (id)
    ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
