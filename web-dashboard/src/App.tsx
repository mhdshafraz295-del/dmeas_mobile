import { lazy, Suspense, type ReactNode } from 'react';
import { BrowserRouter, Navigate, Route, Routes } from 'react-router-dom';
import { AuthProvider, useAuth } from './context/AuthContext';
import { ThemeProvider } from './context/ThemeContext';
import { AlertsPage } from './pages/AlertsPage';
import { AuthorityCoordinationPage } from './pages/AuthorityCoordinationPage';
import { AuditLogsPage } from './pages/AuditLogsPage';
import { DashboardPage } from './pages/DashboardPage';
const GisCommandPage = lazy(() => import('./pages/GisCommandPage').then((module) => ({ default: module.GisCommandPage })));
const AnalyticsPage = lazy(() => import('./pages/AnalyticsPage').then((module) => ({ default: module.AnalyticsPage })));
import { LoginPage } from './pages/LoginPage';
import { OfficerApplicationDetailPage } from './pages/OfficerApplicationDetailPage';
import { OfficerApplicationsPage } from './pages/OfficerApplicationsPage';
import { ProfilePage } from './pages/ProfilePage';
import { UsersPage } from './pages/UsersPage';

function RequireAdmin({ children }: { children: ReactNode }) {
  const { user, isInitializing } = useAuth();

  if (isInitializing) {
    return (
      <div className="login-shell">
        <div className="empty-state">Verifying administrator session...</div>
      </div>
    );
  }

  if (!user || user.role !== 'admin') {
    return <Navigate to="/login" replace />;
  }

  return <>{children}</>;
}

export function App() {
  return (
    <ThemeProvider>
      <AuthProvider>
        <BrowserRouter>
          <Routes>
            <Route path="/login" element={<LoginPage />} />
            <Route
              path="/"
              element={
                <RequireAdmin>
                  <DashboardPage />
                </RequireAdmin>
              }
            />
            <Route
              path="/alerts"
              element={
                <RequireAdmin>
                  <AlertsPage />
                </RequireAdmin>
              }
            />
            <Route
              path="/authority-coordination"
              element={<RequireAdmin><AuthorityCoordinationPage /></RequireAdmin>}
            />
            <Route path="/analytics" element={<RequireAdmin><Suspense fallback={<div className="empty-state">Loading analytics dashboard...</div>}><AnalyticsPage /></Suspense></RequireAdmin>} />
            <Route path="/gis" element={<RequireAdmin><Suspense fallback={<div className="empty-state">Loading GIS command center...</div>}><GisCommandPage /></Suspense></RequireAdmin>} />
            <Route
              path="/applications"
              element={
                <RequireAdmin>
                  <OfficerApplicationsPage />
                </RequireAdmin>
              }
            />
            <Route
              path="/applications/:id"
              element={
                <RequireAdmin>
                  <OfficerApplicationDetailPage />
                </RequireAdmin>
              }
            />
            <Route
              path="/users"
              element={
                <RequireAdmin>
                  <UsersPage />
                </RequireAdmin>
              }
            />
            <Route
              path="/audit-logs"
              element={
                <RequireAdmin>
                  <AuditLogsPage />
                </RequireAdmin>
              }
            />
            <Route
              path="/profile"
              element={
                <RequireAdmin>
                  <ProfilePage />
                </RequireAdmin>
              }
            />
            <Route path="*" element={<Navigate to="/" replace />} />
          </Routes>
        </BrowserRouter>
      </AuthProvider>
    </ThemeProvider>
  );
}
