import {
  Activity,
  AlertCircle,
  ChevronLeft,
  ChevronRight,
  Download,
  Loader2,
  Search,
  X,
} from 'lucide-react';
import { useCallback, useEffect, useMemo, useState } from 'react';
import {
  apiRequest,
  ApiRequestError,
  downloadAuthorizedCsv,
} from '../api/client';
import { AdminLayout } from '../components/AdminLayout';
import '../styles/auditLogs.css';
import type { PaginationMeta } from '../types/api';

interface AuditLogEntry {
  id: number | string;
  action: string;
  actorUserId?: number | null;
  actorName?: string | null;
  actorEmail?: string | null;
  resourceType?: string | null;
  resourceId?: string | number | null;
  ipAddress?: string | null;
  userAgent?: string | null;
  result?: string | null;
  status?: string | null;
  createdAt: string;
}

interface AuditLogsResponse {
  items: AuditLogEntry[];
  pagination: PaginationMeta;
}

const ACTION_PRESETS = [
  { value: '', label: 'All Actions' },
  { value: 'auth.*', label: 'Authentication (auth.*)' },
  { value: 'admin.user.*', label: 'User Management (admin.user.*)' },
  {
    value: 'admin.officer_application.*',
    label: 'Officer Applications (admin.officer_application.*)',
  },
  { value: 'admin.provisioned', label: 'Admin Provisioned' },
];

function formatDateTime(value: string): string {
  const date = new Date(value);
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

function resolveResult(entry: AuditLogEntry): {
  label: string;
  tone: 'success' | 'danger';
} {
  const raw = `${entry.result || ''} ${entry.status || ''} ${entry.action}`.toLowerCase();
  if (
    raw.includes('fail') ||
    raw.includes('error') ||
    raw.includes('denied') ||
    raw.includes('invalid')
  ) {
    return { label: 'Failed', tone: 'danger' };
  }
  return { label: 'Success', tone: 'success' };
}

export function AuditLogsPage() {
  const [search, setSearch] = useState('');
  const [actionFilter, setActionFilter] = useState('');
  const [fromDate, setFromDate] = useState('');
  const [toDate, setToDate] = useState('');
  const [page, setPage] = useState(1);

  const [data, setData] = useState<AuditLogsResponse | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [exporting, setExporting] = useState(false);
  const [exportError, setExportError] = useState<string | null>(null);
  const [selectedEntry, setSelectedEntry] = useState<AuditLogEntry | null>(null);

  const loadLogs = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const params = new URLSearchParams({
        page: String(page),
        limit: '20',
      });
      if (search.trim()) params.set('search', search.trim());
      if (actionFilter) params.set('action', actionFilter);
      if (fromDate) params.set('from', fromDate);
      if (toDate) params.set('to', toDate);

      const res = await apiRequest<AuditLogsResponse>(
        `/api/admin/audit-logs?${params.toString()}`
      );
      setData(res.data);
    } catch (err) {
      setError(
        err instanceof ApiRequestError
          ? err.message
          : 'Failed to load audit logs.'
      );
    } finally {
      setLoading(false);
    }
  }, [actionFilter, fromDate, page, search, toDate]);

  useEffect(() => {
    loadLogs();
  }, [loadLogs]);

  useEffect(() => {
    if (!selectedEntry) return;
    const onKeyDown = (e: globalThis.KeyboardEvent) => {
      if (e.key === 'Escape') setSelectedEntry(null);
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [selectedEntry]);

  // Combine preset groups with any distinct actions returned by the live API
  const actionOptions = useMemo(() => {
    const presetValues = new Set(ACTION_PRESETS.map((p) => p.value));
    const extras: Array<{ value: string; label: string }> = [];
    if (data?.items) {
      const seen = new Set<string>();
      for (const item of data.items) {
        if (!presetValues.has(item.action) && !seen.has(item.action)) {
          seen.add(item.action);
          extras.push({ value: item.action, label: item.action });
        }
      }
    }
    return [...ACTION_PRESETS, ...extras];
  }, [data]);

  const hasActiveFilters = Boolean(
    search.trim() || actionFilter || fromDate || toDate
  );

  const clearFilters = () => {
    setSearch('');
    setActionFilter('');
    setFromDate('');
    setToDate('');
    setPage(1);
  };

  const handleExportCsv = async () => {
    if (exporting) return;
    setExporting(true);
    setExportError(null);
    try {
      const params = new URLSearchParams();
      if (search.trim()) params.set('search', search.trim());
      if (actionFilter) params.set('action', actionFilter);
      if (fromDate) params.set('from', fromDate);
      if (toDate) params.set('to', toDate);

      const query = params.toString();
      const path = `/api/admin/audit-logs/export${query ? `?${query}` : ''}`;
      const { blob, filename } = await downloadAuthorizedCsv(path);

      const url = URL.createObjectURL(blob);
      const today = new Date().toISOString().slice(0, 10);
      const anchor = document.createElement('a');
      anchor.href = url;
      anchor.download = filename || `dmeas-audit-logs-${today}.csv`;
      document.body.appendChild(anchor);
      anchor.click();
      anchor.remove();
      URL.revokeObjectURL(url);
    } catch (err) {
      setExportError(
        err instanceof ApiRequestError
          ? err.message
          : 'Unable to export audit logs CSV.'
      );
    } finally {
      setExporting(false);
    }
  };

  return (
    <AdminLayout
      title="Audit Logs"
      onRefresh={loadLogs}
      refreshing={loading}
    >
      <div className="audit-root">
        <section className="audit-card">
          {/* Toolbar */}
          <div className="audit-toolbar">
            <div className="audit-search-wrap">
              <Search size={15} className="audit-search-icon" />
              <input
                type="search"
                className="audit-search-input"
                placeholder="Search actor, action, or target..."
                aria-label="Search audit logs"
                value={search}
                onChange={(e) => {
                  setSearch(e.target.value);
                  setPage(1);
                }}
              />
            </div>

            <select
              aria-label="Filter by action"
              className="audit-select"
              value={actionFilter}
              onChange={(e) => {
                setActionFilter(e.target.value);
                setPage(1);
              }}
            >
              {actionOptions.map((opt) => (
                <option key={opt.value || 'all'} value={opt.value}>
                  {opt.label}
                </option>
              ))}
            </select>

            <div className="audit-date-group">
              <label htmlFor="audit-from" className="audit-date-label">
                From
              </label>
              <input
                id="audit-from"
                type="date"
                className="audit-date-input"
                value={fromDate}
                onChange={(e) => {
                  setFromDate(e.target.value);
                  setPage(1);
                }}
              />
            </div>

            <div className="audit-date-group">
              <label htmlFor="audit-to" className="audit-date-label">
                To
              </label>
              <input
                id="audit-to"
                type="date"
                className="audit-date-input"
                value={toDate}
                onChange={(e) => {
                  setToDate(e.target.value);
                  setPage(1);
                }}
              />
            </div>

            {hasActiveFilters && (
              <button
                type="button"
                className="btn btn-secondary btn-sm"
                onClick={clearFilters}
              >
                Clear
              </button>
            )}

            <button
              type="button"
              className="btn btn-secondary btn-sm audit-export-btn"
              disabled={loading || exporting || !data || data.pagination.total === 0}
              onClick={handleExportCsv}
            >
              {exporting ? (
                <Loader2 size={14} className="spin" />
              ) : (
                <Download size={14} />
              )}
              <span>{exporting ? 'Exporting...' : 'Export CSV'}</span>
            </button>
          </div>

          {exportError && (
            <div className="audit-error-banner" role="alert">
              <div className="audit-error-left">
                <AlertCircle size={17} style={{ flexShrink: 0 }} />
                <span>{exportError}</span>
              </div>
              <button
                type="button"
                className="btn btn-secondary btn-sm"
                onClick={() => setExportError(null)}
              >
                Dismiss
              </button>
            </div>
          )}

          {/* Error State */}
          {error && (
            <div className="audit-error-banner" role="alert">
              <div className="audit-error-left">
                <AlertCircle size={17} style={{ flexShrink: 0 }} />
                <span>{error}</span>
              </div>
              <button
                type="button"
                className="btn btn-secondary btn-sm"
                onClick={loadLogs}
                disabled={loading}
              >
                Retry
              </button>
            </div>
          )}

          {/* Loading / Empty / Data Table */}
          {loading ? (
            <div className="audit-skeleton-stack">
              <div className="audit-skeleton" style={{ height: 38 }} />
              <div className="audit-skeleton" style={{ height: 48 }} />
              <div className="audit-skeleton" style={{ height: 48 }} />
              <div className="audit-skeleton" style={{ height: 48 }} />
              <div className="audit-skeleton" style={{ height: 48 }} />
            </div>
          ) : error ? null : !data || data.items.length === 0 ? (
            <div className="audit-empty">
              <Activity size={24} />
              <p className="audit-empty-title">No audit logs found</p>
              {hasActiveFilters && (
                <button
                  type="button"
                  className="btn btn-secondary btn-sm"
                  onClick={clearFilters}
                >
                  Clear filters
                </button>
              )}
            </div>
          ) : (
            <>
              <div className="table-wrap">
                <table>
                  <thead>
                    <tr>
                      <th>Timestamp</th>
                      <th>Actor</th>
                      <th>Action</th>
                      <th>Target</th>
                      <th>Result</th>
                    </tr>
                  </thead>
                  <tbody>
                    {data.items.map((entry) => {
                      const result = resolveResult(entry);
                      const targetLabel = entry.resourceType
                        ? entry.resourceId !== undefined &&
                          entry.resourceId !== null
                          ? `${entry.resourceType} #${entry.resourceId}`
                          : entry.resourceType
                        : '—';
                      return (
                        <tr
                          key={entry.id}
                          className="audit-row-clickable"
                          onClick={() => setSelectedEntry(entry)}
                        >
                          <td className="audit-mono" title={entry.createdAt}>
                            {formatDateTime(entry.createdAt)}
                          </td>
                          <td>
                            <div className="audit-actor-name">
                              {entry.actorName ||
                                (entry.actorUserId
                                  ? `User #${entry.actorUserId}`
                                  : 'System')}
                            </div>
                            {entry.actorEmail && (
                              <div className="audit-actor-email">
                                {entry.actorEmail}
                              </div>
                            )}
                          </td>
                          <td>
                            <span className="audit-action-pill">
                              {entry.action}
                            </span>
                          </td>
                          <td className="audit-mono">{targetLabel}</td>
                          <td>
                            <span className={`badge badge-${result.tone}`}>
                              {result.label}
                            </span>
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>

              <div className="audit-pagination">
                <span className="audit-mono">
                  Page {data.pagination.page} of{' '}
                  {Math.max(1, data.pagination.totalPages)} ·{' '}
                  {data.pagination.total} total
                </span>
                <div className="audit-pagination-actions">
                  <button
                    type="button"
                    className="btn btn-secondary btn-sm"
                    disabled={page <= 1}
                    onClick={() => setPage((p) => Math.max(1, p - 1))}
                  >
                    <ChevronLeft size={14} />
                    <span>Previous</span>
                  </button>
                  <button
                    type="button"
                    className="btn btn-secondary btn-sm"
                    disabled={page >= data.pagination.totalPages}
                    onClick={() => setPage((p) => p + 1)}
                  >
                    <span>Next</span>
                    <ChevronRight size={14} />
                  </button>
                </div>
              </div>
            </>
          )}
        </section>
      </div>

      {/* Audit Event Detail Modal */}
      {selectedEntry && (
        <div
          className="modal-backdrop"
          role="dialog"
          aria-modal="true"
          aria-label="Audit Event Details"
          onClick={(e) => {
            if (e.target === e.currentTarget) setSelectedEntry(null);
          }}
        >
          <div className="modal-box audit-modal-box">
            <div className="audit-modal-header">
              <div>
                <h3 className="audit-modal-title">Audit Event #{selectedEntry.id}</h3>
                <div className="audit-actor-email" style={{ marginTop: 2 }}>
                  {selectedEntry.createdAt}
                </div>
              </div>
              <button
                type="button"
                className="audit-modal-close"
                aria-label="Close audit detail modal"
                onClick={() => setSelectedEntry(null)}
              >
                <X size={16} />
              </button>
            </div>

            <div className="audit-detail-grid">
              <div className="meta-item">
                <span className="meta-label">Action</span>
                <span className="meta-value">
                  <span className="audit-action-pill">
                    {selectedEntry.action}
                  </span>
                </span>
              </div>
              <div className="meta-item">
                <span className="meta-label">Result</span>
                <span className="meta-value">
                  <span
                    className={`badge badge-${resolveResult(selectedEntry).tone}`}
                  >
                    {resolveResult(selectedEntry).label}
                  </span>
                </span>
              </div>
              <div className="meta-item">
                <span className="meta-label">Actor</span>
                <span className="meta-value">
                  {selectedEntry.actorName ||
                    selectedEntry.actorEmail ||
                    'System'}
                </span>
              </div>
              <div className="meta-item">
                <span className="meta-label">IP Address</span>
                <span className="meta-value">
                  {selectedEntry.ipAddress || '—'}
                </span>
              </div>
              {selectedEntry.userAgent && (
                <div className="meta-item" style={{ gridColumn: '1 / -1' }}>
                  <span className="meta-label">User-Agent</span>
                  <span className="meta-value">{selectedEntry.userAgent}</span>
                </div>
              )}
            </div>

            <div className="field">
              <label>Event Payload</label>
              <pre className="audit-json-pre">
                {JSON.stringify(selectedEntry, null, 2)}
              </pre>
            </div>

            <div style={{ display: 'flex', justifyContent: 'flex-end' }}>
              <button
                type="button"
                className="btn btn-secondary btn-sm"
                onClick={() => setSelectedEntry(null)}
              >
                Close
              </button>
            </div>
          </div>
        </div>
      )}
    </AdminLayout>
  );
}
