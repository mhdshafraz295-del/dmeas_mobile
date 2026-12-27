# DMEAS — Disaster Management & Emergency Alert System

A real-time emergency responder and civilian alert platform featuring strict district isolation, live GPS tracking, OSRM routing/navigation, automated 600m nearby help alerts, district-wide broadcast alerts, and **"I'm Safe"** check-ins.

## Key Features

### Civilian App
- **Real-Time Incident Reporting:** Submit emergency reports with live GPS coordinates.
- **600m Nearby Help Alerts:** Automated proximity alerts for nearby civilians when an incident is uploaded.
- **District-Wide Broadcast Alerts:** Instant urgent alerts upon officer verification.
- **"I'm Safe" Check-ins:** Idempotent one-tap safety confirmation (`POST /api/alerts/:id/safe`) synced with the Officer dashboard.
- **Safe Route Navigation:** Inland road-snapped safe destination pins with live OSRM route rendering.
- **One-Tap Emergency Call:** Direct dialer access (`tel:119`) for immediate emergency response.
- **Live Status Tracking:** PickMe-style 4-step progress stepper (`Pending` → `Verified` → `Dispatched` → `Resolved`).

### Officer Command App
- **Strict District Isolation:** Officers view and manage incidents exclusively within their assigned district.
- **Full Status Lifecycle:** Filter reports (`All`, `Pending`, `Verified`, `Dispatched`, `Resolved`) and transition incidents from verification to resolution.
- **Broadcast Control:** Toggle district-wide urgent alerts directly during incident verification.
- **Live Check-in Monitoring:** Track real-time **`Safe check-ins: [count]`** on active broadcasted alerts.
- **Live Navigation & Direct Calling:** OSRM routing to incident locations and one-tap reporter calling.

## Project Structure

```text
dmeas_mobile/
├── backend/         # Node.js / Express REST API, audit logs & automated tests
├── database/        # MySQL schema & SQL migrations (including 008_alert_safe_checkins.sql)
├── mobile-app/      # Flutter cross-platform mobile application (Civilian & Officer)
└── web-dashboard/   # Web dashboard interface
