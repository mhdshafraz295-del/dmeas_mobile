import {
  AlertCircle,
  CheckCircle2,
  ChevronLeft,
  ChevronRight,
  Download,
  ExternalLink,
  FileText,
  Inbox,
  Mail,
  Search,
  X,
  XCircle,
} from 'lucide-react';
import { useCallback, useEffect, useState } from 'react';
import { Link, useSearchParams } from 'react-router-dom';
import {
  apiRequest,
  ApiRequestError,
  downloadAuthorizedDocument,
} from '../api/client';
import { AdminLayout } from '../components/AdminLayout';
import { StatusBadge } from '../components/StatusBadge';
import '../styles/applications.css';
import type {
  OfficerApplicationDetailResponse,
  OfficerApplicationStatus,
  OfficerApplicationSummary,
  PaginatedResponse,
  ProofDocumentMetadata,
} from '../types/api';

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

type StatusTabValue = '' | 'pending_review' | 'approved' | 'rejected';

const STATUS_TABS: Array<{ value: StatusTabValue; label: string }> = [
  { value: '', label: 'All' },
  { value: 'pending_review', label: 'Pending Review' },
  { value: 'approved', label: 'Approved' },
  { value: 'rejected', label: 'Rejected' },
];

interface StatusCounts {
  all: number | null;
  pending_review: number | null;
  approved: number | null;
  rejected: number | null;
}

function normalizeStatusParam(raw: string | null): StatusTabValue {
  if (!raw) return '';
  if (raw === 'pending' || raw === 'pending_review') return 'pending_review';
  if (raw === 'approved') return 'approved';
  if (raw === 'rejected') return 'rejected';
  return '';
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

function formatBytes(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
}

export function OfficerApplicationsPage() {
  const [searchParams, setSearchParams] = useSearchParams();

  const [status, setStatus] = useState<StatusTabValue>(() =>
    normalizeStatusParam(searchParams.get('status'))
  );
  const [district, setDistrict] = useState<string>(
    () => searchParams.get('district') || ''
  );
  const [search, setSearch] = useState<string>(
    () => searchParams.get('search') || ''
  );
  const [page, setPage] = useState(1);

  const [data, setData] =
    useState<PaginatedResponse<OfficerApplicationSummary> | null>(null);
  const [counts, setCounts] = useState<StatusCounts>({
    all: null,
    pending_review: null,
    approved: null,
    rejected: null,
  });
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  // Review Drawer State
  const [selectedId, setSelectedId] = useState<number | null>(null);
  const [detail, setDetail] = useState<OfficerApplicationDetailResponse | null>(
    null
  );
  const [detailLoading, setDetailLoading] = useState(false);
  const [detailError, setDetailError] = useState<string | null>(null);
  const [downloadingId, setDownloadingId] = useState<number | null>(null);
  const [previewingId, setPreviewingId] = useState<number | null>(null);
  const [actionMode, setActionMode] = useState<'none' | 'approve' | 'reject'>(
    'none'
  );
  const [rejectionReason, setRejectionReason] = useState('');
  const [actionBusy, setActionBusy] = useState(false);
  const [feedback, setFeedback] = useState<{
    tone: 'success' | 'warning' | 'error';
    text: string;
  } | null>(null);

  // Keep status synced if user navigates via Dashboard KPI links
  useEffect(() => {
    const paramStatus = normalizeStatusParam(searchParams.get('status'));
    setStatus(paramStatus);
  }, [searchParams]);

  const loadCounts = useCallback(async () => {
    const [allRes, pendingRes, approvedRes, rejectedRes] =
      await Promise.allSettled([
        apiRequest<PaginatedResponse<OfficerApplicationSummary>>(
          '/api/admin/officer-applications?limit=1&page=1'
        ),
        apiRequest<PaginatedResponse<OfficerApplicationSummary>>(
          '/api/admin/officer-applications?status=pending_review&limit=1&page=1'
        ),
        apiRequest<PaginatedResponse<OfficerApplicationSummary>>(
          '/api/admin/officer-applications?status=approved&limit=1&page=1'
        ),
        apiRequest<PaginatedResponse<OfficerApplicationSummary>>(
          '/api/admin/officer-applications?status=rejected&limit=1&page=1'
        ),
      ]);

    setCounts({
      all:
        allRes.status === 'fulfilled'
          ? allRes.value.data.pagination.total
          : null,
      pending_review:
        pendingRes.status === 'fulfilled'
          ? pendingRes.value.data.pagination.total
          : null,
      approved:
        approvedRes.status === 'fulfilled'
          ? approvedRes.value.data.pagination.total
          : null,
      rejected:
        rejectedRes.status === 'fulfilled'
          ? rejectedRes.value.data.pagination.total
          : null,
    });
  }, []);

  const loadApplications = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const params = new URLSearchParams({
        page: String(page),
        limit: '15',
      });
      if (status) params.set('status', status);
      if (district) params.set('district', district);
      if (search.trim()) params.set('search', search.trim());

      const res = await apiRequest<PaginatedResponse<OfficerApplicationSummary>>(
        `/api/admin/officer-applications?${params.toString()}`
      );
      setData(res.data);
    } catch (err) {
      setError(
        err instanceof ApiRequestError
          ? err.message
          : 'Failed to load officer applications.'
      );
    } finally {
      setLoading(false);
    }
  }, [district, page, search, status]);

  const refreshAll = useCallback(async () => {
    await Promise.allSettled([loadApplications(), loadCounts()]);
  }, [loadApplications, loadCounts]);

  useEffect(() => {
    loadApplications();
  }, [loadApplications]);

  useEffect(() => {
    loadCounts();
  }, [loadCounts]);

  const loadDetail = useCallback(async (id: number) => {
    setDetailLoading(true);
    setDetailError(null);
    try {
      const res = await apiRequest<OfficerApplicationDetailResponse>(
        `/api/admin/officer-applications/${id}`
      );
      setDetail(res.data);
    } catch (err) {
      setDetailError(
        err instanceof ApiRequestError
          ? err.message
          : 'Failed to load application details.'
      );
    } finally {
      setDetailLoading(false);
    }
  }, []);

  useEffect(() => {
    if (selectedId === null) return;
    setActionMode('none');
    setRejectionReason('');
    setFeedback(null);
    loadDetail(selectedId);
  }, [selectedId, loadDetail]);

  useEffect(() => {
    if (selectedId === null) return;
    const onKeyDown = (e: globalThis.KeyboardEvent) => {
      if (e.key === 'Escape' && !actionBusy) setSelectedId(null);
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [selectedId, actionBusy]);

  const selectStatusTab = (nextStatus: StatusTabValue) => {
    setStatus(nextStatus);
    setPage(1);
    const nextParams = new URLSearchParams(searchParams);
    if (nextStatus) {
      nextParams.set('status', nextStatus);
    } else {
      nextParams.delete('status');
    }
    setSearchParams(nextParams, { replace: true });
  };

  const clearFilters = () => {
    setStatus('');
    setDistrict('');
    setSearch('');
    setPage(1);
    setSearchParams({}, { replace: true });
  };

  const hasActiveFilters = Boolean(status || district || search.trim());

  const handleDownloadDocument = async (doc: ProofDocumentMetadata) => {
    if (selectedId === null) return;
    setDownloadingId(doc.id);
    setFeedback(null);
    try {
      const { blob } = await downloadAuthorizedDocument(selectedId, doc.id);
      const url = URL.createObjectURL(blob);
      const anchor = document.createElement('a');
      anchor.href = url;
      anchor.download = doc.originalFilename;
      document.body.appendChild(anchor);
      anchor.click();
      anchor.remove();
      URL.revokeObjectURL(url);
    } catch (err) {
      setFeedback({
        tone: 'error',
        text:
          err instanceof ApiRequestError
            ? err.message
            : 'Unable to download document.',
      });
    } finally {
      setDownloadingId(null);
    }
  };

  const handlePreviewDocument = async (doc: ProofDocumentMetadata) => {
    if (selectedId === null) return;
    setPreviewingId(doc.id);
    setFeedback(null);
    try {
      const { blob } = await downloadAuthorizedDocument(selectedId, doc.id);
      const url = URL.createObjectURL(blob);
      window.open(url, '_blank', 'noopener,noreferrer');
      window.setTimeout(() => URL.revokeObjectURL(url), 60_000);
    } catch (err) {
      setFeedback({
        tone: 'error',
        text:
          err instanceof ApiRequestError
            ? err.message
            : 'Unable to preview document.',
      });
    } finally {
      setPreviewingId(null);
    }
  };

  const handleApprove = async () => {
    if (selectedId === null) return;
    setActionBusy(true);
    setFeedback(null);
    try {
      const res = await apiRequest<{
        activationEmailSent: boolean;
        emailErrorCode: string | null;
      }>(`/api/admin/officer-applications/${selectedId}/review`, {
        method: 'PATCH',
        body: { decision: 'approve' },
      });
      setActionMode('none');
      setFeedback({
        tone: res.data.activationEmailSent ? 'success' : 'warning',
        text: res.message,
      });
      await Promise.allSettled([loadDetail(selectedId), refreshAll()]);
    } catch (err) {
      setFeedback({
        tone: 'error',
        text:
          err instanceof ApiRequestError ? err.message : 'Approval failed.',
      });
    } finally {
      setActionBusy(false);
    }
  };

  const handleReject = async () => {
    if (selectedId === null || rejectionReason.trim().length < 5) return;
    setActionBusy(true);
    setFeedback(null);
    try {
      const res = await apiRequest(
        `/api/admin/officer-applications/${selectedId}/review`,
        {
          method: 'PATCH',
          body: { decision: 'reject', rejectionReason: rejectionReason.trim() },
        }
      );
      setActionMode('none');
      setRejectionReason('');
      setFeedback({ tone: 'success', text: res.message });
      await Promise.allSettled([loadDetail(selectedId), refreshAll()]);
    } catch (err) {
      setFeedback({
        tone: 'error',
        text:
          err instanceof ApiRequestError ? err.message : 'Rejection failed.',
      });
    } finally {
      setActionBusy(false);
    }
  };

  const handleResendActivation = async () => {
    if (selectedId === null) return;
    setActionBusy(true);
    setFeedback(null);
    try {
      const res = await apiRequest(
        `/api/admin/officer-applications/${selectedId}/resend-activation`,
        { method: 'POST' }
      );
      setFeedback({ tone: 'success', text: res.message });
    } catch (err) {
      setFeedback({
        tone: 'error',
        text:
          err instanceof ApiRequestError
            ? err.message
            : 'Unable to resend activation email.',
      });
    } finally {
      setActionBusy(false);
    }
  };

  const getTabCount = (tab: StatusTabValue): number | null => {
    if (tab === '') return counts.all;
    return counts[tab];
  };

  const app = detail?.application ?? null;
  const canReview =
    app !== null &&
    (app.applicationStatus as OfficerApplicationStatus) === 'pending_review';

  return (
    <AdminLayout
      title="Officer Applications"
      onRefresh={refreshAll}
      refreshing={loading}
    >
      <div className="apps-root">
        {/* Compact Status Filter Tabs */}
        <div
          className="apps-tabs"
          role="tablist"
          aria-label="Filter applications by status"
        >
          {STATUS_TABS.map((tab) => {
            const count = getTabCount(tab.value);
            const active = status === tab.value;
            return (
              <button
                key={tab.label}
                type="button"
                role="tab"
                aria-selected={active}
                className={`apps-tab ${active ? 'active' : ''}`}
                onClick={() => selectStatusTab(tab.value)}
              >
                <span>{tab.label}</span>
                {count !== null && (
                  <span className="apps-tab-count">{count}</span>
                )}
              </button>
            );
          })}
        </div>

        {/* Main Applications Card */}
        <section className="apps-card">
          {/* Toolbar */}
          <div className="apps-toolbar">
            <div className="apps-search-wrap">
              <Search size={15} className="apps-search-icon" />
              <input
                type="search"
                className="apps-search-input"
                placeholder="Search name, email, officer ID..."
                aria-label="Search applications"
                value={search}
                onChange={(e) => {
                  setSearch(e.target.value);
                  setPage(1);
                }}
              />
            </div>

            <select
              aria-label="Filter by district"
              className="apps-district-select"
              value={district}
              onChange={(e) => {
                setDistrict(e.target.value);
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
          </div>

          {/* Error State */}
          {error && (
            <div className="apps-error-banner" role="alert">
              <div className="apps-error-left">
                <AlertCircle size={17} style={{ flexShrink: 0 }} />
                <span>{error}</span>
              </div>
              <button
                type="button"
                className="btn btn-secondary btn-sm"
                onClick={refreshAll}
                disabled={loading}
              >
                Retry
              </button>
            </div>
          )}

          {/* Loading / Empty / Data Table */}
          {loading ? (
            <div className="apps-skeleton-stack">
              <div className="apps-skeleton" style={{ height: 38 }} />
              <div className="apps-skeleton" style={{ height: 50 }} />
              <div className="apps-skeleton" style={{ height: 50 }} />
              <div className="apps-skeleton" style={{ height: 50 }} />
            </div>
          ) : error ? null : !data || data.items.length === 0 ? (
            <div className="apps-empty">
              <Inbox size={24} />
              <p className="apps-empty-title">No applications found</p>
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
                      <th>Applicant</th>
                      <th>Officer ID</th>
                      <th>Department &amp; District</th>
                      <th>Submitted</th>
                      <th>Status</th>
                      <th />
                    </tr>
                  </thead>
                  <tbody>
                    {data.items.map((item) => (
                      <tr key={item.id}>
                        <td>
                          <div className="apps-cell-primary">
                            {item.fullName}
                          </div>
                          <div className="apps-cell-sub">{item.email}</div>
                        </td>
                        <td className="apps-mono">{item.officerId}</td>
                        <td>
                          <div>{item.department}</div>
                          <div className="apps-cell-sub">{item.district}</div>
                        </td>
                        <td className="apps-mono">
                          {formatDateShort(item.createdAt)}
                        </td>
                        <td>
                          <StatusBadge status={item.applicationStatus} />
                        </td>
                        <td style={{ textAlign: 'right' }}>
                          <button
                            type="button"
                            className="btn btn-primary btn-sm"
                            onClick={() => setSelectedId(item.id)}
                          >
                            Review
                          </button>
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>

              <div className="apps-pagination">
                <span className="apps-mono">
                  Page {data.pagination.page} of{' '}
                  {Math.max(1, data.pagination.totalPages)} ·{' '}
                  {data.pagination.total} total
                </span>
                <div className="apps-pagination-actions">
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

      {/* Application Review Slide-Over Drawer */}
      {selectedId !== null && (
        <div
          className="apps-drawer-backdrop"
          role="dialog"
          aria-modal="true"
          aria-label="Review Officer Application"
          onClick={(e) => {
            if (e.target === e.currentTarget && !actionBusy) {
              setSelectedId(null);
            }
          }}
        >
          <div className="apps-drawer">
            <div className="apps-drawer-header">
              <div>
                <h2 className="apps-drawer-title">
                  {app ? app.fullName : `Application #${selectedId}`}
                </h2>
                {app && (
                  <div className="apps-cell-sub" style={{ marginTop: 3 }}>
                    {app.email} · {app.officerId}
                  </div>
                )}
              </div>
              <button
                type="button"
                className="apps-drawer-close"
                aria-label="Close review drawer"
                disabled={actionBusy}
                onClick={() => setSelectedId(null)}
              >
                <X size={18} />
              </button>
            </div>

            <div className="apps-drawer-body">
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

              {detailLoading ? (
                <div className="apps-skeleton-stack">
                  <div className="apps-skeleton" style={{ height: 24, width: '40%' }} />
                  <div className="apps-skeleton" style={{ height: 96 }} />
                  <div className="apps-skeleton" style={{ height: 64 }} />
                </div>
              ) : detailError ? (
                <div className="apps-error-banner" role="alert">
                  <div className="apps-error-left">
                    <AlertCircle size={17} style={{ flexShrink: 0 }} />
                    <span>{detailError}</span>
                  </div>
                  <button
                    type="button"
                    className="btn btn-secondary btn-sm"
                    onClick={() => loadDetail(selectedId)}
                  >
                    Retry
                  </button>
                </div>
              ) : app ? (
                <>
                  {/* Applicant Information */}
                  <div className="apps-section">
                    <div
                      style={{
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'space-between',
                        gap: 10,
                      }}
                    >
                      <h3 className="apps-section-title">Applicant Details</h3>
                      <StatusBadge status={app.applicationStatus} />
                    </div>

                    <div className="apps-detail-grid">
                      <div className="meta-item">
                        <span className="meta-label">Full Name</span>
                        <span className="meta-value">{app.fullName}</span>
                      </div>
                      <div className="meta-item">
                        <span className="meta-label">Email</span>
                        <span className="meta-value">{app.email}</span>
                      </div>
                      <div className="meta-item">
                        <span className="meta-label">Phone</span>
                        <span className="meta-value">{app.phone}</span>
                      </div>
                      <div className="meta-item">
                        <span className="meta-label">Officer ID</span>
                        <span className="meta-value">{app.officerId}</span>
                      </div>
                      <div className="meta-item">
                        <span className="meta-label">Department</span>
                        <span className="meta-value">{app.department}</span>
                      </div>
                      <div className="meta-item">
                        <span className="meta-label">District</span>
                        <span className="meta-value">{app.district}</span>
                      </div>
                      <div className="meta-item">
                        <span className="meta-label">Submitted</span>
                        <span className="meta-value">
                          {formatDateTime(app.createdAt)}
                        </span>
                      </div>
                      <div className="meta-item">
                        <span className="meta-label">Email Verified</span>
                        <span className="meta-value">
                          {app.emailVerified
                            ? formatDateTime(app.emailVerifiedAt)
                            : 'Not verified'}
                        </span>
                      </div>
                    </div>

                    {app.rejectionReason && (
                      <div className="banner banner-error">
                        <AlertCircle size={16} style={{ flexShrink: 0 }} />
                        <span>
                          <strong>Rejection reason:</strong>{' '}
                          {app.rejectionReason}
                        </span>
                      </div>
                    )}
                  </div>

                  {/* Employment Proof Documents */}
                  <div className="apps-section">
                    <h3 className="apps-section-title">
                      Employment Proof ({detail?.documents.length ?? 0})
                    </h3>

                    {!detail || detail.documents.length === 0 ? (
                      <div className="apps-empty" style={{ padding: '20px 16px' }}>
                        <FileText size={20} />
                        <p className="apps-empty-title">No documents uploaded</p>
                      </div>
                    ) : (
                      detail.documents.map((doc) => (
                        <div key={doc.id} className="apps-doc-item">
                          <div className="apps-doc-info">
                            <FileText
                              size={18}
                              style={{ color: 'var(--info)', flexShrink: 0 }}
                            />
                            <div>
                              <div className="apps-cell-primary">
                                {doc.originalFilename}
                              </div>
                              <div className="apps-cell-sub">
                                {doc.mimeType} · {formatBytes(doc.fileSize)}
                              </div>
                            </div>
                          </div>
                          <div className="apps-doc-actions">
                            <button
                              type="button"
                              className="btn btn-secondary btn-sm"
                              disabled={previewingId === doc.id}
                              onClick={() => handlePreviewDocument(doc)}
                            >
                              <ExternalLink size={13} />
                              <span>
                                {previewingId === doc.id
                                  ? 'Opening...'
                                  : 'Preview'}
                              </span>
                            </button>
                            <button
                              type="button"
                              className="btn btn-secondary btn-sm"
                              disabled={downloadingId === doc.id}
                              onClick={() => handleDownloadDocument(doc)}
                            >
                              <Download size={13} />
                              <span>
                                {downloadingId === doc.id
                                  ? 'Saving...'
                                  : 'Download'}
                              </span>
                            </button>
                          </div>
                        </div>
                      ))
                    )}
                  </div>

                  {/* Admin Review Actions */}
                  {canReview && (
                    <div className="apps-section">
                      <h3 className="apps-section-title">Review Decision</h3>

                      {actionMode === 'none' && (
                        <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap' }}>
                          <button
                            type="button"
                            className="btn apps-btn-approve"
                            disabled={actionBusy}
                            onClick={() => setActionMode('approve')}
                          >
                            <CheckCircle2 size={16} />
                            <span>Approve</span>
                          </button>
                          <button
                            type="button"
                            className="btn apps-btn-reject"
                            disabled={actionBusy}
                            onClick={() => setActionMode('reject')}
                          >
                            <XCircle size={16} />
                            <span>Reject</span>
                          </button>
                        </div>
                      )}

                      {actionMode === 'approve' && (
                        <div className="apps-action-box">
                          <div style={{ fontSize: 13.5, color: 'var(--text)' }}>
                            Approve <strong>{app.fullName}</strong> as an
                            Emergency Officer and send the account activation
                            email?
                          </div>
                          <div style={{ display: 'flex', gap: 8 }}>
                            <button
                              type="button"
                              className="btn apps-btn-approve btn-sm"
                              disabled={actionBusy}
                              onClick={handleApprove}
                            >
                              {actionBusy ? 'Approving...' : 'Confirm Approve'}
                            </button>
                            <button
                              type="button"
                              className="btn btn-secondary btn-sm"
                              disabled={actionBusy}
                              onClick={() => setActionMode('none')}
                            >
                              Cancel
                            </button>
                          </div>
                        </div>
                      )}

                      {actionMode === 'reject' && (
                        <div className="apps-action-box">
                          <div className="field">
                            <label htmlFor="drawer-rejection-reason">
                              Rejection Reason (required)
                            </label>
                            <textarea
                              id="drawer-rejection-reason"
                              className="textarea"
                              rows={3}
                              placeholder="Enter a clear reason for rejection (min. 5 characters)..."
                              value={rejectionReason}
                              onChange={(e) =>
                                setRejectionReason(e.target.value)
                              }
                              disabled={actionBusy}
                            />
                          </div>
                          <div style={{ display: 'flex', gap: 8 }}>
                            <button
                              type="button"
                              className="btn apps-btn-reject btn-sm"
                              disabled={
                                actionBusy || rejectionReason.trim().length < 5
                              }
                              onClick={handleReject}
                            >
                              {actionBusy ? 'Rejecting...' : 'Confirm Reject'}
                            </button>
                            <button
                              type="button"
                              className="btn btn-secondary btn-sm"
                              disabled={actionBusy}
                              onClick={() => {
                                setActionMode('none');
                                setRejectionReason('');
                              }}
                            >
                              Cancel
                            </button>
                          </div>
                        </div>
                      )}
                    </div>
                  )}

                  {app.applicationStatus === 'approved' && (
                    <div className="apps-section">
                      <h3 className="apps-section-title">Account Activation</h3>
                      <div>
                        <button
                          type="button"
                          className="btn btn-secondary btn-sm"
                          disabled={actionBusy}
                          onClick={handleResendActivation}
                        >
                          <Mail size={14} />
                          <span>
                            {actionBusy
                              ? 'Sending...'
                              : 'Resend Activation Email'}
                          </span>
                        </button>
                      </div>
                    </div>
                  )}
                </>
              ) : null}
            </div>

            <div className="apps-drawer-footer">
              <Link
                to={`/applications/${selectedId}`}
                className="btn btn-secondary btn-sm"
              >
                Open Full Page
              </Link>
              <button
                type="button"
                className="btn btn-secondary btn-sm"
                disabled={actionBusy}
                onClick={() => setSelectedId(null)}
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
