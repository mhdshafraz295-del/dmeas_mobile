# 🚨 DMEAS — Disaster Management & Emergency Alert System

> **Real-time Emergency Responder Command & Civilian Safety Platform** — built with a **PickMe/Uber + Google Maps** inspired experience, featuring strict district isolation, live GPS tracking, OSRM turn-by-turn routing, automated 600m proximity alerts, district-wide emergency broadcasts, one-tap emergency calling, and idempotent **"I'm Safe"** check-ins.

---

## ✨ Why DMEAS Stands Out

- **Instant Local-to-District Awareness:** Civilians within **600m** receive immediate nearby help alerts with phone vibration, while verified threats trigger **district-wide urgent broadcasts**.
- **Strict District Isolation:** Officers only view and manage incidents inside their assigned district—zero cross-district clutter or confusion.
- **Inland Road-Snapped Safe Routing:** Safe destinations are automatically snapped to inland roads (preventing ocean pins) with live **OSRM route rendering** and real-time GPS tracking.
- **Full End-to-End Lifecycle:** Transparent PickMe-style live status tracking from `Pending` → `Verified` → `Dispatched` → `Resolved`.

---

## 📱 Core Features

### 👤 Civilian Mobile App
| Feature | What It Does |
| :--- | :--- |
| **Live GPS Incident Reporting** | Submit emergencies with exact real-time GPS coordinates. |
| **600m Nearby Help Alerts** | Automatically notifies nearby civilians with **device vibration** when a new incident is reported within 600 meters. |
| **District-Wide Urgent Broadcasts** | Instant high-priority alert banner as soon as an officer verifies a serious incident. |
| **One-Tap "I'm Safe" Check-in** | Idempotent safety confirmation (`POST /api/alerts/:id/safe`) that switches to a green **Marked Safe ✓** state and updates the officer dashboard live. |
| **Smart Safe Route Navigation** | Computes inland road-snapped safe destination pins with live **OSRM safe route lines** and moving GPS position tracking. |
| **One-Tap Emergency Call (`119`)** | Direct phone dialer launch (`tel:119`) for immediate emergency assistance. |
| **PickMe-Style Status Stepper** | Live 4-step progress tracker (`Pending` → `Verified` → `Dispatched` → `Resolved`) for submitted reports. |
| **Smart Alert Feed Filtering** | Switch effortlessly between **Within 1 km**, **1–5 km**, and **Official** district alerts. |

### 🛡️ Officer Command App
| Feature | What It Does |
| :--- | :--- |
| **Strict District Isolation** | View, filter, and respond exclusively to emergencies within the officer's assigned district. |
| **Full Incident Lifecycle Control** | Filter by status chips (`All`, `Pending`, `Verified`, `Dispatched`, `Resolved`) and transition incidents smoothly through every stage. |
| **Broadcast Alert Toggle** | Push verified incidents as district-wide urgent alerts directly during verification. |
| **Live "Safe Check-ins" Counter** | Real-time **`Safe check-ins: [count]`** badge on active broadcasted alert cards. |
| **Live Responder Navigation** | Built-in **OSRM routing** from the officer's live GPS location directly to the incident pin. |
| **One-Tap Reporter Calling** | Call the civilian who reported the emergency directly from the incident card. |

### ⚙️ Backend & Database Architecture
- **Idempotent Safety Check-ins:** Enforced at the database level via `UNIQUE KEY uq_alert_safe_user (alert_id, user_id)` in `alert_safe_checkins` (`008_alert_safe_checkins.sql`) — tapping twice never creates duplicate check-ins.
- **Role-Based Access Control:** Separate authenticated endpoints and alert payloads for civilians (`markedSafeByMe: true/false`) and officers.
- **Audit Logging:** Automatically logs key events such as `civilian.alert.marked_safe` in `audit_logs`.
- **Automated Testing:** End-to-end backend integration tests (`node --test`) and Flutter widget/unit tests with clean `flutter analyze` verification.

---

## 🏗️ Project Structure

```text
dmeas_mobile/
├── backend/         # Node.js / Express REST API, services, repositories & tests
├── database/        # MySQL schema & migrations (including 008_alert_safe_checkins.sql)
├── mobile-app/      # Flutter cross-platform mobile app (Civilian & Officer modes)
└── web-dashboard/   # Web dashboard interface
```

---

## 🛠️ Tech Stack

- **Mobile App:** Flutter, Dart, OpenStreetMap, OSRM Routing, Geolocator
- **Backend API:** Node.js, Express.js
- **Database:** MySQL
- **Testing & Quality:** Node built-in test runner, `flutter test`, `flutter analyze`

---

## 🚀 Quick Start

### 1. Database
Create a MySQL database (`dmeas`) and run the SQL migration files inside `database/` in order (up to `008_alert_safe_checkins.sql`).

### 2. Backend Server
```bash
cd backend
npm install
# Configure your .env file with MySQL credentials
npm start
```
Verify the server is live:
```text
GET http://localhost:5000/api/health
```
Run integration tests:
```bash
node --test --test-force-exit tests/incidents.test.js
```

### 3. Flutter Mobile App
```bash
cd mobile-app
flutter pub get
```
Build a debug Android APK pointing to your local backend IP:
```bash
flutter build apk --debug --dart-define=API_BASE_URL=http://<YOUR_LOCAL_IP>:5000/api
```
Run analysis & tests:
```bash
flutter analyze
flutter test
```

---

## 🔌 Key API Endpoints

| Method | Endpoint | Access | Description |
| :--- | :--- | :--- | :--- |
| `GET` | `/api/health` | Public | Server health check |
| `GET` | `/api/alerts` | Authenticated | List district alerts with `safeCount` and `markedSafeByMe` |
| `GET` | `/api/alerts/:id` | Authenticated | Fetch single alert details with safe check-in count |
| `POST` | `/api/alerts/:id/safe` | Civilian | Idempotent **"I'm Safe"** check-in |
| `PATCH` | `/api/incidents/:id/status` | Officer | Advance incident status (`pending` → `verified` → `dispatched` → `resolved`) |

---

## 👨‍💻 Author

**Naseerdeen Mohamed Safras**  
*Software Engineer*
