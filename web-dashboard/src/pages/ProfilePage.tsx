import {
  Activity,
  AlertCircle,
  CheckCircle2,
  Eye,
  EyeOff,
  Loader2,
  Lock,
  LogOut,
  Monitor,
  Moon,
  Palette,
  Save,
  Shield,
  Sun,
  User,
} from 'lucide-react';
import { useCallback, useEffect, useMemo, useState, type FormEvent } from 'react';
import { useNavigate } from 'react-router-dom';
import { apiRequest, ApiRequestError } from '../api/client';
import { AdminLayout } from '../components/AdminLayout';
import { ConfirmModal } from '../components/ConfirmModal';
import { useAuth } from '../context/AuthContext';
import { useTheme, type ThemePreference } from '../context/ThemeContext';
import '../styles/profile.css';

type SettingsTab = 'general' | 'security' | 'activity' | 'preferences';

interface AuditLogEntry {
  id: number | string;
  action: string;
  actorUserId?: number | null;
  actorName?: string | null;
  actorEmail?: string | null;
  resourceType?: string | null;
  resourceId?: string | number | null;
  createdAt: string;
}

interface AuditLogsResponse {
  items: AuditLogEntry[];
}

function getInitials(name: string | undefined): string {
  if (!name) return 'AD';
  const parts = name.trim().split(/\s+/).filter(Boolean);
  if (parts.length === 1) return parts[0].slice(0, 2).toUpperCase();
  return `${parts[0][0]}${parts[parts.length - 1][0]}`.toUpperCase();
}

function formatDateShort(value: string | undefined): string {
  if (!value) return '—';
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return '—';
  return date.toLocaleDateString(undefined, {
    year: 'numeric',
    month: 'short',
    day: '2-digit',
  });
}

function formatDateTime(value: string | undefined): string {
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

function evaluatePasswordStrength(pw: string): {
  score: number;
  label: string;
  color: string;
} {
  if (!pw) return { score: 0, label: '', color: 'var(--border)' };
  let score = 0;
  if (pw.length >= 8) score += 1;
  if (/[A-Z]/.test(pw) && /[a-z]/.test(pw)) score += 1;
  if (/[0-9]/.test(pw)) score += 1;
  if (/[^A-Za-z0-9]/.test(pw) || pw.length >= 12) score += 1;

  if (score <= 1) return { score: 1, label: 'Weak', color: '#DC2626' };
  if (score === 2) return { score: 2, label: 'Fair', color: '#EA580C' };
  if (score === 3) return { score: 3, label: 'Good', color: '#D97706' };
  return { score: 4, label: 'Strong', color: '#059669' };
}

function resolveResult(action: string): {
  label: string;
  tone: 'success' | 'danger';
} {
  const lower = action.toLowerCase();
  if (
    lower.includes('fail') ||
    lower.includes('error') ||
    lower.includes('denied')
  ) {
    return { label: 'Failed', tone: 'danger' };
  }
  return { label: 'Success', tone: 'success' };
}

export function ProfilePage() {
  const { user, refreshProfile, logout } = useAuth();
  const { preference, setPreference } = useTheme();
  const navigate = useNavigate();

  const [activeTab, setActiveTab] = useState<SettingsTab>('general');
  const [refreshing, setRefreshing] = useState(false);

  // General tab state
  const [fullName, setFullName] = useState(user?.fullName ?? '');
  const [phone, setPhone] = useState(user?.phone ?? '');
  const [savingProfile, setSavingProfile] = useState(false);
  const [profileFeedback, setProfileFeedback] = useState<{
    tone: 'success' | 'error';
    text: string;
  } | null>(null);

  // Security tab state
  const [currentPassword, setCurrentPassword] = useState('');
  const [newPassword, setNewPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [showCurrent, setShowCurrent] = useState(false);
  const [showNew, setShowNew] = useState(false);
  const [showConfirm, setShowConfirm] = useState(false);
  const [savingPassword, setSavingPassword] = useState(false);
  const [passwordFeedback, setPasswordFeedback] = useState<{
    tone: 'success' | 'error';
    text: string;
  } | null>(null);

  // Revoke other sessions state
  const [revokeModalOpen, setRevokeModalOpen] = useState(false);
  const [revokingOthers, setRevokingOthers] = useState(false);
  const [sessionFeedback, setSessionFeedback] = useState<{
    tone: 'success' | 'error';
    text: string;
  } | null>(null);

  // Activity tab state
  const [activityLogs, setActivityLogs] = useState<AuditLogEntry[]>([]);
  const [activityLoading, setActivityLoading] = useState(false);
  const [activityError, setActivityError] = useState<string | null>(null);

  useEffect(() => {
    if (user) {
      setFullName(user.fullName);
      setPhone(user.phone);
    }
  }, [user]);

  const loadPersonalActivity = useCallback(async () => {
    if (!user) return;
    setActivityLoading(true);
    setActivityError(null);
    try {
      const params = new URLSearchParams({
        page: '1',
        limit: '15',
        search: user.email,
      });
      const res = await apiRequest<AuditLogsResponse>(
        `/api/admin/audit-logs?${params.toString()}`
      );
      const mine = (res.data.items || []).filter(
        (entry) =>
          entry.actorUserId === user.id ||
          entry.actorEmail?.toLowerCase() === user.email.toLowerCase()
      );
      setActivityLogs(mine.slice(0, 15));
    } catch (err) {
      setActivityError(
        err instanceof ApiRequestError
          ? err.message
          : 'Unable to load personal activity.'
      );
    } finally {
      setActivityLoading(false);
    }
  }, [user]);

  useEffect(() => {
    if (activeTab === 'activity') {
      loadPersonalActivity();
    }
  }, [activeTab, loadPersonalActivity]);

  const handleGlobalRefresh = useCallback(async () => {
    setRefreshing(true);
    try {
      await Promise.allSettled([
        refreshProfile(),
        activeTab === 'activity' ? loadPersonalActivity() : Promise.resolve(),
      ]);
    } finally {
      setRefreshing(false);
    }
  }, [activeTab, loadPersonalActivity, refreshProfile]);

  const isDirty = useMemo(() => {
    if (!user) return false;
    return (
      fullName.trim() !== user.fullName || phone.trim() !== user.phone
    );
  }, [fullName, phone, user]);

  const passwordStrength = useMemo(
    () => evaluatePasswordStrength(newPassword),
    [newPassword]
  );

  const handleSaveProfile = async (e: FormEvent) => {
    e.preventDefault();
    if (!isDirty) return;
    setProfileFeedback(null);

    if (fullName.trim().length < 2) {
      setProfileFeedback({
        tone: 'error',
        text: 'Full name must be at least 2 characters.',
      });
      return;
    }

    setSavingProfile(true);
    try {
      const res = await apiRequest('/api/users/me', {
        method: 'PATCH',
        body: { fullName: fullName.trim(), phone: phone.trim() },
      });
      await refreshProfile();
      setProfileFeedback({ tone: 'success', text: res.message });
    } catch (err) {
      setProfileFeedback({
        tone: 'error',
        text:
          err instanceof ApiRequestError
            ? err.message
            : 'Unable to update profile.',
      });
    } finally {
      setSavingProfile(false);
    }
  };

  const handleChangePassword = async (e: FormEvent) => {
    e.preventDefault();
    setPasswordFeedback(null);

    if (!currentPassword) {
      setPasswordFeedback({
        tone: 'error',
        text: 'Enter your current password.',
      });
      return;
    }
    if (
      newPassword.length < 8 ||
      !/[A-Za-z]/.test(newPassword) ||
      !/[0-9]/.test(newPassword)
    ) {
      setPasswordFeedback({
        tone: 'error',
        text: 'New password must be at least 8 characters and include a letter and a number.',
      });
      return;
    }
    if (newPassword !== confirmPassword) {
      setPasswordFeedback({
        tone: 'error',
        text: 'New password and confirmation do not match.',
      });
      return;
    }

    setSavingPassword(true);
    try {
      const res = await apiRequest('/api/users/me/password', {
        method: 'PATCH',
        body: { currentPassword, newPassword },
      });
      setCurrentPassword('');
      setNewPassword('');
      setConfirmPassword('');
      setPasswordFeedback({ tone: 'success', text: res.message });
    } catch (err) {
      setPasswordFeedback({
        tone: 'error',
        text:
          err instanceof ApiRequestError
            ? err.message
            : 'Unable to update password.',
      });
    } finally {
      setSavingPassword(false);
    }
  };

  const handleLogout = async () => {
    await logout();
    navigate('/login', { replace: true });
  };

  const handleRevokeOtherSessions = async () => {
    setRevokingOthers(true);
    setSessionFeedback(null);
    try {
      const res = await apiRequest<{ revokedCount: number }>(
        '/api/users/me/sessions/revoke-others',
        { method: 'POST' }
      );
      setRevokeModalOpen(false);
      setSessionFeedback({ tone: 'success', text: res.message });
    } catch (err) {
      setRevokeModalOpen(false);
      setSessionFeedback({
        tone: 'error',
        text:
          err instanceof ApiRequestError
            ? err.message
            : 'Unable to revoke other sessions.',
      });
    } finally {
      setRevokingOthers(false);
    }
  };

  const themeOptions: Array<{
    value: ThemePreference;
    label: string;
    icon: typeof Sun;
  }> = [
    { value: 'system', label: 'System', icon: Monitor },
    { value: 'light', label: 'Light', icon: Sun },
    { value: 'dark', label: 'Dark', icon: Moon },
  ];

  return (
    <AdminLayout
      title="Profile & Settings"
      onRefresh={handleGlobalRefresh}
      refreshing={refreshing}
    >
      <div className="prof-root">
        {/* Profile Hero Card */}
        <section className="prof-hero" aria-label="Account summary">
          <div className="prof-hero-left">
            <div className="prof-avatar" aria-hidden="true">
              {getInitials(user?.fullName)}
            </div>
            <div className="prof-hero-info">
              <div className="prof-hero-name-row">
                <h2 className="prof-hero-name">{user?.fullName ?? '—'}</h2>
                <span className="prof-role-pill">{user?.role ?? 'admin'}</span>
                <span className="prof-status-pill">
                  <span className="prof-status-dot" />
                  <span>Active</span>
                </span>
              </div>
              <span className="prof-hero-email">{user?.email ?? '—'}</span>
            </div>
          </div>

          <div className="prof-hero-meta">
            <span className="prof-meta-label">Joined</span>
            <span
              className="prof-meta-date"
              title={formatDateTime(user?.createdAt)}
            >
              {formatDateShort(user?.createdAt)}
            </span>
          </div>
        </section>

        {/* Horizontal Sub-Tabs */}
        <div
          className="prof-tabs"
          role="tablist"
          aria-label="Account settings sections"
        >
          <button
            type="button"
            role="tab"
            aria-selected={activeTab === 'general'}
            className={`prof-tab ${activeTab === 'general' ? 'active' : ''}`}
            onClick={() => setActiveTab('general')}
          >
            <User size={15} />
            <span>General</span>
          </button>
          <button
            type="button"
            role="tab"
            aria-selected={activeTab === 'security'}
            className={`prof-tab ${activeTab === 'security' ? 'active' : ''}`}
            onClick={() => setActiveTab('security')}
          >
            <Shield size={15} />
            <span>Security</span>
          </button>
          <button
            type="button"
            role="tab"
            aria-selected={activeTab === 'activity'}
            className={`prof-tab ${activeTab === 'activity' ? 'active' : ''}`}
            onClick={() => setActiveTab('activity')}
          >
            <Activity size={15} />
            <span>Activity</span>
          </button>
          <button
            type="button"
            role="tab"
            aria-selected={activeTab === 'preferences'}
            className={`prof-tab ${
              activeTab === 'preferences' ? 'active' : ''
            }`}
            onClick={() => setActiveTab('preferences')}
          >
            <Palette size={15} />
            <span>Preferences</span>
          </button>
        </div>

        {/* GENERAL TAB */}
        {activeTab === 'general' && (
          <form className="prof-card" onSubmit={handleSaveProfile} noValidate>
            <div className="prof-card-body">
              <div className="prof-card-header">
                <div>
                  <h3 className="prof-card-title">Profile Details</h3>
                  <p className="prof-card-desc">
                    Update your display name and contact phone number.
                  </p>
                </div>
              </div>

              {profileFeedback && (
                <div
                  className={`banner banner-${profileFeedback.tone}`}
                  role="status"
                >
                  {profileFeedback.tone === 'success' ? (
                    <CheckCircle2 size={16} style={{ flexShrink: 0 }} />
                  ) : (
                    <AlertCircle size={16} style={{ flexShrink: 0 }} />
                  )}
                  <span>{profileFeedback.text}</span>
                </div>
              )}

              <div className="prof-form-grid">
                <div className="field">
                  <label htmlFor="prof-name">Full Name</label>
                  <input
                    id="prof-name"
                    type="text"
                    className="input"
                    value={fullName}
                    onChange={(e) => setFullName(e.target.value)}
                    disabled={savingProfile}
                    required
                  />
                </div>

                <div className="field">
                  <label htmlFor="prof-phone">Phone Number</label>
                  <input
                    id="prof-phone"
                    type="tel"
                    className="input"
                    style={{ fontVariantNumeric: 'tabular-nums' }}
                    value={phone}
                    onChange={(e) => setPhone(e.target.value)}
                    disabled={savingProfile}
                    required
                  />
                </div>

                <div className="field">
                  <label htmlFor="prof-email">Email Address</label>
                  <div className="prof-readonly-wrap">
                    <input
                      id="prof-email"
                      type="email"
                      className="input prof-readonly-input"
                      value={user?.email ?? ''}
                      disabled
                      readOnly
                    />
                    <Lock size={14} className="prof-lock-icon" />
                  </div>
                  <span className="prof-field-hint">
                    Managed by system administrator
                  </span>
                </div>

                <div className="field">
                  <label>Role</label>
                  <div className="prof-role-readonly">
                    <span className="prof-role-pill">
                      {user?.role ?? 'admin'}
                    </span>
                  </div>
                </div>
              </div>
            </div>

            <div className="prof-card-footer">
              <button
                type="submit"
                className="btn btn-primary btn-sm"
                disabled={!isDirty || savingProfile}
              >
                {savingProfile ? (
                  <Loader2 size={14} className="spin" />
                ) : (
                  <Save size={14} />
                )}
                <span>{savingProfile ? 'Saving...' : 'Save Changes'}</span>
              </button>
            </div>
          </form>
        )}

        {/* SECURITY TAB */}
        {activeTab === 'security' && (
          <div className="prof-stack">
            <form
              className="prof-card"
              onSubmit={handleChangePassword}
              noValidate
            >
              <div className="prof-card-body">
                <div>
                  <h3 className="prof-card-title">Change Password</h3>
                  <p className="prof-card-desc">
                    Use at least 8 characters with letters and numbers.
                  </p>
                </div>

                {passwordFeedback && (
                  <div
                    className={`banner banner-${passwordFeedback.tone}`}
                    role="status"
                  >
                    {passwordFeedback.tone === 'success' ? (
                      <CheckCircle2 size={16} style={{ flexShrink: 0 }} />
                    ) : (
                      <AlertCircle size={16} style={{ flexShrink: 0 }} />
                    )}
                    <span>{passwordFeedback.text}</span>
                  </div>
                )}

                <div className="field" style={{ maxWidth: 420 }}>
                  <label htmlFor="sec-current-pw">Current Password</label>
                  <div className="password-wrap">
                    <input
                      id="sec-current-pw"
                      type={showCurrent ? 'text' : 'password'}
                      className="input"
                      autoComplete="current-password"
                      value={currentPassword}
                      onChange={(e) => setCurrentPassword(e.target.value)}
                      disabled={savingPassword}
                      required
                    />
                    <button
                      type="button"
                      className="icon-toggle"
                      aria-label={
                        showCurrent
                          ? 'Hide current password'
                          : 'Show current password'
                      }
                      onClick={() => setShowCurrent((v) => !v)}
                    >
                      {showCurrent ? <EyeOff size={15} /> : <Eye size={15} />}
                    </button>
                  </div>
                </div>

                <div className="prof-form-grid">
                  <div className="field">
                    <label htmlFor="sec-new-pw">New Password</label>
                    <div className="password-wrap">
                      <input
                        id="sec-new-pw"
                        type={showNew ? 'text' : 'password'}
                        className="input"
                        autoComplete="new-password"
                        value={newPassword}
                        onChange={(e) => setNewPassword(e.target.value)}
                        disabled={savingPassword}
                        required
                      />
                      <button
                        type="button"
                        className="icon-toggle"
                        aria-label={
                          showNew ? 'Hide new password' : 'Show new password'
                        }
                        onClick={() => setShowNew((v) => !v)}
                      >
                        {showNew ? <EyeOff size={15} /> : <Eye size={15} />}
                      </button>
                    </div>

                    {newPassword.length > 0 && (
                      <div className="prof-strength-wrap">
                        <div className="prof-strength-bars">
                          {[1, 2, 3, 4].map((idx) => (
                            <span
                              key={idx}
                              className="prof-strength-bar"
                              style={{
                                backgroundColor:
                                  idx <= passwordStrength.score
                                    ? passwordStrength.color
                                    : undefined,
                              }}
                            />
                          ))}
                        </div>
                        <span
                          className="prof-strength-label"
                          style={{ color: passwordStrength.color }}
                        >
                          Strength: {passwordStrength.label}
                        </span>
                      </div>
                    )}
                  </div>

                  <div className="field">
                    <label htmlFor="sec-confirm-pw">Confirm New Password</label>
                    <div className="password-wrap">
                      <input
                        id="sec-confirm-pw"
                        type={showConfirm ? 'text' : 'password'}
                        className="input"
                        autoComplete="new-password"
                        value={confirmPassword}
                        onChange={(e) => setConfirmPassword(e.target.value)}
                        disabled={savingPassword}
                        required
                      />
                      <button
                        type="button"
                        className="icon-toggle"
                        aria-label={
                          showConfirm
                            ? 'Hide confirm password'
                            : 'Show confirm password'
                        }
                        onClick={() => setShowConfirm((v) => !v)}
                      >
                        {showConfirm ? <EyeOff size={15} /> : <Eye size={15} />}
                      </button>
                    </div>
                  </div>
                </div>
              </div>

              <div className="prof-card-footer">
                <button
                  type="submit"
                  className="btn btn-primary btn-sm"
                  disabled={
                    savingPassword ||
                    !currentPassword ||
                    !newPassword ||
                    !confirmPassword
                  }
                >
                  {savingPassword ? (
                    <Loader2 size={14} className="spin" />
                  ) : (
                    <Shield size={14} />
                  )}
                  <span>
                    {savingPassword ? 'Updating...' : 'Update Password'}
                  </span>
                </button>
              </div>
            </form>

            {/* Current Session Card */}
            <section className="prof-card">
              <div className="prof-card-body">
                <div>
                  <h3 className="prof-card-title">Current Session</h3>
                  <p className="prof-card-desc">
                    Active authenticated session for this browser.
                  </p>
                </div>

                {sessionFeedback && (
                  <div
                    className={`banner banner-${sessionFeedback.tone}`}
                    role="status"
                  >
                    {sessionFeedback.tone === 'success' ? (
                      <CheckCircle2 size={16} style={{ flexShrink: 0 }} />
                    ) : (
                      <AlertCircle size={16} style={{ flexShrink: 0 }} />
                    )}
                    <span>{sessionFeedback.text}</span>
                  </div>
                )}

                <div className="prof-session-grid">
                  <div className="meta-item">
                    <span className="meta-label">Signed-In Email</span>
                    <span className="meta-value">{user?.email ?? '—'}</span>
                  </div>
                  <div className="meta-item">
                    <span className="meta-label">Role</span>
                    <span
                      className="meta-value"
                      style={{ textTransform: 'capitalize' }}
                    >
                      {user?.role ?? '—'}
                    </span>
                  </div>
                  <div className="meta-item">
                    <span className="meta-label">Session Status</span>
                    <span className="meta-value">
                      <span className="prof-status-pill">
                        <span className="prof-status-dot" />
                        <span>Active</span>
                      </span>
                    </span>
                  </div>
                </div>
              </div>

              <div className="prof-card-footer">
                <button
                  type="button"
                  className="btn btn-sm prof-btn-danger-outline"
                  disabled={revokingOthers}
                  onClick={() => setRevokeModalOpen(true)}
                >
                  {revokingOthers ? (
                    <Loader2 size={14} className="spin" />
                  ) : (
                    <Shield size={14} />
                  )}
                  <span>
                    {revokingOthers
                      ? 'Revoking...'
                      : 'Revoke All Other Sessions'}
                  </span>
                </button>
                <button
                  type="button"
                  className="btn btn-danger btn-sm"
                  onClick={handleLogout}
                >
                  <LogOut size={14} />
                  <span>Sign Out</span>
                </button>
              </div>
            </section>
          </div>
        )}

        {/* ACTIVITY TAB */}
        {activeTab === 'activity' && (
          <section className="prof-card">
            <div className="prof-card-body">
              <div className="prof-card-header">
                <div>
                  <h3 className="prof-card-title">Personal Audit Trail</h3>
                  <p className="prof-card-desc">
                    Latest actions recorded under your administrator account.
                  </p>
                </div>
              </div>

              {activityLoading ? (
                <div className="prof-skeleton-stack">
                  <div className="prof-skeleton" style={{ height: 42 }} />
                  <div className="prof-skeleton" style={{ height: 42 }} />
                  <div className="prof-skeleton" style={{ height: 42 }} />
                </div>
              ) : activityError ? (
                <div className="banner banner-error" role="alert">
                  <AlertCircle size={16} style={{ flexShrink: 0 }} />
                  <span style={{ flex: 1 }}>{activityError}</span>
                  <button
                    type="button"
                    className="btn btn-secondary btn-sm"
                    onClick={loadPersonalActivity}
                  >
                    Retry
                  </button>
                </div>
              ) : activityLogs.length === 0 ? (
                <div className="prof-empty">
                  <Activity size={22} />
                  <div style={{ fontWeight: 600, color: 'var(--text)' }}>
                    No recent activity recorded yet
                  </div>
                </div>
              ) : (
                <div className="prof-activity-list">
                  {activityLogs.map((entry) => {
                    const res = resolveResult(entry.action);
                    const targetLabel = entry.resourceType
                      ? entry.resourceId !== undefined &&
                        entry.resourceId !== null
                        ? `${entry.resourceType} #${entry.resourceId}`
                        : entry.resourceType
                      : '—';
                    return (
                      <div key={entry.id} className="prof-activity-row">
                        <div className="prof-activity-left">
                          <span className="prof-action-pill">
                            {entry.action}
                          </span>
                          <span className="prof-mono">{targetLabel}</span>
                        </div>
                        <div className="prof-activity-right">
                          <span className="prof-mono" title={entry.createdAt}>
                            {formatDateTime(entry.createdAt)}
                          </span>
                          <span className={`badge badge-${res.tone}`}>
                            {res.label}
                          </span>
                        </div>
                      </div>
                    );
                  })}
                </div>
              )}
            </div>
          </section>
        )}

        {/* PREFERENCES TAB */}
        {activeTab === 'preferences' && (
          <section className="prof-card">
            <div className="prof-card-body">
              <div>
                <h3 className="prof-card-title">Appearance</h3>
                <p className="prof-card-desc">
                  Select your preferred interface theme. Syncs immediately with
                  the top bar switcher.
                </p>
              </div>

              <div className="prof-theme-grid">
                {themeOptions.map((opt) => {
                  const Icon = opt.icon;
                  const active = preference === opt.value;
                  return (
                    <button
                      key={opt.value}
                      type="button"
                      className={`prof-theme-card ${active ? 'active' : ''}`}
                      onClick={() => setPreference(opt.value)}
                      aria-pressed={active}
                    >
                      {opt.value === 'light' && (
                        <div className="prof-theme-preview" aria-hidden="true">
                          <div className="prof-preview-light-side">
                            <span
                              className="prof-preview-bar"
                              style={{ background: '#18181B', width: '75%' }}
                            />
                            <span
                              className="prof-preview-bar"
                              style={{ background: '#E4E4E7', width: '90%' }}
                            />
                            <span
                              className="prof-preview-bar"
                              style={{ background: '#E4E4E7', width: '65%' }}
                            />
                          </div>
                          <div className="prof-preview-light-main">
                            <span
                              className="prof-preview-bar"
                              style={{ background: '#D4D4D8', width: '45%' }}
                            />
                            <div className="prof-preview-card-light" />
                          </div>
                        </div>
                      )}

                      {opt.value === 'dark' && (
                        <div className="prof-theme-preview" aria-hidden="true">
                          <div className="prof-preview-dark-side">
                            <span
                              className="prof-preview-bar"
                              style={{ background: '#FAFAFA', width: '75%' }}
                            />
                            <span
                              className="prof-preview-bar"
                              style={{ background: '#27272A', width: '90%' }}
                            />
                            <span
                              className="prof-preview-bar"
                              style={{ background: '#27272A', width: '65%' }}
                            />
                          </div>
                          <div className="prof-preview-dark-main">
                            <span
                              className="prof-preview-bar"
                              style={{ background: '#3F3F46', width: '45%' }}
                            />
                            <div className="prof-preview-card-dark" />
                          </div>
                        </div>
                      )}

                      {opt.value === 'system' && (
                        <div
                          className="prof-theme-preview prof-preview-system"
                          aria-hidden="true"
                        >
                          <div className="prof-preview-light-main">
                            <span
                              className="prof-preview-bar"
                              style={{ background: '#D4D4D8', width: '60%' }}
                            />
                            <div className="prof-preview-card-light" />
                          </div>
                          <div className="prof-preview-dark-main">
                            <span
                              className="prof-preview-bar"
                              style={{ background: '#3F3F46', width: '60%' }}
                            />
                            <div className="prof-preview-card-dark" />
                          </div>
                        </div>
                      )}

                      <div className="prof-theme-meta">
                        <span className="prof-theme-name">
                          <Icon size={14} />
                          <span>{opt.label}</span>
                        </span>
                        {active && (
                          <CheckCircle2
                            size={15}
                            style={{ color: 'var(--primary)' }}
                          />
                        )}
                      </div>
                    </button>
                  );
                })}
              </div>
            </div>
          </section>
        )}
      </div>

      <ConfirmModal
        open={revokeModalOpen}
        title="Revoke All Other Sessions"
        confirmLabel={revokingOthers ? 'Revoking...' : 'Revoke Other Sessions'}
        danger
        loading={revokingOthers}
        onCancel={() => setRevokeModalOpen(false)}
        onConfirm={handleRevokeOtherSessions}
      >
        <p style={{ margin: 0, fontSize: 14, color: 'var(--text-muted)' }}>
          This will sign out your account from all other devices and browsers.
          Your current session will stay active.
        </p>
      </ConfirmModal>
    </AdminLayout>
  );
}
