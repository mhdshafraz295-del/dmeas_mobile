-- ============================================================================
-- DMEAS — Disaster Management and Emergency Alert System
-- Module 7: User and Security Management
-- Migration: 001_module7_schema.sql
--
-- Notes:
-- - Non-destructive: uses CREATE DATABASE IF NOT EXISTS and CREATE TABLE IF NOT EXISTS.
-- - Engine: InnoDB | Charset: utf8mb4 | Collation: utf8mb4_unicode_ci
-- - Timestamp convention: UTC DATETIME across all tables. Backend connections
--   must set session time_zone = '+00:00' and use UTC_TIMESTAMP().
-- - Compatible with local XAMPP MariaDB 10.4.32 and MySQL 8.0+.
--   MariaDB 10.4 is suitable ONLY for local development; deploy on a supported
--   LTS database release (e.g., MySQL 8.0/8.4 LTS or MariaDB 10.11/11.4 LTS).
-- ============================================================================

SET time_zone = '+00:00';
SET sql_mode = 'STRICT_TRANS_TABLES,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION';

CREATE DATABASE IF NOT EXISTS `dmeas`
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_unicode_ci;

USE `dmeas`;

-- ----------------------------------------------------------------------------
-- 1. roles
-- Authoritative system roles (civilian, officer, admin).
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `roles` (
  `id` TINYINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `name` VARCHAR(32) NOT NULL,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uq_roles_name` (`name`),
  CONSTRAINT `chk_roles_allowed_names`
    CHECK (`name` IN ('civilian', 'officer', 'admin'))
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_unicode_ci;

-- ----------------------------------------------------------------------------
-- 2. users
-- Core user accounts.
-- Security invariants enforced at DB layer:
-- - password_hash may be NULL ONLY while account_status = 'pending_activation'.
-- - Active accounts MUST have both password_hash and email_verified_at.
-- - Email is strictly unique; an existing civilian account is never silently
--   promoted to officer if an officer application uses the same email.
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `users` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `role_id` TINYINT UNSIGNED NOT NULL,
  `full_name` VARCHAR(120) NOT NULL,
  `email` VARCHAR(255) NOT NULL,
  `phone` VARCHAR(25) NOT NULL,
  `password_hash` VARCHAR(255) NULL,
  `account_status` VARCHAR(32) NOT NULL DEFAULT 'pending_verification',
  `email_verified_at` DATETIME NULL,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uq_users_email` (`email`),
  KEY `idx_users_role_status` (`role_id`, `account_status`),
  CONSTRAINT `fk_users_role_id`
    FOREIGN KEY (`role_id`) REFERENCES `roles` (`id`)
    ON DELETE RESTRICT
    ON UPDATE CASCADE,
  CONSTRAINT `chk_users_account_status`
    CHECK (`account_status` IN (
      'pending_verification',
      'pending_activation',
      'active',
      'suspended',
      'deactivated'
    )),
  CONSTRAINT `chk_users_password_null_only_pending_activation`
    CHECK (`password_hash` IS NOT NULL OR `account_status` = 'pending_activation'),
  CONSTRAINT `chk_users_active_requires_password_and_verified_email`
    CHECK (
      `account_status` <> 'active'
      OR (`password_hash` IS NOT NULL AND `email_verified_at` IS NOT NULL)
    ),
  CONSTRAINT `chk_users_password_non_empty`
    CHECK (`password_hash` IS NULL OR CHAR_LENGTH(TRIM(`password_hash`)) > 0)
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_unicode_ci;

-- ----------------------------------------------------------------------------
-- 3. officer_applications
-- Emergency officer onboarding workflow with full history preservation.
-- States:
-- - pending_email_verification : initial application before email confirmation
-- - email_verified_draft       : email verified; applicant uploading proof docs
-- - pending_review             : email verified + required docs + final submit
-- - approved                   : admin approved & linked to pending_activation user
-- - rejected                   : admin rejected with reason; applicant may reapply
--
-- Uniqueness:
-- - active_application_email (STORED generated column + UNIQUE index) blocks
--   duplicate in-progress applications for the same email while allowing
--   historical rejected rows and reapplications via previous_application_id.
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `officer_applications` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `full_name` VARCHAR(120) NOT NULL,
  `email` VARCHAR(255) NOT NULL,
  `phone` VARCHAR(25) NOT NULL,
  `officer_id` VARCHAR(64) NOT NULL,
  `department` VARCHAR(150) NOT NULL,
  `district` VARCHAR(80) NOT NULL,
  `email_verified_at` DATETIME NULL,
  `application_status` VARCHAR(32) NOT NULL DEFAULT 'pending_email_verification',
  `reviewed_by` BIGINT UNSIGNED NULL,
  `reviewed_at` DATETIME NULL,
  `rejection_reason` TEXT NULL,
  `approved_user_id` BIGINT UNSIGNED NULL,
  `previous_application_id` BIGINT UNSIGNED NULL,
  `active_application_email` VARCHAR(255)
    GENERATED ALWAYS AS (
      CASE
        WHEN `application_status` IN (
          'pending_email_verification',
          'email_verified_draft',
          'pending_review'
        )
        THEN LOWER(TRIM(`email`))
        ELSE NULL
      END
    ) STORED,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uq_officer_apps_approved_user` (`approved_user_id`),
  UNIQUE KEY `uq_officer_apps_one_pending_per_email` (`active_application_email`),
  KEY `idx_officer_apps_email_status` (`email`, `application_status`),
  KEY `idx_officer_apps_status_created` (`application_status`, `created_at`),
  KEY `idx_officer_apps_officer_id` (`officer_id`),
  KEY `idx_officer_apps_district` (`district`),
  KEY `idx_officer_apps_reviewed_by` (`reviewed_by`),
  KEY `idx_officer_apps_previous_app` (`previous_application_id`),
  CONSTRAINT `fk_officer_apps_reviewed_by`
    FOREIGN KEY (`reviewed_by`) REFERENCES `users` (`id`)
    ON DELETE RESTRICT
    ON UPDATE CASCADE,
  CONSTRAINT `fk_officer_apps_approved_user_id`
    FOREIGN KEY (`approved_user_id`) REFERENCES `users` (`id`)
    ON DELETE RESTRICT
    ON UPDATE CASCADE,
  CONSTRAINT `fk_officer_apps_previous_application_id`
    FOREIGN KEY (`previous_application_id`) REFERENCES `officer_applications` (`id`)
    ON DELETE RESTRICT
    ON UPDATE CASCADE,
  CONSTRAINT `chk_officer_apps_status`
    CHECK (`application_status` IN (
      'pending_email_verification',
      'email_verified_draft',
      'pending_review',
      'approved',
      'rejected'
    )),
  CONSTRAINT `chk_officer_apps_email_verified_required`
    CHECK (
      `application_status` IN ('pending_email_verification', 'rejected')
      OR `email_verified_at` IS NOT NULL
    ),
  CONSTRAINT `chk_officer_apps_approved_fields`
    CHECK (
      `application_status` <> 'approved'
      OR (
        `email_verified_at` IS NOT NULL
        AND `reviewed_by` IS NOT NULL
        AND `reviewed_at` IS NOT NULL
        AND `approved_user_id` IS NOT NULL
      )
    ),
  CONSTRAINT `chk_officer_apps_rejected_fields`
    CHECK (
      `application_status` <> 'rejected'
      OR (
        `reviewed_by` IS NOT NULL
        AND `reviewed_at` IS NOT NULL
        AND `rejection_reason` IS NOT NULL
        AND CHAR_LENGTH(TRIM(`rejection_reason`)) > 0
      )
    )
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_unicode_ci;

-- ----------------------------------------------------------------------------
-- 4. officer_application_documents
-- Private storage references (never public URLs) for employment proof uploads.
-- Backend must verify officer_applications.email_verified_at IS NOT NULL before
-- inserting records here.
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `officer_application_documents` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `application_id` BIGINT UNSIGNED NOT NULL,
  `original_filename` VARCHAR(255) NOT NULL,
  `storage_key` VARCHAR(255) NOT NULL,
  `mime_type` VARCHAR(100) NOT NULL,
  `file_size` INT UNSIGNED NOT NULL,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uq_officer_docs_storage_key` (`storage_key`),
  KEY `idx_officer_docs_application_id` (`application_id`),
  CONSTRAINT `fk_officer_docs_application_id`
    FOREIGN KEY (`application_id`) REFERENCES `officer_applications` (`id`)
    ON DELETE RESTRICT
    ON UPDATE CASCADE,
  CONSTRAINT `chk_officer_docs_file_size_positive`
    CHECK (`file_size` > 0),
  CONSTRAINT `chk_officer_docs_allowed_mime_type`
    CHECK (`mime_type` IN ('application/pdf', 'image/jpeg', 'image/png'))
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_unicode_ci;

-- ----------------------------------------------------------------------------
-- 5. officer_application_verification_tokens
-- Single-use, expiring hashed tokens verifying officer applicant email BEFORE
-- employment proof document upload.
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `officer_application_verification_tokens` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `application_id` BIGINT UNSIGNED NOT NULL,
  `token_hash` CHAR(64) NOT NULL,
  `expires_at` DATETIME NOT NULL,
  `used_at` DATETIME NULL,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uq_officer_app_verify_token_hash` (`token_hash`),
  KEY `idx_officer_app_verify_app_expires` (`application_id`, `expires_at`),
  CONSTRAINT `fk_officer_app_verify_application_id`
    FOREIGN KEY (`application_id`) REFERENCES `officer_applications` (`id`)
    ON DELETE RESTRICT
    ON UPDATE CASCADE,
  CONSTRAINT `chk_officer_app_verify_expiry_after_creation`
    CHECK (`expires_at` > `created_at`)
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_unicode_ci;

-- ----------------------------------------------------------------------------
-- 6. account_activation_tokens
-- Single-use, expiring hashed tokens for civilian email verification and
-- approved officer account activation.
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `account_activation_tokens` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `user_id` BIGINT UNSIGNED NOT NULL,
  `token_hash` CHAR(64) NOT NULL,
  `purpose` VARCHAR(40) NOT NULL,
  `expires_at` DATETIME NOT NULL,
  `used_at` DATETIME NULL,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uq_account_activation_token_hash` (`token_hash`),
  KEY `idx_account_activation_user_purpose` (`user_id`, `purpose`, `expires_at`),
  CONSTRAINT `fk_account_activation_user_id`
    FOREIGN KEY (`user_id`) REFERENCES `users` (`id`)
    ON DELETE RESTRICT
    ON UPDATE CASCADE,
  CONSTRAINT `chk_account_activation_purpose`
    CHECK (`purpose` IN (
      'civilian_email_verification',
      'officer_account_activation'
    )),
  CONSTRAINT `chk_account_activation_expiry_after_creation`
    CHECK (`expires_at` > `created_at`)
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_unicode_ci;

-- ----------------------------------------------------------------------------
-- 7. password_reset_tokens
-- Single-use, expiring hashed tokens for password recovery.
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `password_reset_tokens` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `user_id` BIGINT UNSIGNED NOT NULL,
  `token_hash` CHAR(64) NOT NULL,
  `expires_at` DATETIME NOT NULL,
  `used_at` DATETIME NULL,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uq_password_reset_token_hash` (`token_hash`),
  KEY `idx_password_reset_user_expires` (`user_id`, `expires_at`),
  CONSTRAINT `fk_password_reset_user_id`
    FOREIGN KEY (`user_id`) REFERENCES `users` (`id`)
    ON DELETE RESTRICT
    ON UPDATE CASCADE,
  CONSTRAINT `chk_password_reset_expiry_after_creation`
    CHECK (`expires_at` > `created_at`)
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_unicode_ci;

-- ----------------------------------------------------------------------------
-- 8. auth_sessions
-- Hashed refresh token sessions supporting rotation and explicit revocation.
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `auth_sessions` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `user_id` BIGINT UNSIGNED NOT NULL,
  `refresh_token_hash` CHAR(64) NOT NULL,
  `expires_at` DATETIME NOT NULL,
  `revoked_at` DATETIME NULL,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uq_auth_sessions_refresh_token_hash` (`refresh_token_hash`),
  KEY `idx_auth_sessions_user_active` (`user_id`, `revoked_at`, `expires_at`),
  CONSTRAINT `fk_auth_sessions_user_id`
    FOREIGN KEY (`user_id`) REFERENCES `users` (`id`)
    ON DELETE RESTRICT
    ON UPDATE CASCADE,
  CONSTRAINT `chk_auth_sessions_expiry_after_creation`
    CHECK (`expires_at` > `created_at`)
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_unicode_ci;

-- ----------------------------------------------------------------------------
-- 9. audit_logs
-- Security & administrative audit trail. Never store passwords, raw tokens,
-- or secrets in any column of this table.
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `audit_logs` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `actor_user_id` BIGINT UNSIGNED NULL,
  `action` VARCHAR(100) NOT NULL,
  `resource_type` VARCHAR(64) NOT NULL,
  `resource_id` VARCHAR(64) NULL,
  `ip_address` VARCHAR(45) NULL,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  KEY `idx_audit_logs_actor_created` (`actor_user_id`, `created_at`),
  KEY `idx_audit_logs_resource` (`resource_type`, `resource_id`),
  KEY `idx_audit_logs_action_created` (`action`, `created_at`),
  CONSTRAINT `fk_audit_logs_actor_user_id`
    FOREIGN KEY (`actor_user_id`) REFERENCES `users` (`id`)
    ON DELETE RESTRICT
    ON UPDATE CASCADE
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_unicode_ci;
