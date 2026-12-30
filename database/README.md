# DMEAS Database — Module 7 (User and Security Management)

Database name: **`dmeas`**  
Storage engine: **`InnoDB`**  
Character set / collation: **`utf8mb4` / `utf8mb4_unicode_ci`**  
Timestamp convention: **UTC (`DATETIME` with session `time_zone = '+00:00'`)**

> **Deployment Compatibility Warning:**  
> The local XAMPP environment runs **MariaDB 10.4.32**, which is suitable **only for local development**. Before any staging or production deployment, migrate to a currently supported LTS database release (such as **MySQL 8.0 / 8.4 LTS** or **MariaDB 10.11 / 11.4 LTS**).

---

## Directory Structure

```text
database/
  migrations/
    001_module7_schema.sql      # Non-destructive schema & constraints (9 tables)
    002_required_roles.sql      # Reference seed for civilian, officer, admin only
    003_module2_emergency_alerts.sql
    004_module2_trilingual_alerts.sql
    005_incidents.sql
    006_incidents_geo_photo.sql
  007_alerts_geo_scope.sql
  008_alert_safe_checkins.sql
  009_module3_authority_dispatch.sql # Additive authority, notification, team, assignment, and escalation tables
  verification/
    verify_module7.sql          # Read-only verification queries
  README.md
```

---

## Entity-Relationship Diagram

```mermaid
erDiagram
    roles ||--o{ users : "assigns role"
    users ||--o{ officer_applications : "reviews (reviewed_by)"
    users |o--o| officer_applications : "provisioned as (approved_user_id)"
    officer_applications |o--o{ officer_applications : "reapplies from (previous_application_id)"
    officer_applications ||--o{ officer_application_documents : "stores proof refs"
    officer_applications ||--o{ officer_application_verification_tokens : "verifies applicant email"
    users ||--o{ account_activation_tokens : "verifies/activates account"
    users ||--o{ password_reset_tokens : "resets password"
    users ||--o{ auth_sessions : "manages refresh sessions"
    users |o--o{ audit_logs : "records actor events"
```

---

## Safe Migration Execution

Never hardcode database credentials in source code or scripts. Supply credentials via environment variables or interactive prompts (`-p`):

```powershell
# Apply schema migration
mysql -u <DB_USER> -p < database/migrations/001_module7_schema.sql

# Seed required system roles (civilian, officer, admin)
mysql -u <DB_USER> -p < database/migrations/002_required_roles.sql

# Run read-only verification
mysql -u <DB_USER> -p < database/verification/verify_module7.sql
```

### Module 3: Authority Coordination and Dispatch

After migrations `001` through `008` have been applied, apply the additive
Module 3 migration from the `database` directory:

```powershell
mysql -u <DB_USER> -p < database/009_module3_authority_dispatch.sql
```

This migration creates the authority directory, response teams, authority
notification history, incident team assignments, and escalation history. It
does not delete or rewrite existing incident or user records. Re-running it
does not recreate existing tables. No additional database migration is needed
for notification retries or escalation acknowledgement/closure; those actions
use the existing notification and escalation columns.

---

## Database-Enforced Security Invariants

1. **Password Hash & Activation Discipline (`users`)**:
   - `password_hash` may be `NULL` **only** while `account_status = 'pending_activation'`.
   - Active accounts (`account_status = 'active'`) **must** have both `password_hash IS NOT NULL` and `email_verified_at IS NOT NULL`.
   - `password_hash` can never be an empty/whitespace string.
2. **Officer Application Lifecycle (`officer_applications`)**:
   - Valid states: `pending_email_verification` → `email_verified_draft` → `pending_review` → `approved` | `rejected`.
   - `email_verified_draft`, `pending_review`, and `approved` all require `email_verified_at IS NOT NULL`.
   - `approved` requires `email_verified_at`, `reviewed_by`, `reviewed_at`, and `approved_user_id`.
   - `rejected` requires `reviewed_by`, `reviewed_at`, and non-empty `rejection_reason`.
   - Duplicate in-progress applications for the same email (`pending_email_verification`, `email_verified_draft`, `pending_review`) are prevented by the `STORED` generated column `active_application_email` + `UNIQUE` index, while rejected history is preserved and reapplications link via `previous_application_id`.
3. **Referential Integrity**:
   - All foreign keys use `ON DELETE RESTRICT ON UPDATE CASCADE` to prevent orphan records and preserve audit/review history.
4. **Hashed Secrets & Single-Use Expiring Tokens**:
   - All token tables store `CHAR(64)` SHA-256 hashes (unique), enforce `expires_at > created_at`, and track single-use consumption via `used_at` (or `revoked_at` for `auth_sessions`).
5. **Private Document References**:
   - `officer_application_documents.storage_key` stores private object/file keys (never public URLs), enforces `file_size > 0`, and restricts MIME types to `application/pdf`, `image/jpeg`, and `image/png`.

---

## Requirements Enforced by the Future Backend (Phase 3+)

The database schema provides structural guardrails, while the Node.js + Express backend **must** additionally enforce:

1. **UTC Connection Configuration**: Configure the MySQL connection pool to UTC (`timezone: 'Z'` / `SET time_zone = '+00:00'`) and write timestamps using `UTC_TIMESTAMP()`.
2. **Email Verification Before Document Upload**: Reject document uploads unless `officer_applications.application_status = 'email_verified_draft'` and `email_verified_at IS NOT NULL`. Transition to `pending_review` only after email verification, required employment proof upload, and explicit applicant submission.
3. **Transactional Officer Approval & No Silent Role Promotion**:
   - Lock the application row (`SELECT ... FOR UPDATE`), confirm `application_status = 'pending_review'` and `email_verified_at IS NOT NULL`, confirm `reviewed_by` holds the `admin` role, and verify whether `users.email` already exists.
   - **Conflict rule**: If an existing civilian account already uses the applicant's email, **do not** automatically promote that civilian account to `officer`. Abort the approval transaction and flag the conflict for authorized administrative resolution.
   - Otherwise, within the same transaction: insert the new `users` row (`role = officer`, `password_hash = NULL`, `account_status = 'pending_activation'`, `email_verified_at = application.email_verified_at`), update `officer_applications` to `approved` with `approved_user_id`, create a single-use `officer_account_activation` token, write an `audit_logs` record, and `COMMIT`.
4. **Administrator Provisioning**: No public registration endpoint may create an `admin` user; admin accounts must be provisioned through a controlled operational process.
5. **Token & Password Security**: Hash passwords with Argon2id or bcrypt (cost ≥ 12), generate cryptographically random tokens (≥ 256 bits), store only SHA-256 hashes, atomically consume single-use tokens (`WHERE used_at IS NULL AND expires_at > UTC_TIMESTAMP()`), and never log passwords, tokens, or secrets in `audit_logs`.
6. **Future Disaster Management Rule**: Compulsory administrator verification of disaster reports before officer dispatch (implemented in a future module).
