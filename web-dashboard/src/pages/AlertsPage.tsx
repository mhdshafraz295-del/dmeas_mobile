import {
  AlertCircle,
  AlertTriangle,
  BellRing,
  CheckCircle2,
  ChevronDown,
  ChevronLeft,
  ChevronRight,
  ChevronUp,
  FileDown,
  Languages,
  Loader2,
  Plus,
  Search,
  Send,
  ShieldAlert,
  X,
} from 'lucide-react';
import { useCallback, useEffect, useState, type FormEvent } from 'react';
import { apiRequest, ApiRequestError } from '../api/client';
import { AdminLayout } from '../components/AdminLayout';
import { ConfirmModal } from '../components/ConfirmModal';
import '../styles/alerts.css';
import type { PaginationMeta } from '../types/api';
import { openOfficialAlertBulletinPdf } from '../utils/alertBulletin';

const SRI_LANKA_DISTRICTS = [
  'Ampara',
  'Anuradhapura',
  'Badulla',
  'Batticaloa',
  'Colombo',
  'Galle',
  'Gampaha',
  'Hambantota',
  'Jaffna',
  'Kalutara',
  'Kandy',
  'Kegalle',
  'Kilinochchi',
  'Kurunegala',
  'Mannar',
  'Matale',
  'Matara',
  'Monaragala',
  'Mullaitivu',
  'Nuwara Eliya',
  'Polonnaruwa',
  'Puttalam',
  'Ratnapura',
  'Trincomalee',
  'Vavuniya',
] as const;

type DisasterType =
  | 'flood'
  | 'landslide'
  | 'cyclone'
  | 'tsunami'
  | 'drought'
  | 'fire'
  | 'other';

type AlertSeverity = 'low' | 'moderate' | 'high' | 'critical';
type AlertStatus = 'active' | 'resolved' | 'cancelled';

interface EmergencyAlert {
  id: number;
  title: string;
  title_si?: string | null;
  title_ta?: string | null;
  message: string;
  message_si?: string | null;
  message_ta?: string | null;
  disasterType: DisasterType;
  severity: AlertSeverity;
  targetDistricts: string[];
  status: AlertStatus;
  createdBy: number;
  createdByName: string | null;
  createdByEmail: string | null;
  createdAt: string;
  resolvedAt: string | null;
  resolvedBy: number | null;
  resolvedByName: string | null;
  resolvedByEmail: string | null;
}

interface AlertsListResponse {
  items: EmergencyAlert[];
  pagination: PaginationMeta;
  summary: {
    activeCount: number;
    criticalCount: number;
    resolvedCount: number;
  };
}

interface CreateAlertResponse {
  alert: EmergencyAlert;
  emailDelivery: {
    configured: boolean;
    targetedCount: number;
    queued: boolean;
  };
}

const DISASTER_OPTIONS: Array<{ value: DisasterType; label: string }> = [
  { value: 'flood', label: 'Flood' },
  { value: 'landslide', label: 'Landslide' },
  { value: 'cyclone', label: 'Cyclone' },
  { value: 'tsunami', label: 'Tsunami' },
  { value: 'drought', label: 'Drought' },
  { value: 'fire', label: 'Fire' },
  { value: 'other', label: 'Other' },
];

function formatDateTime(value: string | null): string {
  if (!value) return '—';
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return '—';
  return date.toLocaleString(undefined, {
    year: 'numeric',
    month: 'short',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
  });
}

function summarizeDistricts(districts: string[]): string {
  if (districts.includes('ALL')) return 'All Districts';
  if (districts.length <= 2) return districts.join(', ');
  return `${districts.slice(0, 2).join(', ')} +${districts.length - 2} more`;
}

export function AlertsPage() {
  const [search, setSearch] = useState('');
  const [statusFilter, setStatusFilter] = useState<'' | AlertStatus>('');
  const [severityFilter, setSeverityFilter] = useState<'' | AlertSeverity>('');
  const [districtFilter, setDistrictFilter] = useState('');
  const [page, setPage] = useState(1);

  const [data, setData] = useState<AlertsListResponse | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [feedback, setFeedback] = useState<{
    tone: 'success' | 'warning' | 'error';
    text: string;
  } | null>(null);

  // Send Alert Composer Modal
  const [composerOpen, setComposerOpen] = useState(false);
  const [title, setTitle] = useState('');
  const [disasterType, setDisasterType] = useState<DisasterType>('flood');
  const [severity, setSeverity] = useState<AlertSeverity>('high');
  const [nationalBroadcast, setNationalBroadcast] = useState(false);
  const [selectedDistricts, setSelectedDistricts] = useState<string[]>([]);
  const [message, setMessage] = useState('');
  const [showTranslations, setShowTranslations] = useState(false);
  const [translationTab, setTranslationTab] = useState<'si' | 'ta'>('si');
  const [titleSi, setTitleSi] = useState('');
  const [messageSi, setMessageSi] = useState('');
  const [titleTa, setTitleTa] = useState('');
  const [messageTa, setMessageTa] = useState('');
  const [composerError, setComposerError] = useState<string | null>(null);
  const [confirmHighRisk, setConfirmHighRisk] = useState(false);
  const [sending, setSending] = useState(false);

  // View Detail Modal
  const [selectedAlert, setSelectedAlert] = useState<EmergencyAlert | null>(
    null
  );

  // Resolve / Cancel Confirmation Modal
  const [pendingStatusAction, setPendingStatusAction] = useState<{
    alert: EmergencyAlert;
    nextStatus: 'resolved' | 'cancelled';
  } | null>(null);
  const [statusBusy, setStatusBusy] = useState(false);

  const loadAlerts = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const params = new URLSearchParams({
        page: String(page),
        limit: '15',
      });
      if (search.trim()) params.set('search', search.trim());
      if (statusFilter) params.set('status', statusFilter);
      if (severityFilter) params.set('severity', severityFilter);
      if (districtFilter) params.set('district', districtFilter);

      const res = await apiRequest<AlertsListResponse>(
        `/api/alerts?${params.toString()}`
      );
      setData(res.data);

      setSelectedAlert((prev) => {
        if (!prev) return null;
        return res.data.items.find((a) => a.id === prev.id) ?? prev;
      });
    } catch (err) {
      setError(
        err instanceof ApiRequestError
          ? err.message
          : 'Failed to load emergency alerts.'
      );
    } finally {
      setLoading(false);
    }
  }, [districtFilter, page, search, severityFilter, statusFilter]);

  useEffect(() => {
    loadAlerts();
  }, [loadAlerts]);

  useEffect(() => {
    const onKeyDown = (e: globalThis.KeyboardEvent) => {
      if (e.key !== 'Escape') return;
      if (composerOpen && !sending) {
        setComposerOpen(false);
      } else if (pendingStatusAction && !statusBusy) {
        setPendingStatusAction(null);
      } else if (selectedAlert) {
        setSelectedAlert(null);
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [composerOpen, sending, pendingStatusAction, statusBusy, selectedAlert]);

  const hasActiveFilters = Boolean(
    search.trim() || statusFilter || severityFilter || districtFilter
  );

  const clearFilters = () => {
    setSearch('');
    setStatusFilter('');
    setSeverityFilter('');
    setDistrictFilter('');
    setPage(1);
  };

  const openComposer = () => {
    setTitle('');
    setDisasterType('flood');
    setSeverity('high');
    setNationalBroadcast(false);
    setSelectedDistricts([]);
    setMessage('');
    setShowTranslations(false);
    setTranslationTab('si');
    setTitleSi('');
    setMessageSi('');
    setTitleTa('');
    setMessageTa('');
    setComposerError(null);
    setConfirmHighRisk(false);
    setComposerOpen(true);
  };

  const toggleDistrict = (district: string) => {
    setSelectedDistricts((prev) =>
      prev.includes(district)
        ? prev.filter((d) => d !== district)
        : [...prev, district]
    );
    setConfirmHighRisk(false);
  };

  const submitAlert = async () => {
    setSending(true);
    setComposerError(null);
    try {
      const target_districts = nationalBroadcast ? ['ALL'] : selectedDistricts;
      const body: Record<string, unknown> = {
        title: title.trim(),
        message: message.trim(),
        disaster_type: disasterType,
        severity,
        target_districts,
      };
      if (titleSi.trim()) body.title_si = titleSi.trim();
      if (messageSi.trim()) body.message_si = messageSi.trim();
      if (titleTa.trim()) body.title_ta = titleTa.trim();
      if (messageTa.trim()) body.message_ta = messageTa.trim();

      const res = await apiRequest<CreateAlertResponse>('/api/alerts', {
        method: 'POST',
        body,
      });
      setComposerOpen(false);
      setConfirmHighRisk(false);
      setFeedback({
        tone: res.data.emailDelivery.configured ? 'success' : 'warning',
        text: res.message,
      });
      await loadAlerts();
    } catch (err) {
      setConfirmHighRisk(false);
      setComposerError(
        err instanceof ApiRequestError
          ? err.message
          : 'Unable to send emergency alert.'
      );
    } finally {
      setSending(false);
    }
  };

  const handleComposerSubmit = async (e: FormEvent) => {
    e.preventDefault();
    setComposerError(null);

    if (title.trim().length < 3) {
      setComposerError('Alert title must be at least 3 characters.');
      return;
    }
    if (!nationalBroadcast && selectedDistricts.length === 0) {
      setComposerError(
        'Select at least one target district or enable National Broadcast.'
      );
      return;
    }
    if (message.trim().length < 10) {
      setComposerError('Alert message must be at least 10 characters.');
      return;
    }

    const requiresSafetyConfirmation =
      severity === 'critical' || nationalBroadcast;
    if (requiresSafetyConfirmation && !confirmHighRisk) {
      setConfirmHighRisk(true);
      return;
    }

    await submitAlert();
  };

  const confirmStatusUpdate = async () => {
    if (!pendingStatusAction) return;
    setStatusBusy(true);
    setFeedback(null);
    try {
      const res = await apiRequest<{ alert: EmergencyAlert }>(
        `/api/alerts/${pendingStatusAction.alert.id}/status`,
        {
          method: 'PATCH',
          body: { status: pendingStatusAction.nextStatus },
        }
      );
      setPendingStatusAction(null);
      setFeedback({ tone: 'success', text: res.message });
      setSelectedAlert((prev) =>
        prev && prev.id === res.data.alert.id ? res.data.alert : prev
      );
      await loadAlerts();
    } catch (err) {
      setPendingStatusAction(null);
      setFeedback({
        tone: 'error',
        text:
          err instanceof ApiRequestError
            ? err.message
            : 'Unable to update alert status.',
      });
    } finally {
      setStatusBusy(false);
    }
  };

  const handleDownloadBulletin = (alert: EmergencyAlert) => {
    const opened = openOfficialAlertBulletinPdf(alert);
    if (!opened) {
      setFeedback({
        tone: 'error',
        text: 'Pop-up blocked. Allow pop-ups for this site to print or save the PDF bulletin.',
      });
    }
  };

  return (
    <AdminLayout
      title="Emergency Alerts"
      onRefresh={loadAlerts}
      refreshing={loading}
    >
      <div className="alerts-root">
        {feedback && (
          <div className={`banner banner-${feedback.tone}`} role="status">
            {feedback.tone === 'success' ? (
              <CheckCircle2 size={17} style={{ flexShrink: 0 }} />
            ) : (
              <AlertCircle size={17} style={{ flexShrink: 0 }} />
            )}
            <span>{feedback.text}</span>
          </div>
        )}

        {/* Compact 3-Card KPI Strip */}
        <section className="alerts-kpi-grid" aria-label="Alert summary">
          <div className="alerts-kpi-card">
            <div>
              <div className="alerts-kpi-label">Active Alerts</div>
              {loading ? (
                <div
                  className="alerts-skeleton"
                  style={{ width: 52, height: 32, marginTop: 6 }}
                />
              ) : (
                <div className="alerts-kpi-value">
                  {data ? data.summary.activeCount : '—'}
                </div>
              )}
            </div>
            <div className="alerts-kpi-icon active">
              <BellRing size={20} />
            </div>
          </div>

          <div className="alerts-kpi-card">
            <div>
              <div className="alerts-kpi-label">Critical Active</div>
              {loading ? (
                <div
                  className="alerts-skeleton"
                  style={{ width: 52, height: 32, marginTop: 6 }}
                />
              ) : (
                <div className="alerts-kpi-value">
                  {data ? data.summary.criticalCount : '—'}
                </div>
              )}
            </div>
            <div className="alerts-kpi-icon critical">
              <ShieldAlert size={20} />
            </div>
          </div>

          <div className="alerts-kpi-card">
            <div>
              <div className="alerts-kpi-label">Resolved</div>
              {loading ? (
                <div
                  className="alerts-skeleton"
                  style={{ width: 52, height: 32, marginTop: 6 }}
                />
              ) : (
                <div className="alerts-kpi-value">
                  {data ? data.summary.resolvedCount : '—'}
                </div>
              )}
            </div>
            <div className="alerts-kpi-icon resolved">
              <CheckCircle2 size={20} />
            </div>
          </div>
        </section>

        {/* Main Table Card */}
        <section className="alerts-card">
          {/* Toolbar */}
          <div className="alerts-toolbar">
            <div className="alerts-search-wrap">
              <Search size={15} className="alerts-search-icon" />
              <input
                type="search"
                className="alerts-search-input"
                placeholder="Search alert title or message..."
                aria-label="Search alerts"
                value={search}
                onChange={(e) => {
                  setSearch(e.target.value);
                  setPage(1);
                }}
              />
            </div>

            <select
              aria-label="Filter by status"
              className="alerts-select"
              value={statusFilter}
              onChange={(e) => {
                setStatusFilter(e.target.value as '' | AlertStatus);
                setPage(1);
              }}
            >
              <option value="">All Statuses</option>
              <option value="active">Active</option>
              <option value="resolved">Resolved</option>
              <option value="cancelled">Cancelled</option>
            </select>

            <select
              aria-label="Filter by severity"
              className="alerts-select"
              value={severityFilter}
              onChange={(e) => {
                setSeverityFilter(e.target.value as '' | AlertSeverity);
                setPage(1);
              }}
            >
              <option value="">All Severities</option>
              <option value="critical">Critical</option>
              <option value="high">High</option>
              <option value="moderate">Moderate</option>
              <option value="low">Low</option>
            </select>

            <select
              aria-label="Filter by district"
              className="alerts-select"
              value={districtFilter}
              onChange={(e) => {
                setDistrictFilter(e.target.value);
                setPage(1);
              }}
            >
              <option value="">All Districts</option>
              {SRI_LANKA_DISTRICTS.map((d) => (
                <option key={d} value={d}>
                  {d}
                </option>
              ))}
            </select>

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
              className="btn btn-primary btn-sm alerts-send-btn"
              onClick={openComposer}
            >
              <Plus size={15} />
              <span>Send Alert</span>
            </button>
          </div>

          {/* Error State */}
          {error && (
            <div className="alerts-error-banner" role="alert">
              <div className="alerts-error-left">
                <AlertCircle size={17} style={{ flexShrink: 0 }} />
                <span>{error}</span>
              </div>
              <button
                type="button"
                className="btn btn-secondary btn-sm"
                onClick={loadAlerts}
                disabled={loading}
              >
                Retry
              </button>
            </div>
          )}

          {/* Loading / Empty / Table */}
          {loading ? (
            <div className="alerts-skeleton-stack">
              <div className="alerts-skeleton" style={{ height: 38 }} />
              <div className="alerts-skeleton" style={{ height: 54 }} />
              <div className="alerts-skeleton" style={{ height: 54 }} />
              <div className="alerts-skeleton" style={{ height: 54 }} />
            </div>
          ) : error ? null : !data || data.items.length === 0 ? (
            <div className="alerts-empty">
              <BellRing size={24} />
              <p className="alerts-empty-title">
                {hasActiveFilters
                  ? 'No matching alerts found'
                  : 'No emergency alerts issued yet'}
              </p>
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
                      <th>Alert</th>
                      <th>Type</th>
                      <th>Severity</th>
                      <th>Districts</th>
                      <th>Status</th>
                      <th>Issued</th>
                      <th style={{ textAlign: 'right' }}>Actions</th>
                    </tr>
                  </thead>
                  <tbody>
                    {data.items.map((alert) => (
                      <tr key={alert.id}>
                        <td className="alerts-title-cell">
                          <div
                            style={{
                              display: 'flex',
                              alignItems: 'center',
                              gap: 6,
                              flexWrap: 'wrap',
                            }}
                          >
                            <span className="alerts-row-title">
                              {alert.title}
                            </span>
                            {(alert.title_si || alert.message_si) && (
                              <span className="alerts-lang-badge">SI</span>
                            )}
                            {(alert.title_ta || alert.message_ta) && (
                              <span className="alerts-lang-badge">TA</span>
                            )}
                          </div>
                          <div className="alerts-row-preview">
                            {alert.message}
                          </div>
                        </td>
                        <td>
                          <span className="alerts-type-tag">
                            {alert.disasterType}
                          </span>
                        </td>
                        <td>
                          <span className={`sev-pill sev-${alert.severity}`}>
                            {alert.severity}
                          </span>
                        </td>
                        <td>{summarizeDistricts(alert.targetDistricts)}</td>
                        <td>
                          <span
                            className={`alert-status-pill alert-status-${alert.status}`}
                          >
                            {alert.status === 'active' && (
                              <span className="alert-status-dot" />
                            )}
                            <span>{alert.status}</span>
                          </span>
                        </td>
                        <td className="alerts-mono" title={alert.createdAt}>
                          {formatDateTime(alert.createdAt)}
                        </td>
                        <td style={{ textAlign: 'right' }}>
                          <div className="alerts-actions-cell">
                            <button
                              type="button"
                              className="btn btn-secondary btn-sm"
                              title="Download Official PDF Bulletin"
                              onClick={() => handleDownloadBulletin(alert)}
                            >
                              <FileDown size={13} />
                              <span>PDF</span>
                            </button>
                            <button
                              type="button"
                              className="btn btn-secondary btn-sm"
                              onClick={() => setSelectedAlert(alert)}
                            >
                              View
                            </button>
                            {alert.status === 'active' && (
                              <>
                                <button
                                  type="button"
                                  className="btn btn-sm alerts-btn-resolve"
                                  onClick={() =>
                                    setPendingStatusAction({
                                      alert,
                                      nextStatus: 'resolved',
                                    })
                                  }
                                >
                                  Resolve
                                </button>
                                <button
                                  type="button"
                                  className="btn btn-sm alerts-btn-cancel"
                                  onClick={() =>
                                    setPendingStatusAction({
                                      alert,
                                      nextStatus: 'cancelled',
                                    })
                                  }
                                >
                                  Cancel
                                </button>
                              </>
                            )}
                          </div>
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>

              <div className="alerts-pagination">
                <span className="alerts-mono">
                  Page {data.pagination.page} of{' '}
                  {Math.max(1, data.pagination.totalPages)} ·{' '}
                  {data.pagination.total} total
                </span>
                <div className="alerts-pagination-actions">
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

      {/* Send Alert Composer Modal */}
      {composerOpen && (
        <div
          className="modal-backdrop"
          role="dialog"
          aria-modal="true"
          aria-label="Send Emergency Alert"
          onClick={(e) => {
            if (e.target === e.currentTarget && !sending) {
              setComposerOpen(false);
            }
          }}
        >
          <div className="modal-box alerts-modal-box">
            <div className="alerts-modal-header">
              <h3 className="alerts-modal-title">Send Emergency Alert</h3>
              <button
                type="button"
                className="alerts-modal-close"
                aria-label="Close composer"
                disabled={sending}
                onClick={() => setComposerOpen(false)}
              >
                <X size={16} />
              </button>
            </div>

            {composerError && (
              <div className="banner banner-error" role="alert">
                <AlertCircle size={16} style={{ flexShrink: 0 }} />
                <span>{composerError}</span>
              </div>
            )}

            <form
              className="alerts-form"
              onSubmit={handleComposerSubmit}
              noValidate
            >
              <div className="field">
                <label htmlFor="alert-title">Alert Title</label>
                <input
                  id="alert-title"
                  type="text"
                  className="input"
                  maxLength={160}
                  placeholder="e.g., Flash Flood Warning — Kelani River Basin"
                  value={title}
                  onChange={(e) => {
                    setTitle(e.target.value);
                    setConfirmHighRisk(false);
                  }}
                  disabled={sending}
                  required
                />
              </div>

              <div className="alerts-form-row">
                <div className="field">
                  <label htmlFor="alert-type">Disaster Type</label>
                  <select
                    id="alert-type"
                    className="select"
                    value={disasterType}
                    onChange={(e) =>
                      setDisasterType(e.target.value as DisasterType)
                    }
                    disabled={sending}
                  >
                    {DISASTER_OPTIONS.map((opt) => (
                      <option key={opt.value} value={opt.value}>
                        {opt.label}
                      </option>
                    ))}
                  </select>
                </div>

                <div className="field">
                  <label htmlFor="alert-severity">Severity</label>
                  <select
                    id="alert-severity"
                    className="select"
                    value={severity}
                    onChange={(e) => {
                      setSeverity(e.target.value as AlertSeverity);
                      setConfirmHighRisk(false);
                    }}
                    disabled={sending}
                  >
                    <option value="low">Low</option>
                    <option value="moderate">Moderate</option>
                    <option value="high">High</option>
                    <option value="critical">Critical</option>
                  </select>
                </div>
              </div>

              <div className="field">
                <label>Target Districts</label>
                <label className="alerts-national-toggle">
                  <input
                    type="checkbox"
                    checked={nationalBroadcast}
                    disabled={sending}
                    onChange={(e) => {
                      setNationalBroadcast(e.target.checked);
                      setConfirmHighRisk(false);
                    }}
                  />
                  <span>All Districts (National Broadcast)</span>
                </label>

                <div className="alerts-district-grid">
                  {SRI_LANKA_DISTRICTS.map((district) => (
                    <label
                      key={district}
                      className={`alerts-district-check ${
                        nationalBroadcast ? 'disabled' : ''
                      }`}
                    >
                      <input
                        type="checkbox"
                        checked={
                          nationalBroadcast ||
                          selectedDistricts.includes(district)
                        }
                        disabled={sending || nationalBroadcast}
                        onChange={() => toggleDistrict(district)}
                      />
                      <span>{district}</span>
                    </label>
                  ))}
                </div>
              </div>

              <div className="field">
                <label htmlFor="alert-message">Alert Message</label>
                <textarea
                  id="alert-message"
                  className="textarea"
                  rows={4}
                  maxLength={5000}
                  placeholder="Provide clear safety instructions, affected areas, and immediate actions..."
                  value={message}
                  onChange={(e) => {
                    setMessage(e.target.value);
                    setConfirmHighRisk(false);
                  }}
                  disabled={sending}
                  required
                />
                <div className="alerts-char-count">
                  {message.length} / 5000
                </div>
              </div>

              {/* Optional Collapsible Tri-Lingual Translations */}
              <button
                type="button"
                className="alerts-lang-toggle"
                onClick={() => setShowTranslations((v) => !v)}
              >
                <Languages size={14} />
                <span>Add Sinhala / Tamil Translation (Optional)</span>
                {showTranslations ? (
                  <ChevronUp size={14} />
                ) : (
                  <ChevronDown size={14} />
                )}
              </button>

              {showTranslations && (
                <div className="alerts-lang-panel">
                  <div className="alerts-lang-tabs" role="tablist">
                    <button
                      type="button"
                      role="tab"
                      aria-selected={translationTab === 'si'}
                      className={`alerts-lang-tab ${
                        translationTab === 'si' ? 'active' : ''
                      }`}
                      onClick={() => setTranslationTab('si')}
                    >
                      සිංහල (Sinhala)
                    </button>
                    <button
                      type="button"
                      role="tab"
                      aria-selected={translationTab === 'ta'}
                      className={`alerts-lang-tab ${
                        translationTab === 'ta' ? 'active' : ''
                      }`}
                      onClick={() => setTranslationTab('ta')}
                    >
                      தமிழ் (Tamil)
                    </button>
                  </div>

                  {translationTab === 'si' ? (
                    <>
                      <div className="field">
                        <label htmlFor="alert-title-si">
                          Alert Title (Sinhala)
                        </label>
                        <input
                          id="alert-title-si"
                          type="text"
                          className="input"
                          maxLength={160}
                          placeholder="සිංහල අනතුරු ඇඟවීමේ මාතෘකාව..."
                          value={titleSi}
                          onChange={(e) => setTitleSi(e.target.value)}
                          disabled={sending}
                        />
                      </div>
                      <div className="field">
                        <label htmlFor="alert-message-si">
                          Alert Message (Sinhala)
                        </label>
                        <textarea
                          id="alert-message-si"
                          className="textarea"
                          rows={3}
                          maxLength={5000}
                          placeholder="සිංහල ආරක්ෂක උපදෙස් ඇතුළත් කරන්න..."
                          value={messageSi}
                          onChange={(e) => setMessageSi(e.target.value)}
                          disabled={sending}
                        />
                      </div>
                    </>
                  ) : (
                    <>
                      <div className="field">
                        <label htmlFor="alert-title-ta">
                          Alert Title (Tamil)
                        </label>
                        <input
                          id="alert-title-ta"
                          type="text"
                          className="input"
                          maxLength={160}
                          placeholder="தமிழ் அவசர எச்சரிக்கை தலைப்பு..."
                          value={titleTa}
                          onChange={(e) => setTitleTa(e.target.value)}
                          disabled={sending}
                        />
                      </div>
                      <div className="field">
                        <label htmlFor="alert-message-ta">
                          Alert Message (Tamil)
                        </label>
                        <textarea
                          id="alert-message-ta"
                          className="textarea"
                          rows={3}
                          maxLength={5000}
                          placeholder="தமிழ் பாதுகாப்பு வழிமுறைகளை உள்ளிடவும்..."
                          value={messageTa}
                          onChange={(e) => setMessageTa(e.target.value)}
                          disabled={sending}
                        />
                      </div>
                    </>
                  )}
                </div>
              )}

              {confirmHighRisk && (
                <div className="alerts-confirm-box" role="alert">
                  <div className="alerts-confirm-title">
                    <AlertTriangle size={16} />
                    <span>Confirm High-Impact Broadcast</span>
                  </div>
                  <div style={{ fontSize: 13, color: 'var(--text)' }}>
                    You are about to issue a{' '}
                    <strong>{severity.toUpperCase()}</strong> alert targeting{' '}
                    <strong>
                      {nationalBroadcast
                        ? 'ALL Sri Lankan districts'
                        : `${selectedDistricts.length} district(s)`}
                    </strong>{' '}
                    and dispatch live email notifications to active users. Click{' '}
                    <strong>Confirm &amp; Broadcast</strong> to proceed.
                  </div>
                </div>
              )}

              <div
                style={{
                  display: 'flex',
                  justifyContent: 'flex-end',
                  gap: 8,
                  paddingTop: 4,
                }}
              >
                <button
                  type="button"
                  className="btn btn-secondary btn-sm"
                  disabled={sending}
                  onClick={() => {
                    if (confirmHighRisk) {
                      setConfirmHighRisk(false);
                    } else {
                      setComposerOpen(false);
                    }
                  }}
                >
                  {confirmHighRisk ? 'Back' : 'Cancel'}
                </button>
                <button
                  type="submit"
                  className={`btn btn-sm ${
                    confirmHighRisk ? 'btn-danger' : 'btn-primary'
                  }`}
                  disabled={sending}
                >
                  {sending ? (
                    <Loader2 size={14} className="spin" />
                  ) : (
                    <Send size={14} />
                  )}
                  <span>
                    {sending
                      ? 'Sending...'
                      : confirmHighRisk
                        ? 'Confirm & Broadcast'
                        : 'Send Alert'}
                  </span>
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* View Alert Detail Modal */}
      {selectedAlert && (
        <div
          className="modal-backdrop"
          role="dialog"
          aria-modal="true"
          aria-label="Emergency Alert Details"
          onClick={(e) => {
            if (e.target === e.currentTarget) setSelectedAlert(null);
          }}
        >
          <div className="modal-box alerts-modal-box">
            <div className="alerts-modal-header">
              <div>
                <h3 className="alerts-modal-title">{selectedAlert.title}</h3>
                <div
                  style={{
                    display: 'flex',
                    alignItems: 'center',
                    gap: 8,
                    marginTop: 6,
                    flexWrap: 'wrap',
                  }}
                >
                  <span className={`sev-pill sev-${selectedAlert.severity}`}>
                    {selectedAlert.severity}
                  </span>
                  <span
                    className={`alert-status-pill alert-status-${selectedAlert.status}`}
                  >
                    {selectedAlert.status === 'active' && (
                      <span className="alert-status-dot" />
                    )}
                    <span>{selectedAlert.status}</span>
                  </span>
                  <span className="alerts-type-tag">
                    {selectedAlert.disasterType}
                  </span>
                </div>
              </div>
              <button
                type="button"
                className="alerts-modal-close"
                aria-label="Close alert details"
                onClick={() => setSelectedAlert(null)}
              >
                <X size={16} />
              </button>
            </div>

            <div className="alerts-detail-message">{selectedAlert.message}</div>

            {(selectedAlert.title_si || selectedAlert.message_si) && (
              <div className="alerts-translation-box">
                <span className="alerts-translation-label">සිංහල (SINHALA)</span>
                {selectedAlert.title_si && (
                  <div className="alerts-translation-title">
                    {selectedAlert.title_si}
                  </div>
                )}
                {selectedAlert.message_si && (
                  <div className="alerts-translation-body">
                    {selectedAlert.message_si}
                  </div>
                )}
              </div>
            )}

            {(selectedAlert.title_ta || selectedAlert.message_ta) && (
              <div className="alerts-translation-box">
                <span className="alerts-translation-label">தமிழ் (TAMIL)</span>
                {selectedAlert.title_ta && (
                  <div className="alerts-translation-title">
                    {selectedAlert.title_ta}
                  </div>
                )}
                {selectedAlert.message_ta && (
                  <div className="alerts-translation-body">
                    {selectedAlert.message_ta}
                  </div>
                )}
              </div>
            )}

            <div className="field">
              <label>Target Districts</label>
              <div className="alerts-district-tags">
                {selectedAlert.targetDistricts.includes('ALL') ? (
                  <span className="alerts-district-tag">
                    All Districts (National Broadcast)
                  </span>
                ) : (
                  selectedAlert.targetDistricts.map((d) => (
                    <span key={d} className="alerts-district-tag">
                      {d}
                    </span>
                  ))
                )}
              </div>
            </div>

            <div className="detail-grid">
              <div className="meta-item">
                <span className="meta-label">Issued By</span>
                <span className="meta-value">
                  {selectedAlert.createdByName || '—'}
                </span>
                {selectedAlert.createdByEmail && (
                  <span className="alerts-mono">
                    {selectedAlert.createdByEmail}
                  </span>
                )}
              </div>
              <div className="meta-item">
                <span className="meta-label">Issued At</span>
                <span className="meta-value">
                  {formatDateTime(selectedAlert.createdAt)}
                </span>
              </div>
              {selectedAlert.resolvedAt && (
                <>
                  <div className="meta-item">
                    <span className="meta-label">
                      {selectedAlert.status === 'cancelled'
                        ? 'Cancelled By'
                        : 'Resolved By'}
                    </span>
                    <span className="meta-value">
                      {selectedAlert.resolvedByName || '—'}
                    </span>
                  </div>
                  <div className="meta-item">
                    <span className="meta-label">
                      {selectedAlert.status === 'cancelled'
                        ? 'Cancelled At'
                        : 'Resolved At'}
                    </span>
                    <span className="meta-value">
                      {formatDateTime(selectedAlert.resolvedAt)}
                    </span>
                  </div>
                </>
              )}
            </div>

            <div
              style={{
                display: 'flex',
                justifyContent: 'space-between',
                alignItems: 'center',
                gap: 8,
                paddingTop: 10,
                borderTop: '1px solid var(--border)',
              }}
            >
              <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
                <button
                  type="button"
                  className="btn btn-primary btn-sm"
                  onClick={() => handleDownloadBulletin(selectedAlert)}
                >
                  <FileDown size={14} />
                  <span>Download Bulletin (PDF)</span>
                </button>
                {selectedAlert.status === 'active' && (
                  <>
                    <button
                      type="button"
                      className="btn btn-sm alerts-btn-resolve"
                      onClick={() =>
                        setPendingStatusAction({
                          alert: selectedAlert,
                          nextStatus: 'resolved',
                        })
                      }
                    >
                      Resolve
                    </button>
                    <button
                      type="button"
                      className="btn btn-sm alerts-btn-cancel"
                      onClick={() =>
                        setPendingStatusAction({
                          alert: selectedAlert,
                          nextStatus: 'cancelled',
                        })
                      }
                    >
                      Cancel Alert
                    </button>
                  </>
                )}
              </div>
              <button
                type="button"
                className="btn btn-secondary btn-sm"
                onClick={() => setSelectedAlert(null)}
              >
                Close
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Resolve / Cancel Confirmation Modal */}
      <ConfirmModal
        open={pendingStatusAction !== null}
        title={
          pendingStatusAction?.nextStatus === 'resolved'
            ? 'Resolve Emergency Alert'
            : 'Cancel Emergency Alert'
        }
        confirmLabel={
          statusBusy
            ? 'Updating...'
            : pendingStatusAction?.nextStatus === 'resolved'
              ? 'Mark Resolved'
              : 'Cancel Alert'
        }
        danger={pendingStatusAction?.nextStatus === 'cancelled'}
        loading={statusBusy}
        onCancel={() => setPendingStatusAction(null)}
        onConfirm={confirmStatusUpdate}
      >
        <p style={{ margin: 0, fontSize: 14, color: 'var(--text-muted)' }}>
          {pendingStatusAction?.nextStatus === 'resolved'
            ? 'Mark this emergency alert as resolved? '
            : 'Cancel this active emergency alert? '}
          <strong>{pendingStatusAction?.alert.title}</strong>
        </p>
      </ConfirmModal>
    </AdminLayout>
  );
}
