import {
  BellRing,
  BarChart3,
  Building2,
  FileCheck2,
  LayoutDashboard,
  MapPinned,
  LogOut,
  Menu,
  RefreshCw,
  ScrollText,
  UserCog,
  Users,
  X,
} from 'lucide-react';
import { useCallback, useEffect, useState, type ReactNode } from 'react';
import { NavLink, useNavigate } from 'react-router-dom';
import { apiRequest } from '../api/client';
import { useAuth } from '../context/AuthContext';
import { DmeasLogo } from './DmeasLogo';
import { ThemeSwitcher } from './ThemeSwitcher';

const NAV_ITEMS = [
  { to: '/', label: 'Dashboard', icon: LayoutDashboard, end: true },
  { to: '/alerts', label: 'Emergency Alerts', icon: BellRing, end: false },
  { to: '/authority-coordination', label: 'Authority Coordination', icon: Building2, end: false },
  { to: '/analytics', label: 'Reporting & Analytics', icon: BarChart3, end: false },
  { to: '/gis', label: 'GIS Command Center', icon: MapPinned, end: false },
  {
    to: '/applications',
    label: 'Officer Applications',
    icon: FileCheck2,
    end: false,
  },
  { to: '/users', label: 'Users', icon: Users, end: false },
  { to: '/audit-logs', label: 'Audit Logs', icon: ScrollText, end: false },
  { to: '/profile', label: 'Profile & Settings', icon: UserCog, end: false },
];

function formatFullDateTime(date: Date | null): string {
  if (!date || Number.isNaN(date.getTime())) return '—';
  return date.toLocaleString(undefined, {
    year: 'numeric',
    month: 'short',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
  });
}

function formatLiveClockTime(date: Date): string {
  return date.toLocaleTimeString(undefined, {
    hour: 'numeric',
    minute: '2-digit',
    second: '2-digit',
  });
}

function HeaderLiveClock({ lastSynced }: { lastSynced: Date | null }) {
  const [now, setNow] = useState<Date>(() => new Date());

  useEffect(() => {
    const id = window.setInterval(() => {
      setNow(new Date());
    }, 1000);
    return () => window.clearInterval(id);
  }, []);

  const tooltip = lastSynced
    ? `Current time · Last synced: ${formatFullDateTime(lastSynced)}`
    : `Current time · ${formatFullDateTime(now)}`;

  return (
    <span className="topbar-clock" title={tooltip}>
      {formatLiveClockTime(now)}
    </span>
  );
}

export function AdminLayout({
  title,
  onRefresh,
  refreshing = false,
  children,
}: {
  title: string;
  onRefresh?: () => void | Promise<void>;
  refreshing?: boolean;
  children: ReactNode;
}) {
  const { user, logout } = useAuth();
  const navigate = useNavigate();
  const [drawerOpen, setDrawerOpen] = useState(false);

  const [dbReady, setDbReady] = useState<boolean | null>(null);
  const [checkingHealth, setCheckingHealth] = useState(false);
  const [lastSynced, setLastSynced] = useState<Date | null>(null);

  const checkHealth = useCallback(async () => {
    setCheckingHealth(true);
    try {
      await apiRequest<{ status?: string }>('/api/health/ready', {
        auth: false,
      });
      setDbReady(true);
    } catch {
      setDbReady(false);
    } finally {
      setLastSynced(new Date());
      setCheckingHealth(false);
    }
  }, []);

  useEffect(() => {
    checkHealth();
  }, [checkHealth]);

  const handleGlobalRefresh = async () => {
    await Promise.allSettled([
      checkHealth(),
      onRefresh ? Promise.resolve(onRefresh()) : Promise.resolve(),
    ]);
  };

  const handleLogout = async () => {
    await logout();
    navigate('/login', { replace: true });
  };

  const isBusy = refreshing || checkingHealth;
  const liveStatus =
    isBusy && dbReady === null
      ? { label: 'Syncing', dotClass: 'loading' }
      : dbReady
        ? { label: 'Live', dotClass: 'online' }
        : { label: 'Offline', dotClass: 'offline' };

  return (
    <div className="shell">
      <div
        className={`drawer-overlay ${drawerOpen ? 'open' : ''}`}
        onClick={() => setDrawerOpen(false)}
      />

      <aside className={`sidebar ${drawerOpen ? 'open' : ''}`}>
        <div
          style={{
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
          }}
        >
          <DmeasLogo size={38} />
          <button
            type="button"
            className="menu-btn"
            aria-label="Close navigation"
            onClick={() => setDrawerOpen(false)}
          >
            <X size={18} />
          </button>
        </div>

        <nav className="nav-list" aria-label="Main navigation">
          {NAV_ITEMS.map(({ to, label, icon: Icon, end }) => (
            <NavLink
              key={to}
              to={to}
              end={end}
              className={({ isActive }) => `nav-link ${isActive ? 'active' : ''}`}
              onClick={() => setDrawerOpen(false)}
            >
              <Icon size={18} />
              <span>{label}</span>
            </NavLink>
          ))}
        </nav>

        <div className="sidebar-footer">
          {user && (
            <div style={{ padding: '0 8px' }}>
              <div style={{ fontSize: 13, fontWeight: 700 }}>{user.fullName}</div>
              <div style={{ fontSize: 12, color: 'var(--text-muted)' }}>
                {user.email}
              </div>
            </div>
          )}
          <button
            type="button"
            className="btn btn-secondary"
            onClick={handleLogout}
          >
            <LogOut size={16} />
            <span>Sign Out</span>
          </button>
        </div>
      </aside>

      <div className="main-area">
        <header className="topbar">
          <div className="topbar-left">
            <button
              type="button"
              className="menu-btn"
              aria-label="Open navigation"
              onClick={() => setDrawerOpen(true)}
            >
              <Menu size={18} />
            </button>
            <h1 style={{ margin: 0, fontSize: 18, fontWeight: 700 }}>{title}</h1>
          </div>

          <div className="topbar-right">
            <div className="topbar-controls">
              <span className="live-pill" aria-live="polite">
                <span className={`live-dot ${liveStatus.dotClass}`} />
                <span>{liveStatus.label}</span>
              </span>

              <HeaderLiveClock lastSynced={lastSynced} />

              <button
                type="button"
                className="topbar-icon-btn"
                onClick={handleGlobalRefresh}
                disabled={isBusy}
                aria-label="Refresh data"
                title="Refresh data"
              >
                <RefreshCw
                  size={14}
                  className={isBusy ? 'spin' : undefined}
                />
              </button>
            </div>
            <ThemeSwitcher />
          </div>
        </header>

        <main className="page-content">{children}</main>
      </div>
    </div>
  );
}
