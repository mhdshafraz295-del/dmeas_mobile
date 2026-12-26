-- ============================================================================
-- DMEAS — Module 7 Verification Script (Read-Only)
-- Verifies database charset, table engines, columns/nullability, foreign keys,
-- indexes, CHECK constraints, required reference roles, and zero fake data.
-- ============================================================================

USE `dmeas`;

SELECT
  SCHEMA_NAME,
  DEFAULT_CHARACTER_SET_NAME,
  DEFAULT_COLLATION_NAME
FROM information_schema.SCHEMATA
WHERE SCHEMA_NAME = 'dmeas';

SELECT
  TABLE_NAME,
  ENGINE,
  TABLE_COLLATION
FROM information_schema.TABLES
WHERE TABLE_SCHEMA = 'dmeas'
ORDER BY TABLE_NAME;

SELECT
  TABLE_NAME,
  COLUMN_NAME,
  COLUMN_TYPE,
  IS_NULLABLE,
  COLUMN_DEFAULT,
  EXTRA
FROM information_schema.COLUMNS
WHERE TABLE_SCHEMA = 'dmeas'
ORDER BY TABLE_NAME, ORDINAL_POSITION;

SELECT
  TABLE_NAME,
  CONSTRAINT_NAME,
  COLUMN_NAME,
  REFERENCED_TABLE_NAME,
  REFERENCED_COLUMN_NAME
FROM information_schema.KEY_COLUMN_USAGE
WHERE TABLE_SCHEMA = 'dmeas'
  AND REFERENCED_TABLE_NAME IS NOT NULL
ORDER BY TABLE_NAME, CONSTRAINT_NAME;

SELECT
  rc.TABLE_NAME,
  rc.CONSTRAINT_NAME,
  rc.DELETE_RULE,
  rc.UPDATE_RULE
FROM information_schema.REFERENTIAL_CONSTRAINTS rc
WHERE rc.CONSTRAINT_SCHEMA = 'dmeas'
ORDER BY rc.TABLE_NAME, rc.CONSTRAINT_NAME;

SELECT
  TABLE_NAME,
  INDEX_NAME,
  NON_UNIQUE,
  GROUP_CONCAT(COLUMN_NAME ORDER BY SEQ_IN_INDEX SEPARATOR ', ') AS indexed_columns
FROM information_schema.STATISTICS
WHERE TABLE_SCHEMA = 'dmeas'
GROUP BY TABLE_NAME, INDEX_NAME, NON_UNIQUE
ORDER BY TABLE_NAME, INDEX_NAME;

SELECT
  CONSTRAINT_NAME,
  TABLE_NAME,
  CHECK_CLAUSE
FROM information_schema.CHECK_CONSTRAINTS
WHERE CONSTRAINT_SCHEMA = 'dmeas'
ORDER BY TABLE_NAME, CONSTRAINT_NAME;

SELECT id, name, created_at FROM `roles` ORDER BY id;

SELECT 'roles' AS table_name, COUNT(*) AS row_count FROM `roles`
UNION ALL SELECT 'users', COUNT(*) FROM `users`
UNION ALL SELECT 'officer_applications', COUNT(*) FROM `officer_applications`
UNION ALL SELECT 'officer_application_documents', COUNT(*) FROM `officer_application_documents`
UNION ALL SELECT 'officer_application_verification_tokens', COUNT(*) FROM `officer_application_verification_tokens`
UNION ALL SELECT 'account_activation_tokens', COUNT(*) FROM `account_activation_tokens`
UNION ALL SELECT 'password_reset_tokens', COUNT(*) FROM `password_reset_tokens`
UNION ALL SELECT 'auth_sessions', COUNT(*) FROM `auth_sessions`
UNION ALL SELECT 'audit_logs', COUNT(*) FROM `audit_logs`;
