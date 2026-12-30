-- Module 3: Authority Coordination and Dispatch
-- Additive only. Existing incident, user, and audit data is preserved.

CREATE TABLE IF NOT EXISTS authorities (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  name VARCHAR(160) NOT NULL,
  authority_type ENUM('dmc','police','fire_rescue','hospital_ambulance','local_government') NOT NULL,
  district VARCHAR(80) NOT NULL,
  contact_name VARCHAR(160) NULL,
  contact_email VARCHAR(254) NULL,
  contact_phone VARCHAR(32) NULL,
  categories JSON NOT NULL,
  is_active TINYINT(1) NOT NULL DEFAULT 1,
  created_by BIGINT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_authority_type_district_name (authority_type, district, name),
  KEY idx_authorities_route (district, authority_type, is_active),
  CONSTRAINT fk_authorities_created_by FOREIGN KEY (created_by) REFERENCES users (id)
    ON DELETE SET NULL ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS response_teams (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  authority_id BIGINT UNSIGNED NOT NULL,
  name VARCHAR(160) NOT NULL,
  team_type VARCHAR(80) NOT NULL,
  personnel VARCHAR(1000) NULL,
  vehicle VARCHAR(160) NULL,
  availability ENUM('available','busy','unavailable') NOT NULL DEFAULT 'available',
  is_active TINYINT(1) NOT NULL DEFAULT 1,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_response_team_authority_name (authority_id, name),
  KEY idx_response_teams_available (authority_id, availability, is_active),
  CONSTRAINT fk_response_teams_authority FOREIGN KEY (authority_id) REFERENCES authorities (id)
    ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS incident_authority_notifications (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  incident_id BIGINT UNSIGNED NOT NULL,
  authority_id BIGINT UNSIGNED NOT NULL,
  notification_kind ENUM('routed','forwarded','escalated') NOT NULL,
  delivery_status ENUM('queued','sent','failed','acknowledged','declined') NOT NULL DEFAULT 'queued',
  delivery_error VARCHAR(500) NULL,
  notified_by BIGINT UNSIGNED NULL,
  response_by BIGINT UNSIGNED NULL,
  response_reason VARCHAR(500) NULL,
  notified_at DATETIME NULL,
  responded_at DATETIME NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_incident_authority_notification (incident_id, authority_id, notification_kind),
  KEY idx_authority_notifications_incident (incident_id, created_at),
  KEY idx_authority_notifications_pending (delivery_status, notified_at),
  CONSTRAINT fk_authority_notifications_incident FOREIGN KEY (incident_id) REFERENCES incidents (id)
    ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_authority_notifications_authority FOREIGN KEY (authority_id) REFERENCES authorities (id)
    ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_authority_notifications_actor FOREIGN KEY (notified_by) REFERENCES users (id)
    ON DELETE SET NULL ON UPDATE CASCADE,
  CONSTRAINT fk_authority_notifications_responder FOREIGN KEY (response_by) REFERENCES users (id)
    ON DELETE SET NULL ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS incident_team_assignments (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  incident_id BIGINT UNSIGNED NOT NULL,
  team_id BIGINT UNSIGNED NOT NULL,
  assigned_by BIGINT UNSIGNED NOT NULL,
  responsible_officer_id BIGINT UNSIGNED NOT NULL,
  assignment_status ENUM('assigned','dispatched','arrived','completed','cancelled') NOT NULL DEFAULT 'assigned',
  assigned_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  dispatched_at DATETIME NULL,
  arrived_at DATETIME NULL,
  completed_at DATETIME NULL,
  notes VARCHAR(500) NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_team_assignments_incident (incident_id, created_at),
  KEY idx_team_assignments_team_active (team_id, assignment_status),
  CONSTRAINT fk_team_assignments_incident FOREIGN KEY (incident_id) REFERENCES incidents (id)
    ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_team_assignments_team FOREIGN KEY (team_id) REFERENCES response_teams (id)
    ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_team_assignments_assigned_by FOREIGN KEY (assigned_by) REFERENCES users (id)
    ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_team_assignments_responsible FOREIGN KEY (responsible_officer_id) REFERENCES users (id)
    ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS incident_escalations (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  incident_id BIGINT UNSIGNED NOT NULL,
  authority_id BIGINT UNSIGNED NULL,
  escalation_reason VARCHAR(500) NOT NULL,
  escalation_status ENUM('open','acknowledged','closed') NOT NULL DEFAULT 'open',
  escalated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  escalated_by BIGINT UNSIGNED NULL,
  acknowledged_by BIGINT UNSIGNED NULL,
  acknowledged_at DATETIME NULL,
  open_incident_id BIGINT UNSIGNED GENERATED ALWAYS AS
    (CASE WHEN escalation_status = 'open' THEN incident_id ELSE NULL END) STORED,
  PRIMARY KEY (id),
  UNIQUE KEY uq_incident_open_escalation (open_incident_id),
  KEY idx_incident_escalations_history (incident_id, escalated_at),
  CONSTRAINT fk_incident_escalations_incident FOREIGN KEY (incident_id) REFERENCES incidents (id)
    ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_incident_escalations_authority FOREIGN KEY (authority_id) REFERENCES authorities (id)
    ON DELETE SET NULL ON UPDATE CASCADE,
  CONSTRAINT fk_incident_escalations_actor FOREIGN KEY (escalated_by) REFERENCES users (id)
    ON DELETE SET NULL ON UPDATE CASCADE,
  CONSTRAINT fk_incident_escalations_ack_actor FOREIGN KEY (acknowledged_by) REFERENCES users (id)
    ON DELETE SET NULL ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
