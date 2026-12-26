import {
  AlertCircle,
  ArrowLeft,
  CheckCircle2,
  Download,
  FileText,
  Mail,
  XCircle,
} from 'lucide-react';
import { useCallback, useEffect, useState } from 'react';
import { Link, useParams } from 'react-router-dom';
import {
  apiRequest,
  ApiRequestError,
  downloadAuthorizedDocument,
} from '../api/client';
import { AdminLayout } from '../components/AdminLayout';
import { ConfirmModal } from '../components/ConfirmModal';
import { StatusBadge } from '../components/StatusBadge';
import type {
  OfficerApplicationDetailResponse,
  ProofDocumentMetadata,
} from '../types/api';

function formatBytes(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
}

export function OfficerApplicationDetailPage() {
  const { id } = useParams<{ id: string }>();
  const appId = Number(id);

  const [detail, setDetail] = useState<OfficerApplicationDetailResponse | null>(
    null
  );
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [feedback, setFeedback] = useState<{
    tone: 'success' | 'warning' | 'error';
    text: string;
  } | null>(null);

  const [downloadingId, setDownloadingId] = useState<number | null>(null);
  const [approveOpen, setApproveOpen] = useState(false);
  const [rejectOpen, setRejectOpen] = useState(false);
  const [rejectionReason, setRejectionReason] = useState('');
  const [actionBusy, setActionBusy] = useState(false);

  const loadDetail = useCallback(async () => {
    if (!Number.isInteger(appId) || appId <= 0) {
      setError('Invalid application ID.');
      setLoading(false);
      return;
    }
    setLoading(true);
    setError(null);
    try {
      const res = await apiRequest<OfficerApplicationDetailResponse>(
        `/api/admin/officer-applications/${appId}`
      );
      setDetail(res.data);
    } catch (err) {
      setError(
        err instanceof ApiRequestError
          ? err.message
          : 'Failed to load application details.'
      );
    } finally {
      setLoading(false);
    }
  }, [appId]);

  useEffect(() => {
    loadDetail();
  }, [loadDetail]);

  const handleDownload = async (doc: ProofDocumentMetadata) => {
    setDownloadingId(doc.id);
    setFeedback(null);
    try {
      const { blob } = await downloadAuthorizedDocument(appId, doc.id);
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

  const handleApprove = async () => {
    setActionBusy(true);
    setFeedback(null);
    try {
      const res = await apiRequest<{
        activationEmailSent: boolean;
        emailErrorCode: string | null;
      }>(`/api/admin/officer-applications/${appId}/review`, {
        method: 'PATCH',
        body: { decision: 'approve' },
      });
      setApproveOpen(false);
      setFeedback({
        tone: res.data.activationEmailSent ? 'success' : 'warning',
        text: res.message,
      });
      await loadDetail();
    } catch (err) {
      setApproveOpen(false);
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
    if (rejectionReason.trim().length < 5) {
      return;
    }
    setActionBusy(true);
    setFeedback(null);
    try {
      const res = await apiRequest(`/api/admin/officer-applications/${appId}/review`, {
        method: 'PATCH',
        body: { decision: 'reject', rejectionReason: rejectionReason.trim() },
      });
      setRejectOpen(false);
      setRejectionReason('');
      setFeedback({ tone: 'success', text: res.message });
      await loadDetail();
    } catch (err) {
      setRejectOpen(false);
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
    setActionBusy(true);
    setFeedback(null);
    try {
      const res = await apiRequest(
        `/api/admin/officer-applications/${appId}/resend-activation`,
        { method: 'POST' }
      );
      setFeedback({ tone: 'success', text: res.message });
    } catch (err) {
      setFeedback({
        tone: 'error',
        text:
          err instanceof ApiRequestError
            ? err.message
            : 'Failed to resend activation email.',
      });
    } finally {
      setActionBusy(false);
    }
  };

  const app = detail?.application;

  return (
    <AdminLayout
      title="Application Review"
      onRefresh={loadDetail}
      refreshing={loading}
    >
      <div>
        <Link to="/applications" className="btn btn-secondary btn-sm">
          <ArrowLeft size={15} />
          <span>Back to Applications</span>
        </Link>
      </div>

      {feedback && (
        <div className={`banner banner-${feedback.tone}`} role="status">
          <AlertCircle size={18} />
          <span>{feedback.text}</span>
        </div>
      )}

      {loading ? (
        <div className="card empty-state">Loading application details...</div>
      ) : error || !app ? (
        <div className="banner banner-error" role="alert">
          <AlertCircle size={18} />
          <span>{error || 'Application not found.'}</span>
        </div>
      ) : (
        <>
          <section className="card">
            <div
              style={{
                display: 'flex',
                flexWrap: 'wrap',
                justifyContent: 'space-between',
                alignItems: 'center',
                gap: 12,
                marginBottom: 18,
              }}
            >
              <div>
                <h2 style={{ margin: 0, fontSize: 20 }}>{app.fullName}</h2>
                <div style={{ fontSize: 13, color: 'var(--text-muted)' }}>
                  Application #{app.id} • Officer ID {app.officerId}
                </div>
              </div>
              <StatusBadge status={app.applicationStatus} />
            </div>

            <div className="detail-grid">
              <div className="meta-item">
                <span className="meta-label">Email</span>
                <span className="meta-value">{app.email}</span>
              </div>
              <div className="meta-item">
                <span className="meta-label">Phone</span>
                <span className="meta-value">{app.phone}</span>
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
                <span className="meta-label">Email Verified</span>
                <span className="meta-value">
                  {app.emailVerified ? 'Verified' : 'Not Verified'}
                </span>
              </div>
              <div className="meta-item">
                <span className="meta-label">Submitted</span>
                <span className="meta-value">
                  {new Date(app.createdAt).toLocaleString()}
                </span>
              </div>
            </div>

            {app.rejectionReason && (
              <div
                className="banner banner-error"
                style={{ marginTop: 16 }}
              >
                <XCircle size={18} />
                <div>
                  <strong>Rejection Reason:</strong> {app.rejectionReason}
                </div>
              </div>
            )}

            <div
              style={{
                display: 'flex',
                flexWrap: 'wrap',
                gap: 10,
                marginTop: 20,
                paddingTop: 16,
                borderTop: '1px solid var(--border)',
              }}
            >
              {app.applicationStatus === 'pending_review' && (
                <>
                  <button
                    type="button"
                    className="btn btn-primary"
                    disabled={actionBusy}
                    onClick={() => setApproveOpen(true)}
                  >
                    <CheckCircle2 size={16} />
                    <span>Approve Application</span>
                  </button>
                  <button
                    type="button"
                    className="btn btn-danger"
                    disabled={actionBusy}
                    onClick={() => setRejectOpen(true)}
                  >
                    <XCircle size={16} />
                    <span>Reject Application</span>
                  </button>
                </>
              )}

              {app.applicationStatus === 'approved' && (
                <button
                  type="button"
                  className="btn btn-secondary"
                  disabled={actionBusy}
                  onClick={handleResendActivation}
                >
                  <Mail size={16} />
                  <span>Resend Activation Email</span>
                </button>
              )}
            </div>
          </section>

          <section className="card">
            <h3 style={{ margin: '0 0 14px', fontSize: 16 }}>
              Employment Proof Documents ({detail.documents.length})
            </h3>
            {detail.documents.length === 0 ? (
              <div className="empty-state">No proof documents uploaded.</div>
            ) : (
              <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
                {detail.documents.map((doc) => (
                  <div
                    key={doc.id}
                    style={{
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'space-between',
                      gap: 12,
                      padding: 12,
                      border: '1px solid var(--border)',
                      borderRadius: 12,
                    }}
                  >
                    <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                      <FileText size={20} style={{ color: 'var(--accent)' }} />
                      <div>
                        <div style={{ fontWeight: 600, fontSize: 14 }}>
                          {doc.originalFilename}
                        </div>
                        <div style={{ fontSize: 12, color: 'var(--text-muted)' }}>
                          {doc.mimeType} • {formatBytes(doc.fileSize)}
                        </div>
                      </div>
                    </div>
                    <button
                      type="button"
                      className="btn btn-secondary btn-sm"
                      disabled={downloadingId === doc.id}
                      onClick={() => handleDownload(doc)}
                    >
                      <Download size={14} />
                      <span>
                        {downloadingId === doc.id ? 'Downloading...' : 'Download'}
                      </span>
                    </button>
                  </div>
                ))}
              </div>
            )}
          </section>

          {detail.previousHistory.length > 0 && (
            <section className="card">
              <h3 style={{ margin: '0 0 14px', fontSize: 16 }}>
                Previous Application History
              </h3>
              <div className="table-wrap">
                <table>
                  <thead>
                    <tr>
                      <th>ID</th>
                      <th>Officer ID</th>
                      <th>Status</th>
                      <th>Rejection Reason</th>
                    </tr>
                  </thead>
                  <tbody>
                    {detail.previousHistory.map((prev) => (
                      <tr key={prev.id}>
                        <td>#{prev.id}</td>
                        <td>{prev.officerId}</td>
                        <td>
                          <StatusBadge status={prev.applicationStatus} />
                        </td>
                        <td>{prev.rejectionReason || '—'}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </section>
          )}
        </>
      )}

      <ConfirmModal
        open={approveOpen}
        title="Approve Officer Application"
        confirmLabel="Confirm Approval"
        loading={actionBusy}
        onCancel={() => setApproveOpen(false)}
        onConfirm={handleApprove}
      >
        <p style={{ margin: 0, fontSize: 14, color: 'var(--text-muted)' }}>
          This will create a pending-activation officer account for{' '}
          <strong>{app?.fullName}</strong> and send a single-use activation email.
        </p>
      </ConfirmModal>

      <ConfirmModal
        open={rejectOpen}
        title="Reject Officer Application"
        confirmLabel="Confirm Rejection"
        danger
        loading={actionBusy}
        disabled={rejectionReason.trim().length < 5}
        onCancel={() => setRejectOpen(false)}
        onConfirm={handleReject}
      >
        <div className="field">
          <label htmlFor="rejection-reason">Rejection Reason (required)</label>
          <textarea
            id="rejection-reason"
            className="textarea"
            rows={3}
            placeholder="Explain what must be corrected..."
            value={rejectionReason}
            onChange={(e) => setRejectionReason(e.target.value)}
          />
        </div>
      </ConfirmModal>
    </AdminLayout>
  );
}
