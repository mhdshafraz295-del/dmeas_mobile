import {
  Activity,
  AlertCircle,
  ArrowRight,
  BellRing,
  CheckCircle2,
  Clock,
  FileCheck2,
  Inbox,
  RefreshCw,
  Settings,
  ShieldCheck,
  UserCheck,
  Users,
} from 'lucide-react';
import {
  useCallback,
  useEffect,
  useMemo,
  useState,
  type KeyboardEvent,
} from 'react';
import { Link, useNavigate } from 'react-router-dom';
import {
  Bar,
  BarChart,
  CartesianGrid,
  Cell,
  Pie,
  PieChart,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from 'recharts';
import { apiRequest, ApiRequestError } from '../api/client';
import { AdminLayout } from '../components/AdminLayout';
import { StatusBadge } from '../components/StatusBadge';
import { useAuth } from '../context/AuthContext';
import { useTheme } from '../context/ThemeContext';
import '../styles/dashboard.css';
import type {
  OfficerApplicationSummary,
  PaginatedResponse,
  UserProfile,
} from '../types/api';

interface ReadinessPayload {
  status?: string;
  database?: string;
}

interface AuditLogEntry {
  id: number | string;
  action: string;
  actorEmail?: string | null;
  actorName?: string | null;
  actorUserId?: number | null;
  resourceType?: string | null;
  resourceId?: string | number | null;
  result?: string | null;
  status?: string | null;
  createdAt: string;
}

interface AuditLogsResponse {
  items?: AuditLogEntry[];
  logs?: AuditLogEntry[];
  pagination?: {
    page: number;
    limit: number;
    total: number;
    totalPages: number;
  };
}

interface DashboardState {
  dbReady: boolean | null;
  pendingReviewCount: number | null;
  approvedApplicationsCount: number | null;
  rejectedApplicationsCount: number | null;
  totalUsersCount: number | null;
  activeOfficersCount: number | null;
  civiliansCount: number | null;
  officersCount: number | null;
  adminsCount: number | null;
  recentPending: OfficerApplicationSummary[];
  auditLogs: AuditLogEntry[];
  auditTotal: number | null;
  lastUpdated: Date | null;
}

interface SectionErrors {
  core: string | null;
  roleChart: string | null;
  appChart: string | null;
  pendingTable: string | null;
  auditLogs: string | null;
}

const INITIAL_STATE: DashboardState = {
  dbReady: null,
  pendingReviewCount: null,
  approvedApplicationsCount: null,
  rejectedApplicationsCount: null,
  totalUsersCount: null,
  activeOfficersCount: null,
  civiliansCount: null,
  officersCount: null,
  adminsCount: null,
  recentPending: [],
  auditLogs: [],
  auditTotal: null,
  lastUpdated: null,
};

const INITIAL_ERRORS: SectionErrors = {
  core: null,
  roleChart: null,
  appChart: null,
  pendingTable: null,
  auditLogs: null,
};

function formatDateTime(value: string | Date | null): string {
  if (!value) return '—';
  const date = value instanceof Date ? value : new Date(value);
  if (Number.isNaN(date.getTime())) return '—';
  return date.toLocaleString(undefined, {
    year: 'numeric',
    month: 'short',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
  });
}

function formatDateShort(value: string): string {
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return '—';
  return date.toLocaleDateString(undefined, {
    year: 'numeric',
    month: 'short',
    day: '2-digit',
  });
}

function extractErrorMessage(reason: unknown, fallback: string): string {
  if (reason instanceof ApiRequestError) return reason.message;
  if (reason instanceof Error && reason.message) return reason.message;
  return fallback;
}

function formatActionLabel(action: string): string {
  return action
    .replace(/[._-]+/g, ' ')
    .replace(/\b\w/g, (ch) => ch.toUpperCase());
}

function resolveAuditBadge(entry: AuditLogEntry): {
  label: string;
  tone: 'success' | 'danger' | 'warning' | 'info';
} {
  const raw = (entry.result || entry.status || '').toLowerCase();
  if (raw.includes('fail') || raw.includes('error') || raw.includes('reject') || raw.includes('deny')) {
    return { label: entry.result || entry.status || 'Failed', tone: 'danger' };
  }
  if (raw.includes('warn') || raw.includes('pending')) {
    return { label: entry.result || entry.status || 'Pending', tone: 'warning' };
  }
  if (raw.includes('success') || raw.includes('ok') || raw.includes('approved')) {
    return { label: entry.result || entry.status || 'Recorded', tone: 'success' };
  }
  return { label: 'Recorded', tone: 'info' };
}

export function DashboardPage() {
  const { user } = useAuth();
  const { resolvedTheme } = useTheme();
  const navigate = useNavigate();

  const [data, setData] = useState<DashboardState>(INITIAL_STATE);
  const [errors, setErrors] = useState<SectionErrors>(INITIAL_ERRORS);
  const [loading, setLoading] = useState(true);
  const [retryingAudit, setRetryingAudit] = useState(false);

  const isDark = resolvedTheme === 'dark';

  const loadAuditLogsOnly = useCallback(async () => {
    setRetryingAudit(true);
    try {
      const res = await apiRequest<AuditLogsResponse | AuditLogEntry[]>(
        '/api/admin/audit-logs?limit=5&page=1'
      );
      const payload = res.data;
      const list = Array.isArray(payload)
        ? payload
        : payload.items || payload.logs || [];
      const total = Array.isArray(payload)
        ? list.length
        : (payload.pagination?.total ?? list.length);
      setData((prev) => ({
        ...prev,
        auditLogs: list.slice(0, 5),
        auditTotal: total,
      }));
      setErrors((prev) => ({ ...prev, auditLogs: null }));
    } catch (err) {
      const msg =
        err instanceof ApiRequestError && err.status === 404
          ? 'Audit logs API endpoint (/api/admin/audit-logs) is not yet available on the backend.'
          : extractErrorMessage(err, 'Unable to load recent audit logs.');
      setErrors((prev) => ({ ...prev, auditLogs: msg }));
    } finally {
      setRetryingAudit(false);
    }
  }, []);

  const loadDashboard = useCallback(async () => {
    setLoading(true);

    const [
      readyRes,
      pendingRes,
      approvedRes,
      rejectedRes,
      allUsersRes,
      activeOfficersRes,
      civiliansRes,
      officersRes,
      adminsRes,
      auditRes,
    ] = await Promise.allSettled([
      apiRequest<ReadinessPayload>('/api/health/ready', { auth: false }),
      apiRequest<PaginatedResponse<OfficerApplicationSummary>>(
        '/api/admin/officer-applications?status=pending_review&limit=5&page=1'
      ),
      apiRequest<PaginatedResponse<OfficerApplicationSummary>>(
        '/api/admin/officer-applications?status=approved&limit=1&page=1'
      ),
      apiRequest<PaginatedResponse<OfficerApplicationSummary>>(
        '/api/admin/officer-applications?status=rejected&limit=1&page=1'
      ),
      apiRequest<PaginatedResponse<UserProfile>>('/api/users?limit=1&page=1'),
      apiRequest<PaginatedResponse<UserProfile>>(
        '/api/users?role=officer&status=active&limit=1&page=1'
      ),
      apiRequest<PaginatedResponse<UserProfile>>(
        '/api/users?role=civilian&limit=1&page=1'
      ),
      apiRequest<PaginatedResponse<UserProfile>>(
        '/api/users?role=officer&limit=1&page=1'
      ),
      apiRequest<PaginatedResponse<UserProfile>>(
        '/api/users?role=admin&limit=1&page=1'
      ),
      apiRequest<AuditLogsResponse | AuditLogEntry[]>(
        '/api/admin/audit-logs?limit=5&page=1'
      ),
    ]);

    const parsedAuditList =
      auditRes.status === 'fulfilled'
        ? (Array.isArray(auditRes.value.data)
            ? auditRes.value.data
            : auditRes.value.data.items || auditRes.value.data.logs || []
          ).slice(0, 5)
        : [];
    const parsedAuditTotal =
      auditRes.status === 'fulfilled'
        ? Array.isArray(auditRes.value.data)
          ? parsedAuditList.length
          : (auditRes.value.data.pagination?.total ?? parsedAuditList.length)
        : null;

    const nextState: DashboardState = {
      dbReady: readyRes.status === 'fulfilled',
      pendingReviewCount:
        pendingRes.status === 'fulfilled'
          ? pendingRes.value.data.pagination.total
          : null,
      approvedApplicationsCount:
        approvedRes.status === 'fulfilled'
          ? approvedRes.value.data.pagination.total
          : null,
      rejectedApplicationsCount:
        rejectedRes.status === 'fulfilled'
          ? rejectedRes.value.data.pagination.total
          : null,
      totalUsersCount:
        allUsersRes.status === 'fulfilled'
          ? allUsersRes.value.data.pagination.total
          : null,
      activeOfficersCount:
        activeOfficersRes.status === 'fulfilled'
          ? activeOfficersRes.value.data.pagination.total
          : null,
      civiliansCount:
        civiliansRes.status === 'fulfilled'
          ? civiliansRes.value.data.pagination.total
          : null,
      officersCount:
        officersRes.status === 'fulfilled'
          ? officersRes.value.data.pagination.total
          : null,
      adminsCount:
        adminsRes.status === 'fulfilled'
          ? adminsRes.value.data.pagination.total
          : null,
      recentPending:
        pendingRes.status === 'fulfilled' ? pendingRes.value.data.items : [],
      auditLogs: parsedAuditList,
      auditTotal: parsedAuditTotal,
      lastUpdated: new Date(),
    };

    const coreFailures = [
      readyRes,
      pendingRes,
      approvedRes,
      allUsersRes,
      activeOfficersRes,
    ].filter((r): r is PromiseRejectedResult => r.status === 'rejected');

    const roleFailures = [civiliansRes, officersRes, adminsRes].filter(
      (r): r is PromiseRejectedResult => r.status === 'rejected'
    );

    const appFailures = [pendingRes, approvedRes, rejectedRes].filter(
      (r): r is PromiseRejectedResult => r.status === 'rejected'
    );

    let auditError: string | null = null;
    if (auditRes.status === 'rejected') {
      const reason = auditRes.reason;
      auditError =
        reason instanceof ApiRequestError && reason.status === 404
          ? 'Audit logs API endpoint (/api/admin/audit-logs) is not yet available on the backend.'
          : extractErrorMessage(reason, 'Unable to load recent audit activity.');
    }

    setData(nextState);
    setErrors({
      core:
        coreFailures.length > 0
          ? extractErrorMessage(
              coreFailures[0].reason,
              'Some live metrics could not be loaded from the backend API.'
            )
          : null,
      roleChart:
        roleFailures.length > 0
          ? extractErrorMessage(
              roleFailures[0].reason,
              'Unable to load account distribution by role.'
            )
          : null,
      appChart:
        appFailures.length > 0
          ? extractErrorMessage(
              appFailures[0].reason,
              'Unable to load officer application breakdown.'
            )
          : null,
      pendingTable:
        pendingRes.status === 'rejected'
          ? extractErrorMessage(
              pendingRes.reason,
              'Unable to load pending officer applications.'
            )
          : null,
      auditLogs: auditError,
    });
    setLoading(false);
  }, []);

  useEffect(() => {
    loadDashboard();
  }, [loadDashboard]);

  const handleCardKeyDown = (
    e: KeyboardEvent<HTMLAnchorElement>,
    to: string
  ) => {
    if (e.key === ' ') {
      e.preventDefault();
      navigate(to);
    }
  };

  // Account Distribution by Role (real counts only)
  const roleDistribution = useMemo(() => {
    if (
      data.civiliansCount === null ||
      data.officersCount === null ||
      data.adminsCount === null
    ) {
      return null;
    }
    const items = [
      { name: 'Civilians', value: data.civiliansCount, color: '#71717A' },
      {
        name: 'Officers',
        value: data.officersCount,
        color: isDark ? '#0EA5E9' : '#0284C7',
      },
      {
        name: 'Admins',
        value: data.adminsCount,
        color: isDark ? '#6366F1' : '#18181B',
      },
    ];
    const total = items.reduce((sum, item) => sum + item.value, 0);
    return {
      total,
      allItems: items,
      activeSlices: items.filter((item) => item.value > 0),
    };
  }, [data.civiliansCount, data.officersCount, data.adminsCount, isDark]);

  // Officer Application Status Breakdown (real counts only)
  const appBreakdown = useMemo(() => {
    if (
      data.pendingReviewCount === null ||
      data.approvedApplicationsCount === null ||
      data.rejectedApplicationsCount === null
    ) {
      return null;
    }
    const items = [
      { name: 'Pending', count: data.pendingReviewCount, color: '#EA580C' },
      { name: 'Approved', count: data.approvedApplicationsCount, color: '#059669' },
      { name: 'Rejected', count: data.rejectedApplicationsCount, color: '#DC2626' },
    ];
    const total = items.reduce((sum, item) => sum + item.count, 0);
    return { total, items };
  }, [
    data.pendingReviewCount,
    data.approvedApplicationsCount,
    data.rejectedApplicationsCount,
  ]);

  const kpiCards = [
    {
      label: 'Pending Review',
      description: 'Awaiting review',
      value: data.pendingReviewCount,
      icon: Clock,
      iconClass: 'pending',
      to: '/applications?status=pending_review',
    },
    {
      label: 'Approved Applications',
      description: 'Verified',
      value: data.approvedApplicationsCount,
      icon: ShieldCheck,
      iconClass: 'approved',
      to: '/applications?status=approved',
    },
    {
      label: 'Active Officers',
      description: 'Active accounts',
      value: data.activeOfficersCount,
      icon: UserCheck,
      iconClass: 'officers',
      to: '/users?role=officer&status=active',
    },
    {
      label: 'Total Accounts',
      description: 'All users',
      value: data.totalUsersCount,
      icon: Users,
      iconClass: 'total',
      to: '/users',
    },
  ];

  const axisTickColor = isDark ? '#A1A1AA' : '#71717A';
  const gridStrokeColor = isDark ? '#27272A' : '#E4E4E7';

  return (
    <AdminLayout
      title="Dashboard"
      onRefresh={loadDashboard}
      refreshing={loading}
    >
      <div className="dash-root">
        {/* Core Error Banner with Retry */}
        {errors.core && (
          <div className="dash-error-banner" role="alert">
            <div className="dash-error-text">
              <AlertCircle size={17} style={{ flexShrink: 0 }} />
              <span>{errors.core}</span>
            </div>
            <button
              type="button"
              className="btn btn-secondary btn-sm"
              onClick={loadDashboard}
              disabled={loading}
            >
              Retry
            </button>
          </div>
        )}

        {/* 4 Interactive KPI Summary Cards */}
        <section className="dash-kpi-grid" aria-label="Key metrics">
          {kpiCards.map((card) => {
            const Icon = card.icon;
            return (
              <Link
                key={card.label}
                to={card.to}
                className="dash-kpi-card"
                onKeyDown={(e) => handleCardKeyDown(e, card.to)}
              >
                <div className="dash-kpi-top">
                  <div>
                    <div className="dash-kpi-label">{card.label}</div>
                    {loading ? (
                      <div
                        className="dash-skeleton"
                        style={{ width: 64, height: 34, marginTop: 8 }}
                      />
                    ) : (
                      <div className="dash-kpi-value">
                        {card.value !== null ? card.value : '—'}
                      </div>
                    )}
                  </div>
                  <div className={`dash-kpi-icon ${card.iconClass}`}>
                    <Icon size={20} />
                  </div>
                </div>
                <div className="dash-kpi-footer">
                  <span>{card.description}</span>
                  <ArrowRight size={14} style={{ flexShrink: 0 }} />
                </div>
              </Link>
            );
          })}
        </section>

        {/* 2-Column Live Data Charts Row */}
        <section className="dash-charts-grid" aria-label="Live analytics">
          {/* Left Chart: Account Distribution by Role (Donut) */}
          <div className="dash-card">
            <div className="dash-card-header">
              <div>
                <h2 className="dash-card-title">Accounts by Role</h2>
                <p className="dash-card-subtitle">Registered users</p>
              </div>
              {!loading && roleDistribution && (
                <span className="dash-count-pill">{roleDistribution.total}</span>
              )}
            </div>

            {loading ? (
              <div className="dash-skeleton-stack">
                <div
                  className="dash-skeleton"
                  style={{ height: 196, borderRadius: 10 }}
                />
                <div
                  className="dash-skeleton"
                  style={{ height: 22, width: '70%', margin: '0 auto' }}
                />
              </div>
            ) : errors.roleChart ? (
              <div className="dash-empty-box">
                <AlertCircle size={22} style={{ color: 'var(--danger)' }} />
                <p className="dash-empty-title">Unable to load role chart</p>
                <p className="dash-empty-desc">{errors.roleChart}</p>
                <button
                  type="button"
                  className="btn btn-secondary btn-sm"
                  onClick={loadDashboard}
                >
                  Retry
                </button>
              </div>
            ) : !roleDistribution || roleDistribution.total === 0 ? (
              <div className="dash-empty-box">
                <Users size={22} />
                <p className="dash-empty-title">No account data to chart yet</p>
                <p className="dash-empty-desc">
                  Role distribution will appear once accounts exist in the database.
                </p>
              </div>
            ) : (
              <>
                <div className="dash-donut-wrap">
                  <ResponsiveContainer width="100%" height="100%">
                    <PieChart>
                      <Pie
                        data={roleDistribution.activeSlices}
                        dataKey="value"
                        nameKey="name"
                        cx="50%"
                        cy="50%"
                        innerRadius={60}
                        outerRadius={88}
                        paddingAngle={
                          roleDistribution.activeSlices.length > 1 ? 3 : 0
                        }
                        stroke="none"
                      >
                        {roleDistribution.activeSlices.map((entry) => (
                          <Cell key={entry.name} fill={entry.color} />
                        ))}
                      </Pie>
                      <Tooltip
                        content={({ active, payload }) => {
                          if (!active || !payload || !payload.length) return null;
                          const item = payload[0];
                          const val = Number(item.value ?? 0);
                          const pct =
                            roleDistribution.total > 0
                              ? Math.round((val / roleDistribution.total) * 100)
                              : 0;
                          return (
                            <div className="dash-tooltip">
                              <div className="dash-tooltip-label">
                                {item.name}
                              </div>
                              <div className="dash-tooltip-meta">
                                {val} ({pct}%)
                              </div>
                            </div>
                          );
                        }}
                      />
                    </PieChart>
                  </ResponsiveContainer>

                  <div className="dash-donut-center" aria-hidden="true">
                    <span className="dash-donut-total">
                      {roleDistribution.total}
                    </span>
                    <span className="dash-donut-caption">Total</span>
                  </div>
                </div>

                <div className="dash-legend">
                  {roleDistribution.allItems.map((item) => {
                    const pct =
                      roleDistribution.total > 0
                        ? Math.round((item.value / roleDistribution.total) * 100)
                        : 0;
                    return (
                      <div key={item.name} className="dash-legend-item">
                        <span
                          className="dash-legend-swatch"
                          style={{ background: item.color }}
                        />
                        <span>{item.name}:</span>
                        <span className="dash-legend-value">
                          {item.value} ({pct}%)
                        </span>
                      </div>
                    );
                  })}
                </div>
              </>
            )}
          </div>

          {/* Right Chart: Officer Application Status Breakdown (Bar) */}
          <div className="dash-card">
            <div className="dash-card-header">
              <div>
                <h2 className="dash-card-title">Applications</h2>
                <p className="dash-card-subtitle">By status</p>
              </div>
              {!loading && appBreakdown && (
                <span className="dash-count-pill">{appBreakdown.total}</span>
              )}
            </div>

            {loading ? (
              <div className="dash-skeleton-stack">
                <div
                  className="dash-skeleton"
                  style={{ height: 224, borderRadius: 10 }}
                />
              </div>
            ) : errors.appChart ? (
              <div className="dash-empty-box">
                <AlertCircle size={22} style={{ color: 'var(--danger)' }} />
                <p className="dash-empty-title">
                  Unable to load application chart
                </p>
                <p className="dash-empty-desc">{errors.appChart}</p>
                <button
                  type="button"
                  className="btn btn-secondary btn-sm"
                  onClick={loadDashboard}
                >
                  Retry
                </button>
              </div>
            ) : !appBreakdown ? (
              <div className="dash-empty-box">
                <FileCheck2 size={22} />
                <p className="dash-empty-title">
                  No officer applications submitted yet
                </p>
              </div>
            ) : (
              <div className="dash-bar-wrap">
                <ResponsiveContainer width="100%" height="100%">
                  <BarChart
                    data={appBreakdown.items}
                    margin={{ top: 10, right: 12, left: -16, bottom: 4 }}
                  >
                    <CartesianGrid
                      strokeDasharray="3 3"
                      vertical={false}
                      stroke={gridStrokeColor}
                    />
                    <XAxis
                      dataKey="name"
                      tick={{ fill: axisTickColor, fontSize: 12 }}
                      axisLine={{ stroke: gridStrokeColor }}
                      tickLine={false}
                    />
                    <YAxis
                      allowDecimals={false}
                      domain={appBreakdown.total === 0 ? [0, 4] : [0, 'auto']}
                      ticks={
                        appBreakdown.total === 0 ? [0, 1, 2, 3, 4] : undefined
                      }
                      tick={{ fill: axisTickColor, fontSize: 12 }}
                      axisLine={false}
                      tickLine={false}
                    />
                    <Tooltip
                      cursor={{
                        fill: isDark
                          ? 'rgba(255, 255, 255, 0.04)'
                          : 'rgba(15, 23, 42, 0.04)',
                      }}
                      content={({ active, payload }) => {
                        if (!active || !payload || !payload.length) return null;
                        const item = payload[0];
                        return (
                          <div className="dash-tooltip">
                            <div className="dash-tooltip-label">
                              {item.payload.name}
                            </div>
                            <div className="dash-tooltip-meta">
                              {item.value} application
                              {Number(item.value) === 1 ? '' : 's'}
                            </div>
                          </div>
                        );
                      }}
                    />
                    <Bar dataKey="count" radius={[6, 6, 0, 0]} maxBarSize={52}>
                      {appBreakdown.items.map((entry) => (
                        <Cell key={entry.name} fill={entry.color} />
                      ))}
                    </Bar>
                  </BarChart>
                </ResponsiveContainer>

                {appBreakdown.total === 0 && (
                  <div className="dash-chart-overlay-label" aria-live="polite">
                    No applications yet
                  </div>
                )}
              </div>
            )}
          </div>
        </section>

        {/* Main Content 65 / 35 Grid */}
        <section className="dash-main-grid">
          {/* Left (65%): Pending Officer Applications Table */}
          <div className="dash-card">
            <div className="dash-card-header">
              <div>
                <div className="dash-card-title-row">
                  <h2 className="dash-card-title">Pending Applications</h2>
                  {!loading && data.pendingReviewCount !== null && (
                    <span className="dash-count-pill">
                      {data.pendingReviewCount}
                    </span>
                  )}
                </div>
                <p className="dash-card-subtitle">Needs review</p>
              </div>
              <Link to="/applications" className="btn btn-secondary btn-sm">
                View All
              </Link>
            </div>

            {loading ? (
              <div className="dash-skeleton-stack">
                <div className="dash-skeleton" style={{ height: 38 }} />
                <div className="dash-skeleton" style={{ height: 46 }} />
                <div className="dash-skeleton" style={{ height: 46 }} />
              </div>
            ) : errors.pendingTable ? (
              <div className="dash-empty-box">
                <AlertCircle size={22} style={{ color: 'var(--danger)' }} />
                <p className="dash-empty-title">
                  Unable to load pending applications
                </p>
                <p className="dash-empty-desc">{errors.pendingTable}</p>
                <button
                  type="button"
                  className="btn btn-secondary btn-sm"
                  onClick={loadDashboard}
                >
                  Retry
                </button>
              </div>
            ) : data.recentPending.length === 0 ? (
              <div className="dash-empty-box">
                <Inbox size={22} />
                <p className="dash-empty-title">No pending applications</p>
                <Link
                  to="/applications"
                  className="btn btn-secondary btn-sm"
                  style={{ marginTop: 4 }}
                >
                  View All Applications
                </Link>
              </div>
            ) : (
              <div className="table-wrap">
                <table>
                  <thead>
                    <tr>
                      <th>Applicant</th>
                      <th>District</th>
                      <th>Department</th>
                      <th>Submitted</th>
                      <th>Status</th>
                      <th />
                    </tr>
                  </thead>
                  <tbody>
                    {data.recentPending.map((app) => (
                      <tr key={app.id}>
                        <td>
                          <div className="dash-cell-primary">
                            {app.fullName}
                          </div>
                          <div className="dash-cell-sub">{app.email}</div>
                        </td>
                        <td>{app.district}</td>
                        <td>{app.department}</td>
                        <td className="dash-mono">
                          {formatDateShort(app.createdAt)}
                        </td>
                        <td>
                          <StatusBadge status={app.applicationStatus} />
                        </td>
                        <td style={{ textAlign: 'right' }}>
                          <Link
                            to={`/applications/${app.id}`}
                            className="btn btn-primary btn-sm"
                          >
                            Review
                          </Link>
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>

          {/* Right (35%): Quick Actions & System Health Panel */}
          <div className="dash-side-stack">
            <div className="dash-card">
              <div className="dash-card-header">
                <h2 className="dash-card-title">Quick Actions</h2>
              </div>

              <div className="dash-action-list">
                <Link to="/applications" className="dash-action-item">
                  <span className="dash-action-left">
                    <FileCheck2 size={16} style={{ color: 'var(--warning)' }} />
                    <span>Officer Applications</span>
                  </span>
                  <ArrowRight size={15} style={{ color: 'var(--text-muted)' }} />
                </Link>

                <Link to="/users" className="dash-action-item">
                  <span className="dash-action-left">
                    <Users size={16} style={{ color: 'var(--info)' }} />
                    <span>Manage Users</span>
                  </span>
                  <ArrowRight size={15} style={{ color: 'var(--text-muted)' }} />
                </Link>

                <Link to="/profile" className="dash-action-item">
                  <span className="dash-action-left">
                    <Settings size={16} style={{ color: 'var(--text-muted)' }} />
                    <span>Profile &amp; Settings</span>
                  </span>
                  <ArrowRight size={15} style={{ color: 'var(--text-muted)' }} />
                </Link>

                <Link to="/alerts" className="dash-action-item">
                  <span className="dash-action-left">
                    <BellRing size={16} style={{ color: 'var(--danger)' }} />
                    <span>Emergency Alerts</span>
                  </span>
                  <ArrowRight size={15} style={{ color: 'var(--text-muted)' }} />
                </Link>
              </div>
            </div>

            <div className="dash-card">
              <div className="dash-card-header">
                <h2 className="dash-card-title">System Health</h2>
              </div>

              <div className="dash-health-list">
                <div className="dash-health-row">
                  <span className="dash-health-key">API</span>
                  <span className="dash-health-val">
                    {loading ? (
                      'Checking...'
                    ) : data.dbReady ? (
                      <span className="badge badge-success">
                        <CheckCircle2 size={12} /> Connected
                      </span>
                    ) : (
                      <span className="badge badge-danger">
                        <AlertCircle size={12} /> Unavailable
                      </span>
                    )}
                  </span>
                </div>

                <div className="dash-health-row">
                  <span className="dash-health-key">Role</span>
                  <span
                    className="dash-health-val"
                    style={{ textTransform: 'capitalize' }}
                  >
                    {user?.role ?? '—'}
                  </span>
                </div>

                <div className="dash-health-row">
                  <span className="dash-health-key">Account</span>
                  <span className="dash-health-val">{user?.email ?? '—'}</span>
                </div>

                <div className="dash-health-row">
                  <span className="dash-health-key">Session</span>
                  <span className="dash-health-val">
                    {user ? (
                      <span className="badge badge-success">Active</span>
                    ) : (
                      <span className="badge badge-danger">Inactive</span>
                    )}
                  </span>
                </div>
              </div>
            </div>
          </div>
        </section>

        {/* Bottom Section: Compact Recent Activity (Latest 5 Audit Logs) */}
        <section className="dash-card" aria-label="Recent audit activity">
          <div className="dash-card-header">
            <div>
              <div className="dash-card-title-row">
                <h2 className="dash-card-title">Recent Activity</h2>
                {!loading && !errors.auditLogs && data.auditTotal !== null && (
                  <span className="dash-count-pill">{data.auditTotal}</span>
                )}
              </div>
              <p className="dash-card-subtitle">
                Latest 5 administrative and security events
              </p>
            </div>
            <div className="dash-card-header-actions">
              <button
                type="button"
                className="btn btn-secondary btn-sm"
                onClick={loadAuditLogsOnly}
                disabled={loading || retryingAudit}
              >
                <RefreshCw
                  size={14}
                  className={retryingAudit ? 'dash-spin' : undefined}
                />
                <span>{retryingAudit ? 'Loading...' : 'Reload'}</span>
              </button>
              <Link to="/audit-logs" className="btn btn-secondary btn-sm">
                View All Activity
              </Link>
            </div>
          </div>

          {loading || retryingAudit ? (
            <div className="dash-skeleton-stack">
              <div className="dash-skeleton" style={{ height: 34 }} />
              <div className="dash-skeleton" style={{ height: 40 }} />
              <div className="dash-skeleton" style={{ height: 40 }} />
            </div>
          ) : errors.auditLogs ? (
            <div className="dash-error-banner" role="alert">
              <div className="dash-error-text">
                <AlertCircle size={17} style={{ flexShrink: 0 }} />
                <span>{errors.auditLogs}</span>
              </div>
              <button
                type="button"
                className="btn btn-secondary btn-sm"
                onClick={loadAuditLogsOnly}
                disabled={retryingAudit}
              >
                Retry
              </button>
            </div>
          ) : data.auditLogs.length === 0 ? (
            <div className="dash-empty-box">
              <Activity size={22} />
              <p className="dash-empty-title">No audit activity recorded yet</p>
              <p className="dash-empty-desc">
                Administrative actions and security events will be logged here
                as they occur.
              </p>
            </div>
          ) : (
            <div className="dash-audit-scroll">
              <table className="dash-audit-table">
                <thead>
                  <tr>
                    <th>Action</th>
                    <th>Actor</th>
                    <th>Target</th>
                    <th>Timestamp</th>
                    <th>Result</th>
                  </tr>
                </thead>
                <tbody>
                  {data.auditLogs.map((entry) => {
                    const badge = resolveAuditBadge(entry);
                    const targetLabel = entry.resourceType
                      ? entry.resourceId !== undefined &&
                        entry.resourceId !== null
                        ? `${entry.resourceType} #${entry.resourceId}`
                        : entry.resourceType
                      : '—';
                    return (
                      <tr key={entry.id}>
                        <td className="dash-cell-primary">
                          {formatActionLabel(entry.action)}
                        </td>
                        <td>
                          {entry.actorName ||
                            entry.actorEmail ||
                            (entry.actorUserId
                              ? `User #${entry.actorUserId}`
                              : 'System')}
                        </td>
                        <td className="dash-mono">{targetLabel}</td>
                        <td className="dash-mono">
                          {formatDateTime(entry.createdAt)}
                        </td>
                        <td>
                          <span className={`badge badge-${badge.tone}`}>
                            {badge.label}
                          </span>
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          )}
        </section>
      </div>
    </AdminLayout>
  );
}
