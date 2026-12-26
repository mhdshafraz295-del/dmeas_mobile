export type UserRole = 'civilian' | 'officer' | 'admin';

export type AccountStatus =
  | 'pending_verification'
  | 'pending_activation'
  | 'active'
  | 'suspended'
  | 'deactivated';

export type OfficerApplicationStatus =
  | 'pending_email_verification'
  | 'email_verified_draft'
  | 'pending_review'
  | 'approved'
  | 'rejected';

export interface UserProfile {
  id: number;
  role: UserRole;
  fullName: string;
  email: string;
  phone: string;
  accountStatus: AccountStatus;
  emailVerified: boolean;
  createdAt: string;
  updatedAt: string;
}

export interface OfficerApplicationSummary {
  id: number;
  fullName: string;
  email: string;
  phone: string;
  officerId: string;
  department: string;
  district: string;
  emailVerified: boolean;
  emailVerifiedAt: string | null;
  applicationStatus: OfficerApplicationStatus;
  reviewedBy: number | null;
  reviewerName: string | null;
  reviewedAt: string | null;
  rejectionReason: string | null;
  approvedUserId: number | null;
  previousApplicationId: number | null;
  documentCount?: number;
  createdAt: string;
  updatedAt: string;
}

export interface ProofDocumentMetadata {
  id: number;
  applicationId: number;
  originalFilename: string;
  mimeType: string;
  fileSize: number;
  createdAt: string;
}

export interface OfficerApplicationDetailResponse {
  application: OfficerApplicationSummary;
  documents: ProofDocumentMetadata[];
  previousHistory: OfficerApplicationSummary[];
}

export interface PaginationMeta {
  page: number;
  limit: number;
  total: number;
  totalPages: number;
}

export interface PaginatedResponse<T> {
  items: T[];
  pagination: PaginationMeta;
}

export interface ApiSuccessEnvelope<T> {
  success: true;
  message: string;
  data: T;
  timestamp: string;
}

export interface ApiErrorEnvelope {
  success: false;
  error: {
    code: string;
    message: string;
    details?: unknown;
  };
  timestamp: string;
}
