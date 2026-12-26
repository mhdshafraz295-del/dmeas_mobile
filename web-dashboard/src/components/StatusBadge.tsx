import type { AccountStatus, OfficerApplicationStatus } from '../types/api';

const STATUS_META: Record<
  AccountStatus | OfficerApplicationStatus,
  { label: string; tone: 'info' | 'warning' | 'success' | 'danger' }
> = {
  pending_email_verification: { label: 'Unverified Email', tone: 'warning' },
  email_verified_draft: { label: 'Draft (Verified)', tone: 'info' },
  pending_review: { label: 'Pending Review', tone: 'warning' },
  approved: { label: 'Approved', tone: 'success' },
  rejected: { label: 'Rejected', tone: 'danger' },
  pending_verification: { label: 'Pending Verification', tone: 'warning' },
  pending_activation: { label: 'Pending Activation', tone: 'info' },
  active: { label: 'Active', tone: 'success' },
  suspended: { label: 'Suspended', tone: 'warning' },
  deactivated: { label: 'Deactivated', tone: 'danger' },
};

export function StatusBadge({
  status,
}: {
  status: AccountStatus | OfficerApplicationStatus;
}) {
  const meta = STATUS_META[status] ?? { label: status, tone: 'info' as const };
  return <span className={`badge badge-${meta.tone}`}>{meta.label}</span>;
}
