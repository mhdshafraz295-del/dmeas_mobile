# DMEAS Administrator Web Dashboard (Phase 5B)

Responsive React + TypeScript administration portal for the **Disaster Management and Emergency Alert System (DMEAS)**.

## Security & Architecture
- **Memory-only access tokens**: Access tokens and CSRF tokens are stored strictly in React memory (`AuthContext`), never in `localStorage` or `sessionStorage`.
- **HttpOnly cookie sessions**: Refresh sessions use `HttpOnly; SameSite=Strict` cookies (`credentials: 'include'`) protected by Double-Submit Cookie CSRF (`X-CSRF-Token`).
- **Apache Protection**: `.htaccess` (`Require all denied`) blocks direct Apache access to source files under XAMPP `htdocs`.
- **Real API data only**: Zero fake dashboard stats, mock users, or demo accounts.
- **Themes**: Light, Dark, and System Default with automatic DMEAS logo switching (`logo_light.png` / `logo_dark.png`).

## Running Locally

```powershell
cd C:\xampp\htdocs\DMEAS\web-dashboard
npm install
npm run build
npm run dev
# Opens on http://127.0.0.1:5173
```
