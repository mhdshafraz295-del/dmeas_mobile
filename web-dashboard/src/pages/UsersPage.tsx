import {
  AlertCircle,
  CheckCircle2,
  ChevronLeft,
  ChevronRight,
  Eye,
  EyeOff,
  Pencil,
  Plus,
  Search,
  Trash2,
  Users as UsersIcon,
  X,
} from 'lucide-react';
import { useCallback, useEffect, useState, type FormEvent } from 'react';
import { useSearchParams } from 'react-router-dom';
import { apiRequest, ApiRequestError } from '../api/client';
import { AdminLayout } from '../components/AdminLayout';
import { ConfirmModal } from '../components/ConfirmModal';
import { StatusBadge } from '../components/StatusBadge';
import { useAuth } from '../context/AuthContext';
import '../styles/users.css';
import type {
  AccountStatus,
  PaginatedResponse,
  UserProfile,
  UserRole,
} from '../types/api';

type TargetStatus = 'active' | 'suspended';

const VALID_ROLES: ReadonlySet<string> = new Set([
  'civilian',
  'officer',
  'admin',
]);

const VALID_STATUSES: ReadonlySet<string> = new Set([
  'active',
  'pending_verification',
  'pending_activation',
  'suspended',
  'deactivated',
]);

function normalizeRoleParam(raw: string | null): '' | UserRole {
  return raw && VALID_ROLES.has(raw) ? (raw as UserRole) : '';
}

function normalizeStatusParam(raw: string | null): '' | AccountStatus {
  return raw && VALID_STATUSES.has(raw) ? (raw as AccountStatus) : '';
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

const SELF_SUSPEND_TOOLTIP =
  'You cannot suspend or deactivate your own account.';
const SELF_DELETE_TOOLTIP = 'You cannot delete your own account.';

export function UsersPage() {
  const { user: currentAdmin } = useAuth();
  const [searchParams, setSearchParams] = useSearchParams();

  const [role, setRole] = useState<'' | UserRole>(() =>
    normalizeRoleParam(searchParams.get('role'))
  );
  const [status, setStatus] = useState<'' | AccountStatus>(() =>
    normalizeStatusParam(searchParams.get('status'))
  );
  const [search, setSearch] = useState<string>(
    () => searchParams.get('search') || ''
  );
  const [page, setPage] = useState(1);

  const [data, setData] = useState<PaginatedResponse<UserProfile> | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [feedback, setFeedback] = useState<{
    tone: 'success' | 'error';
    text: string;
  } | null>(null);

  // View Drawer
  const [selectedUser, setSelectedUser] = useState<UserProfile | null>(null);

  // Suspend / Activate Modal
  const [pendingStatusAction, setPendingStatusAction] = useState<{
    target: UserProfile;
    nextStatus: TargetStatus;
  } | null>(null);
  const [statusBusy, setStatusBusy] = useState(false);

  // Delete Modal
  const [deleteTarget, setDeleteTarget] = useState<UserProfile | null>(null);
  const [deleteBusy, setDeleteBusy] = useState(false);

  // Add User Modal
  const [addOpen, setAddOpen] = useState(false);
  const [addFullName, setAddFullName] = useState('');
  const [addEmail, setAddEmail] = useState('');
  const [addPhone, setAddPhone] = useState('');
  const [addRole, setAddRole] = useState<UserRole>('civilian');
  const [addPassword, setAddPassword] = useState('');
  const [showAddPassword, setShowAddPassword] = useState(false);
  const [addBusy, setAddBusy] = useState(false);
  const [addError, setAddError] = useState<string | null>(null);

  // Edit User Modal
  const [editTarget, setEditTarget] = useState<UserProfile | null>(null);
  const [editFullName, setEditFullName] = useState('');
  const [editPhone, setEditPhone] = useState('');
  const [editRole, setEditRole] = useState<UserRole>('civilian');
  const [editBusy, setEditBusy] = useState(false);
  const [editError, setEditError] = useState<string | null>(null);

  useEffect(() => {
    setRole(normalizeRoleParam(searchParams.get('role')));
    setStatus(normalizeStatusParam(searchParams.get('status')));
  }, [searchParams]);

  const loadUsers = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const params = new URLSearchParams({
        page: String(page),
        limit: '15',
      });
      if (role) params.set('role', role);
      if (status) params.set('status', status);
      if (search.trim()) params.set('search', search.trim());

      const res = await apiRequest<PaginatedResponse<UserProfile>>(
        `/api/users?${params.toString()}`
      );
      setData(res.data);

      setSelectedUser((prev) => {
        if (!prev) return null;
        return res.data.items.find((u) => u.id === prev.id) ?? prev;
      });
    } catch (err) {
      setError(
        err instanceof ApiRequestError ? err.message : 'Failed to load users.'
      );
    } finally {
      setLoading(false);
    }
  }, [page, role, search, status]);

  useEffect(() => {
    loadUsers();
  }, [loadUsers]);

  // Escape key closes topmost open modal/drawer
  useEffect(() => {
    const onKeyDown = (e: globalThis.KeyboardEvent) => {
      if (e.key !== 'Escape') return;
      if (addOpen && !addBusy) {
        setAddOpen(false);
      } else if (editTarget && !editBusy) {
        setEditTarget(null);
      } else if (deleteTarget && !deleteBusy) {
        setDeleteTarget(null);
      } else if (pendingStatusAction && !statusBusy) {
        setPendingStatusAction(null);
      } else if (selectedUser) {
        setSelectedUser(null);
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [
    addOpen,
    addBusy,
    editTarget,
    editBusy,
    deleteTarget,
    deleteBusy,
    pendingStatusAction,
    statusBusy,
    selectedUser,
  ]);

  const updateUrlParam = (key: string, value: string) => {
    const next = new URLSearchParams(searchParams);
    if (value) {
      next.set(key, value);
    } else {
      next.delete(key);
    }
    setSearchParams(next, { replace: true });
  };

  const handleRoleChange = (nextRole: '' | UserRole) => {
    setRole(nextRole);
    setPage(1);
    updateUrlParam('role', nextRole);
  };

  const handleStatusChange = (nextStatus: '' | AccountStatus) => {
    setStatus(nextStatus);
    setPage(1);
    updateUrlParam('status', nextStatus);
  };

  const clearFilters = () => {
    setRole('');
    setStatus('');
    setSearch('');
    setPage(1);
    setSearchParams({}, { replace: true });
  };

  const hasActiveFilters = Boolean(role || status || search.trim());

  const openAddModal = () => {
    setAddFullName('');
    setAddEmail('');
    setAddPhone('');
    setAddRole('civilian');
    setAddPassword('');
    setShowAddPassword(false);
    setAddError(null);
    setAddOpen(true);
  };

  const openEditModal = (user: UserProfile) => {
    setEditTarget(user);
    setEditFullName(user.fullName);
    setEditPhone(user.phone);
    setEditRole(user.role);
    setEditError(null);
  };

  const handleCreateUser = async (e: FormEvent) => {
    e.preventDefault();
    setAddError(null);

    if (addFullName.trim().length < 2) {
      setAddError('Full name must be at least 2 characters.');
      return;
    }
    if (!addEmail.trim()) {
      setAddError('Email address is required.');
      return;
    }
    if (addPhone.replace(/\D/g, '').length < 9) {
      setAddError('Enter a valid phone number (9–15 digits).');
      return;
    }
    if (
      addPassword.length < 8 ||
      !/[A-Za-z]/.test(addPassword) ||
      !/[0-9]/.test(addPassword)
    ) {
      setAddError(
        'Password must be at least 8 characters and include a letter and a number.'
      );
      return;
    }

    setAddBusy(true);
    try {
      const res = await apiRequest<{ user: UserProfile }>('/api/users', {
        method: 'POST',
        body: {
          full_name: addFullName.trim(),
          email: addEmail.trim().toLowerCase(),
          phone: addPhone.trim(),
          role: addRole,
          password: addPassword,
        },
      });
      setAddOpen(false);
      setFeedback({ tone: 'success', text: res.message });
      await loadUsers();
    } catch (err) {
      setAddError(
        err instanceof ApiRequestError
          ? err.message
          : 'Unable to create user account.'
      );
    } finally {
      setAddBusy(false);
    }
  };

  const handleEditUser = async (e: FormEvent) => {
    e.preventDefault();
    if (!editTarget) return;
    setEditError(null);

    if (editFullName.trim().length < 2) {
      setEditError('Full name must be at least 2 characters.');
      return;
    }
    if (editPhone.replace(/\D/g, '').length < 9) {
      setEditError('Enter a valid phone number (9–15 digits).');
      return;
    }

    setEditBusy(true);
    try {
      const res = await apiRequest<{ user: UserProfile }>(
        `/api/users/${editTarget.id}`,
        {
          method: 'PATCH',
          body: {
            full_name: editFullName.trim(),
            phone: editPhone.trim(),
            role: editRole,
          },
        }
      );
      const updated = res.data.user;
      setEditTarget(null);
      setFeedback({ tone: 'success', text: res.message });
      setSelectedUser((prev) =>
        prev && prev.id === updated.id ? updated : prev
      );
      await loadUsers();
    } catch (err) {
      setEditError(
        err instanceof ApiRequestError
          ? err.message
          : 'Unable to update user account.'
      );
    } finally {
      setEditBusy(false);
    }
  };

  const confirmStatusChange = async () => {
    if (!pendingStatusAction) return;
    setStatusBusy(true);
    setFeedback(null);
    try {
      const res = await apiRequest<{ user: UserProfile }>(
        `/api/users/${pendingStatusAction.target.id}/status`,
        {
          method: 'PATCH',
          body: { status: pendingStatusAction.nextStatus },
        }
      );
      const updatedUser = res.data.user;
      setPendingStatusAction(null);
      setFeedback({ tone: 'success', text: res.message });
      setSelectedUser((prev) =>
        prev && prev.id === updatedUser.id ? updatedUser : prev
      );
      await loadUsers();
    } catch (err) {
      setPendingStatusAction(null);
      setFeedback({
        tone: 'error',
        text:
          err instanceof ApiRequestError
            ? err.message
            : 'Status update failed.',
      });
    } finally {
      setStatusBusy(false);
    }
  };

  const confirmDeleteUser = async () => {
    if (!deleteTarget) return;
    setDeleteBusy(true);
    setFeedback(null);
    const deletedId = deleteTarget.id;
    try {
      const res = await apiRequest<{ user: UserProfile }>(
        `/api/users/${deletedId}`,
        { method: 'DELETE' }
      );
      setDeleteTarget(null);
      setFeedback({ tone: 'success', text: res.message });
      if (status !== 'deactivated') {
        setSelectedUser((prev) => (prev && prev.id === deletedId ? null : prev));
      } else {
        setSelectedUser((prev) =>
          prev && prev.id === deletedId ? res.data.user : prev
        );
      }
      await loadUsers();
    } catch (err) {
      setDeleteTarget(null);
      setFeedback({
        tone: 'error',
        text:
          err instanceof ApiRequestError
            ? err.message
            : 'Unable to delete user account.',
      });
    } finally {
      setDeleteBusy(false);
    }
  };

  const renderStatusToggle = (item: UserProfile, inDrawer = false) => {
    const isSelf = currentAdmin?.id === item.id;
    const canActivate =
      item.accountStatus !== 'active' &&
      item.accountStatus !== 'pending_verification' &&
      item.accountStatus !== 'pending_activation';

    if (canActivate) {
      return (
        <button
          type="button"
          className="btn btn-primary btn-sm"
          disabled={statusBusy}
          onClick={(e) => {
            if (!inDrawer) e.stopPropagation();
            setPendingStatusAction({ target: item, nextStatus: 'active' });
          }}
        >
          Activate
        </button>
      );
    }

    if (item.accountStatus === 'active') {
      return (
        <button
          type="button"
          className="btn btn-secondary btn-sm"
          disabled={isSelf || statusBusy}
          title={isSelf ? SELF_SUSPEND_TOOLTIP : 'Suspend account'}
          onClick={(e) => {
            if (!inDrawer) e.stopPropagation();
            setPendingStatusAction({ target: item, nextStatus: 'suspended' });
          }}
        >
          Suspend
        </button>
      );
    }

    return null;
  };

  return (
    <AdminLayout title="Users" onRefresh={loadUsers} refreshing={loading}>
      <div className="users-root">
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

        <section className="users-card">
          {/* Toolbar */}
          <div className="users-toolbar">
            <div className="users-search-wrap">
              <Search size={15} className="users-search-icon" />
              <input
                type="search"
                className="users-search-input"
                placeholder="Search name, email, phone..."
                aria-label="Search users"
                value={search}
                onChange={(e) => {
                  setSearch(e.target.value);
                  setPage(1);
                }}
              />
            </div>

            <select
              aria-label="Filter by role"
              className="users-select"
              value={role}
              onChange={(e) =>
                handleRoleChange(e.target.value as '' | UserRole)
              }
            >
              <option value="">All Roles</option>
              <option value="civilian">Civilian</option>
              <option value="officer">Officer</option>
              <option value="admin">Admin</option>
            </select>

            <select
              aria-label="Filter by status"
              className="users-select"
              value={status}
              onChange={(e) =>
                handleStatusChange(e.target.value as '' | AccountStatus)
              }
            >
              <option value="">All Statuses</option>
              <option value="active">Active</option>
              <option value="pending_verification">Pending Verification</option>
              <option value="pending_activation">Pending Activation</option>
              <option value="suspended">Suspended</option>
              <option value="deactivated">Deactivated</option>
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
              className="btn btn-primary btn-sm users-toolbar-add"
              onClick={openAddModal}
            >
              <Plus size={15} />
              <span>Add User</span>
            </button>
          </div>

          {/* Error State */}
          {error && (
            <div className="users-error-banner" role="alert">
              <div className="users-error-left">
                <AlertCircle size={17} style={{ flexShrink: 0 }} />
                <span>{error}</span>
              </div>
              <button
                type="button"
                className="btn btn-secondary btn-sm"
                onClick={loadUsers}
                disabled={loading}
              >
                Retry
              </button>
            </div>
          )}

          {/* Loading / Empty / Data Table */}
          {loading ? (
            <div className="users-skeleton-stack">
              <div className="users-skeleton" style={{ height: 38 }} />
              <div className="users-skeleton" style={{ height: 52 }} />
              <div className="users-skeleton" style={{ height: 52 }} />
              <div className="users-skeleton" style={{ height: 52 }} />
            </div>
          ) : error ? null : !data || data.items.length === 0 ? (
            <div className="users-empty">
              <UsersIcon size={24} />
              <p className="users-empty-title">No matching users found</p>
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
                      <th>User</th>
                      <th>Role</th>
                      <th>Status</th>
                      <th>Joined</th>
                      <th style={{ textAlign: 'right' }}>Actions</th>
                    </tr>
                  </thead>
                  <tbody>
                    {data.items.map((item) => {
                      const isSelf = currentAdmin?.id === item.id;
                      return (
                        <tr
                          key={item.id}
                          className="users-row-clickable"
                          onClick={() => setSelectedUser(item)}
                        >
                          <td>
                            <div className="users-name-row">
                              <span className="users-name">{item.fullName}</span>
                              {isSelf && (
                                <span className="users-you-pill">You</span>
                              )}
                            </div>
                            <div className="users-meta-line">
                              {item.email} · {item.phone}
                            </div>
                          </td>
                          <td>
                            <span
                              className={`users-role-pill role-${item.role}`}
                            >
                              {item.role}
                            </span>
                          </td>
                          <td>
                            <StatusBadge status={item.accountStatus} />
                          </td>
                          <td className="users-mono">
                            {formatDateShort(item.createdAt)}
                          </td>
                          <td style={{ textAlign: 'right' }}>
                            <div className="users-actions-cell">
                              <button
                                type="button"
                                className="btn btn-secondary btn-sm"
                                onClick={(e) => {
                                  e.stopPropagation();
                                  setSelectedUser(item);
                                }}
                              >
                                View
                              </button>
                              <button
                                type="button"
                                className="btn btn-secondary btn-sm"
                                onClick={(e) => {
                                  e.stopPropagation();
                                  openEditModal(item);
                                }}
                              >
                                Edit
                              </button>
                              {renderStatusToggle(item)}
                              <button
                                type="button"
                                className="btn btn-sm users-btn-delete-subtle"
                                disabled={isSelf || deleteBusy}
                                title={
                                  isSelf
                                    ? SELF_DELETE_TOOLTIP
                                    : 'Delete (deactivate) account'
                                }
                                onClick={(e) => {
                                  e.stopPropagation();
                                  setDeleteTarget(item);
                                }}
                              >
                                Delete
                              </button>
                            </div>
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>

              <div className="users-pagination">
                <span className="users-mono">
                  Page {data.pagination.page} of{' '}
                  {Math.max(1, data.pagination.totalPages)} ·{' '}
                  {data.pagination.total} total
                </span>
                <div className="users-pagination-actions">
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

      {/* User Details Slide-Over Drawer */}
      {selectedUser && (
        <div
          className="users-drawer-backdrop"
          role="dialog"
          aria-modal="true"
          aria-label="User Details"
          onClick={(e) => {
            if (e.target === e.currentTarget) setSelectedUser(null);
          }}
        >
          <div className="users-drawer">
            <div className="users-drawer-header">
              <div>
                <div className="users-name-row">
                  <h2 className="users-drawer-title">
                    {selectedUser.fullName}
                  </h2>
                  {currentAdmin?.id === selectedUser.id && (
                    <span className="users-you-pill">You</span>
                  )}
                </div>
                <div className="users-meta-line">{selectedUser.email}</div>
              </div>
              <button
                type="button"
                className="users-drawer-close"
                aria-label="Close user details"
                onClick={() => setSelectedUser(null)}
              >
                <X size={18} />
              </button>
            </div>

            <div className="users-drawer-body">
              <div className="users-detail-grid">
                <div className="meta-item">
                  <span className="meta-label">Full Name</span>
                  <span className="meta-value">{selectedUser.fullName}</span>
                </div>
                <div className="meta-item">
                  <span className="meta-label">Account ID</span>
                  <span className="meta-value">#{selectedUser.id}</span>
                </div>
                <div className="meta-item">
                  <span className="meta-label">Email</span>
                  <span className="meta-value">{selectedUser.email}</span>
                </div>
                <div className="meta-item">
                  <span className="meta-label">Phone</span>
                  <span className="meta-value">{selectedUser.phone}</span>
                </div>
                <div className="meta-item">
                  <span className="meta-label">Role</span>
                  <span className="meta-value">
                    <span
                      className={`users-role-pill role-${selectedUser.role}`}
                    >
                      {selectedUser.role}
                    </span>
                  </span>
                </div>
                <div className="meta-item">
                  <span className="meta-label">Status</span>
                  <span className="meta-value">
                    <StatusBadge status={selectedUser.accountStatus} />
                  </span>
                </div>
                <div className="meta-item">
                  <span className="meta-label">Email Verified</span>
                  <span className="meta-value">
                    {selectedUser.emailVerified ? 'Verified' : 'Unverified'}
                  </span>
                </div>
                <div className="meta-item">
                  <span className="meta-label">Created At</span>
                  <span className="meta-value">
                    {formatDateTime(selectedUser.createdAt)}
                  </span>
                </div>
              </div>

              <div className="users-drawer-actions">
                <span className="meta-label">Account Actions</span>
                <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
                  <button
                    type="button"
                    className="btn btn-secondary btn-sm"
                    onClick={() => openEditModal(selectedUser)}
                  >
                    <Pencil size={13} />
                    <span>Edit</span>
                  </button>
                  {renderStatusToggle(selectedUser, true)}
                  <button
                    type="button"
                    className="btn btn-sm users-btn-delete-subtle"
                    disabled={currentAdmin?.id === selectedUser.id || deleteBusy}
                    title={
                      currentAdmin?.id === selectedUser.id
                        ? SELF_DELETE_TOOLTIP
                        : 'Delete (deactivate) account'
                    }
                    onClick={() => setDeleteTarget(selectedUser)}
                  >
                    <Trash2 size={13} />
                    <span>Delete</span>
                  </button>
                </div>
                {currentAdmin?.id === selectedUser.id && (
                  <span className="users-meta-line">{SELF_SUSPEND_TOOLTIP}</span>
                )}
              </div>
            </div>

            <div className="users-drawer-footer">
              <button
                type="button"
                className="btn btn-secondary btn-sm"
                onClick={() => setSelectedUser(null)}
              >
                Close
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Add User Modal */}
      {addOpen && (
        <div
          className="modal-backdrop"
          role="dialog"
          aria-modal="true"
          aria-label="Add User"
          onClick={(e) => {
            if (e.target === e.currentTarget && !addBusy) setAddOpen(false);
          }}
        >
          <div className="modal-box">
            <div className="users-modal-header">
              <h3 className="users-modal-title">Add User</h3>
              <button
                type="button"
                className="users-drawer-close"
                aria-label="Close add user modal"
                disabled={addBusy}
                onClick={() => setAddOpen(false)}
              >
                <X size={16} />
              </button>
            </div>

            {addError && (
              <div className="banner banner-error" role="alert">
                <AlertCircle size={16} style={{ flexShrink: 0 }} />
                <span>{addError}</span>
              </div>
            )}

            <form
              className="users-modal-form"
              onSubmit={handleCreateUser}
              noValidate
            >
              <div className="field">
                <label htmlFor="add-full-name">Full Name</label>
                <input
                  id="add-full-name"
                  type="text"
                  className="input"
                  placeholder="Enter full name"
                  value={addFullName}
                  onChange={(e) => setAddFullName(e.target.value)}
                  disabled={addBusy}
                  required
                />
              </div>

              <div className="field">
                <label htmlFor="add-email">Email</label>
                <input
                  id="add-email"
                  type="email"
                  className="input"
                  placeholder="name@organization.gov.lk"
                  value={addEmail}
                  onChange={(e) => setAddEmail(e.target.value)}
                  disabled={addBusy}
                  required
                />
              </div>

              <div className="field">
                <label htmlFor="add-phone">Phone</label>
                <input
                  id="add-phone"
                  type="tel"
                  className="input"
                  placeholder="+94 77 123 4567"
                  value={addPhone}
                  onChange={(e) => setAddPhone(e.target.value)}
                  disabled={addBusy}
                  required
                />
              </div>

              <div className="field">
                <label htmlFor="add-role">Role</label>
                <select
                  id="add-role"
                  className="select"
                  value={addRole}
                  onChange={(e) => setAddRole(e.target.value as UserRole)}
                  disabled={addBusy}
                >
                  <option value="civilian">Civilian</option>
                  <option value="officer">Officer</option>
                  <option value="admin">Admin</option>
                </select>
              </div>

              <div className="field">
                <label htmlFor="add-password">Password</label>
                <div className="password-wrap">
                  <input
                    id="add-password"
                    type={showAddPassword ? 'text' : 'password'}
                    className="input"
                    placeholder="Min. 8 characters (letter + number)"
                    autoComplete="new-password"
                    value={addPassword}
                    onChange={(e) => setAddPassword(e.target.value)}
                    disabled={addBusy}
                    required
                  />
                  <button
                    type="button"
                    className="icon-toggle"
                    aria-label={
                      showAddPassword ? 'Hide password' : 'Show password'
                    }
                    onClick={() => setShowAddPassword((v) => !v)}
                  >
                    {showAddPassword ? <EyeOff size={16} /> : <Eye size={16} />}
                  </button>
                </div>
              </div>

              <div className="users-modal-actions">
                <button
                  type="button"
                  className="btn btn-secondary btn-sm"
                  disabled={addBusy}
                  onClick={() => setAddOpen(false)}
                >
                  Cancel
                </button>
                <button
                  type="submit"
                  className="btn btn-primary btn-sm"
                  disabled={addBusy}
                >
                  {addBusy ? 'Creating...' : 'Create User'}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* Edit User Modal */}
      {editTarget && (
        <div
          className="modal-backdrop"
          role="dialog"
          aria-modal="true"
          aria-label="Edit User"
          onClick={(e) => {
            if (e.target === e.currentTarget && !editBusy) setEditTarget(null);
          }}
        >
          <div className="modal-box">
            <div className="users-modal-header">
              <div>
                <h3 className="users-modal-title">Edit User</h3>
                <div className="users-meta-line">{editTarget.email}</div>
              </div>
              <button
                type="button"
                className="users-drawer-close"
                aria-label="Close edit user modal"
                disabled={editBusy}
                onClick={() => setEditTarget(null)}
              >
                <X size={16} />
              </button>
            </div>

            {editError && (
              <div className="banner banner-error" role="alert">
                <AlertCircle size={16} style={{ flexShrink: 0 }} />
                <span>{editError}</span>
              </div>
            )}

            <form
              className="users-modal-form"
              onSubmit={handleEditUser}
              noValidate
            >
              <div className="field">
                <label htmlFor="edit-full-name">Full Name</label>
                <input
                  id="edit-full-name"
                  type="text"
                  className="input"
                  value={editFullName}
                  onChange={(e) => setEditFullName(e.target.value)}
                  disabled={editBusy}
                  required
                />
              </div>

              <div className="field">
                <label htmlFor="edit-phone">Phone</label>
                <input
                  id="edit-phone"
                  type="tel"
                  className="input"
                  value={editPhone}
                  onChange={(e) => setEditPhone(e.target.value)}
                  disabled={editBusy}
                  required
                />
              </div>

              <div className="field">
                <label htmlFor="edit-role">Role</label>
                <select
                  id="edit-role"
                  className="select"
                  value={editRole}
                  onChange={(e) => setEditRole(e.target.value as UserRole)}
                  disabled={editBusy || currentAdmin?.id === editTarget.id}
                >
                  <option value="civilian">Civilian</option>
                  <option value="officer">Officer</option>
                  <option value="admin">Admin</option>
                </select>
                {currentAdmin?.id === editTarget.id && (
                  <span className="users-field-hint">
                    You cannot change your own administrator role.
                  </span>
                )}
              </div>

              <div className="users-modal-actions">
                <button
                  type="button"
                  className="btn btn-secondary btn-sm"
                  disabled={editBusy}
                  onClick={() => setEditTarget(null)}
                >
                  Cancel
                </button>
                <button
                  type="submit"
                  className="btn btn-primary btn-sm"
                  disabled={editBusy}
                >
                  {editBusy ? 'Saving...' : 'Save Changes'}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* Suspend / Activate Confirmation Modal */}
      <ConfirmModal
        open={pendingStatusAction !== null}
        title="Confirm Account Status Change"
        confirmLabel={
          statusBusy
            ? 'Updating...'
            : pendingStatusAction?.nextStatus === 'active'
              ? 'Activate'
              : 'Suspend'
        }
        danger={pendingStatusAction?.nextStatus !== 'active'}
        loading={statusBusy}
        onCancel={() => setPendingStatusAction(null)}
        onConfirm={confirmStatusChange}
      >
        <p style={{ margin: 0, fontSize: 14, color: 'var(--text-muted)' }}>
          Change <strong>{pendingStatusAction?.target.fullName}</strong> to{' '}
          <strong>{pendingStatusAction?.nextStatus}</strong>?
          {pendingStatusAction?.nextStatus !== 'active' &&
            ' All active sessions for this user will be revoked immediately.'}
        </p>
      </ConfirmModal>

      {/* Delete Confirmation Modal */}
      <ConfirmModal
        open={deleteTarget !== null}
        title="Confirm Delete User"
        confirmLabel={deleteBusy ? 'Deleting...' : 'Delete User'}
        danger
        loading={deleteBusy}
        onCancel={() => setDeleteTarget(null)}
        onConfirm={confirmDeleteUser}
      >
        <p style={{ margin: 0, fontSize: 14, color: 'var(--text-muted)' }}>
          Delete <strong>{deleteTarget?.fullName}</strong> (
          {deleteTarget?.email})? This will remove the user from the active
          directory and revoke their access. You can view or restore deactivated
          accounts under the Deactivated filter.
        </p>
      </ConfirmModal>
    </AdminLayout>
  );
}
