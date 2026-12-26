# DMEAS Backend — Module 7 (Phases 3 & 4)

Node.js + Express.js REST API backend for the **Disaster Management and Emergency Alert System (DMEAS)**.

---

## Architecture

```text
backend/
  src/
    config/
      env.js                   # Zod-validated external env loader (JWT, DB, CORS, SMTP)
      database.js              # mysql2/promise pool enforcing UTC (+00:00)
    controllers/
      health.controller.js     # GET /api/health & GET /api/health/ready
      auth.controller.js       # 9 /api/auth/* endpoints (mobile JSON & admin HttpOnly+CSRF cookies)
      user.controller.js       # GET/PATCH /api/users/me
    routes/
      health.routes.js
      auth.routes.js
      user.routes.js
      index.js
    middleware/
      authenticate.js          # Strict JWT verification + live DB session/user/role check + RBAC
      csrf.js                  # Double-Submit Cookie + Origin CSRF protection for admin cookies
      errorHandler.js          # Safe centralized error & 404 handler (no stack/secret leaks)
      rateLimiter.js           # General API + auth-specific rate limiters
      validateRequest.js       # Reusable strict Zod request validator
    services/
      health.service.js
      email.service.js         # Real nodemailer SMTP transport (honest 503 if unconfigured)
      auth.service.js          # Registration, verification, login, rotation, reset, logout
      user.service.js          # Self-service profile read & restricted update
    repositories/
      health.repository.js
      auth.repository.js       # Parameterized SQL + transactional token/session operations
      audit.repository.js      # Append-only INSERT into audit_logs
    validators/
      auth.validators.js       # Strict Zod schemas normalizing & validating inputs
    utils/
      apiResponse.js           # Consistent JSON success/error envelope
      appError.js
      crypto.js                # Argon2id hashing, SHA-256 token hashing, domain-bound refresh hashing
      jwt.js                   # jose HS256 JWT signing & strict verification
    app.js
    server.js
  tests/
    health.test.js             # Live health/readiness, CORS, 404, malformed JSON
    auth.test.js               # Isolated dmeas_test end-to-end authentication & security suite
  .env.example
  .gitignore
  .htaccess                    # Denies direct Apache access under XAMPP htdocs
  package.json
  README.md
```

---

## Phase 4 API Contracts

All responses follow the standard envelope:
- **Success**: `{ "success": true, "message": "...", "data": ..., "timestamp": "<UTC ISO>" }`
- **Error**: `{ "success": false, "error": { "code": "...", "message": "..." }, "timestamp": "<UTC ISO>" }`

| Method | Path | Auth | Summary |
|---|---|---|---|
| `GET` | `/api/health` | Public | Backend liveness check |
| `GET` | `/api/health/ready` | Public | Live DB connectivity, UTC check, and 9-table schema check |
| `POST` | `/api/auth/register` | Public | Civilian-only registration (`fullName`, `email`, `phone`, `password`); Argon2id hash; `pending_verification`; sends real verification email; generic `202` response prevents email enumeration |
| `POST` | `/api/auth/verify-email` | Public | Single-use expiring token (`token`) activates civilian account |
| `POST` | `/api/auth/resend-verification` | Public | Invalidates prior unused tokens and sends a fresh verification email; generic `200` response |
| `POST` | `/api/auth/login` | Public | Common mobile login for active verified `civilian` & `officer` accounts; returns `{ accessToken, refreshToken, tokenType, expiresIn, user }` |
| `POST` | `/api/auth/admin/login` | Public | Separate admin login for active verified `admin` accounts; sets `HttpOnly; SameSite=Strict` refresh cookie + CSRF cookie; returns `{ accessToken, tokenType, expiresIn, csrfToken, user }` |
| `POST` | `/api/auth/forgot-password` | Public | Non-enumerating password reset request; sends single-use expiring reset link via real SMTP |
| `POST` | `/api/auth/reset-password` | Public | Consumes single-use reset token, updates Argon2id `password_hash`, and revokes **all** active sessions |
| `POST` | `/api/auth/refresh` | Refresh token / Admin Cookie + CSRF | Transactionally rotates client-bound refresh session; replay of revoked token revokes all user sessions |
| `POST` | `/api/auth/logout` | Optional Bearer + Refresh / Admin Cookie + CSRF | Revokes session and clears admin cookies if present |
| `GET` | `/api/users/me` | Bearer JWT | Returns current authenticated user's profile (re-verified against DB session & status) |
| `PATCH` | `/api/users/me` | Bearer JWT | Updates allowed fields only (`fullName`, `phone`); rejects `role`, `email`, `accountStatus`, etc. |

---

## Security & Environment Configuration

- **External Secrets**: Stored outside `htdocs` and Git at `C:\xampp\dmeas-secrets\backend.env` (override with `DMEAS_ENV_FILE`). Automated auth tests use `C:\xampp\dmeas-secrets\backend.test.env` targeting isolated `dmeas_test`.
- **Database Grants (`'dmeas_app'@'127.0.0.1'`)**: `SELECT` on `dmeas.*`, `INSERT, UPDATE` on `users`, `account_activation_tokens`, `password_reset_tokens`, `auth_sessions`, and `INSERT` only on `audit_logs`.
- **Client-Bound Sessions & CSRF**:
  - Refresh tokens are hashed with client-domain separation (`mobile:<token>` vs `admin:<token>`), preventing mobile/admin token confusion.
  - Admin refresh tokens use `HttpOnly; SameSite=Strict` cookies (never browser `localStorage`) protected by Double-Submit Cookie CSRF (`X-CSRF-Token`) and explicit `Origin` checks.
- **Real SMTP Delivery**: Configured via `SMTP_HOST`, `SMTP_PORT`, `SMTP_SECURE`, `SMTP_USER`, `SMTP_PASS`, `SMTP_FROM` in `C:\xampp\dmeas-secrets\backend.env`. Until real SMTP credentials are configured and tested, email-triggering endpoints honestly return HTTP `503 EMAIL_SERVICE_UNAVAILABLE`.

---

## Running & Testing

```powershell
cd C:\xampp\htdocs\DMEAS\backend

# Run full automated test suite (health + isolated dmeas_test auth suite)
npm test

# Run security audit
npm audit

# Start development server on http://127.0.0.1:5000
npm start
```
