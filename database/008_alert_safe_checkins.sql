-- DMEAS Migration 008: Civilian "I'm Safe" Check-ins for Emergency Alerts
-- Safe to run on MariaDB 10.4+ / MySQL 8+

CREATE TABLE IF NOT EXISTS alert_safe_checkins (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  alert_id BIGINT UNSIGNED NOT NULL,
  user_id BIGINT UNSIGNED NOT NULL,
  checked_in_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_alert_safe_user (alert_id, user_id),
  KEY idx_alert_safe_alert_id (alert_id),
  KEY idx_alert_safe_user_id (user_id),
  CONSTRAINT fk_alert_safe_alert_id FOREIGN KEY (alert_id) REFERENCES emergency_alerts (id) ON DELETE CASCADE,
  CONSTRAINT fk_alert_safe_user_id FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
