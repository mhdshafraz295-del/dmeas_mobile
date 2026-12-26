import type { ApiErrorEnvelope, ApiSuccessEnvelope } from '../types/api';

const API_BASE_URL = (
  import.meta.env.VITE_API_BASE_URL || 'http://127.0.0.1:5000'
).replace(/\/+$/, '');

export class ApiRequestError extends Error {
  readonly status: number;
  readonly code: string;

  constructor(message: string, status: number, code: string) {
    super(message);
    this.name = 'ApiRequestError';
    this.status = status;
    this.code = code;
  }
}

/**
 * Reads the non-HttpOnly double-submit CSRF cookie (never stores tokens in localStorage).
 */
export function readCsrfCookie(): string | null {
  const match = document.cookie
    .split(';')
    .map((part) => part.trim())
    .find((part) => part.startsWith('dmeas_admin_csrf='));
  if (!match) {
    return null;
  }
  return decodeURIComponent(match.slice('dmeas_admin_csrf='.length));
}

export interface TokenBridge {
  getAccessToken: () => string | null;
  getCsrfToken: () => string | null;
  tryRefreshSession: () => Promise<string | null>;
}

let bridge: TokenBridge = {
  getAccessToken: () => null,
  getCsrfToken: () => null,
  tryRefreshSession: async () => null,
};

export function registerTokenBridge(nextBridge: TokenBridge) {
  bridge = nextBridge;
}

interface RequestOptions {
  method?: 'GET' | 'POST' | 'PATCH' | 'PUT' | 'DELETE';
  body?: unknown;
  auth?: boolean;
  includeCsrf?: boolean;
  retryOnUnauthorized?: boolean;
}

export async function apiRequest<T>(
  path: string,
  options: RequestOptions = {}
): Promise<ApiSuccessEnvelope<T>> {
  const {
    method = 'GET',
    body,
    auth = true,
    includeCsrf = false,
    retryOnUnauthorized = true,
  } = options;

  const headers: Record<string, string> = {};
  if (body !== undefined) {
    headers['Content-Type'] = 'application/json';
  }
  if (auth) {
    const token = bridge.getAccessToken();
    if (token) {
      headers.Authorization = `Bearer ${token}`;
    }
  }
  if (includeCsrf) {
    const csrf = bridge.getCsrfToken() || readCsrfCookie();
    if (csrf) {
      headers['X-CSRF-Token'] = csrf;
    }
  }

  let response: Response;
  try {
    response = await fetch(`${API_BASE_URL}${path}`, {
      method,
      headers,
      credentials: 'include',
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });
  } catch {
    throw new ApiRequestError(
      'Unable to reach the DMEAS backend API.',
      0,
      'NETWORK_UNAVAILABLE'
    );
  }

  if (response.status === 401 && auth && retryOnUnauthorized) {
    const refreshedAccess = await bridge.tryRefreshSession();
    if (refreshedAccess) {
      return apiRequest<T>(path, { ...options, retryOnUnauthorized: false });
    }
  }

  const parsed = (await response.json().catch(() => null)) as
    | ApiSuccessEnvelope<T>
    | ApiErrorEnvelope
    | null;

  if (!response.ok || !parsed || !parsed.success) {
    const errBody = parsed && !parsed.success ? parsed.error : null;
    throw new ApiRequestError(
      errBody?.message || `Request failed (${response.status}).`,
      response.status,
      errBody?.code || 'REQUEST_FAILED'
    );
  }

  return parsed;
}

/**
 * Authorized binary download for private employment proof documents.
 */
export async function downloadAuthorizedDocument(
  applicationId: number,
  documentId: number
): Promise<{ blob: Blob; contentType: string }> {
  const token = bridge.getAccessToken();
  const headers: Record<string, string> = {};
  if (token) {
    headers.Authorization = `Bearer ${token}`;
  }

  const response = await fetch(
    `${API_BASE_URL}/api/admin/officer-applications/${applicationId}/documents/${documentId}`,
    {
      method: 'GET',
      headers,
      credentials: 'include',
    }
  );

  if (!response.ok) {
    const parsed = (await response.json().catch(() => null)) as ApiErrorEnvelope | null;
    throw new ApiRequestError(
      parsed?.error?.message || 'Unable to download proof document.',
      response.status,
      parsed?.error?.code || 'DOWNLOAD_FAILED'
    );
  }

  const blob = await response.blob();
  return {
    blob,
    contentType: response.headers.get('content-type') || 'application/octet-stream',
  };
}

/**
 * Authorized CSV export download with automatic 401 refresh retry.
 */
export async function downloadAuthorizedCsv(
  path: string,
  retryOnUnauthorized = true
): Promise<{ blob: Blob; filename: string | null }> {
  const token = bridge.getAccessToken();
  const headers: Record<string, string> = {};
  if (token) {
    headers.Authorization = `Bearer ${token}`;
  }

  let response: Response;
  try {
    response = await fetch(`${API_BASE_URL}${path}`, {
      method: 'GET',
      headers,
      credentials: 'include',
    });
  } catch {
    throw new ApiRequestError(
      'Unable to reach the DMEAS backend API.',
      0,
      'NETWORK_UNAVAILABLE'
    );
  }

  if (response.status === 401 && retryOnUnauthorized) {
    const refreshed = await bridge.tryRefreshSession();
    if (refreshed) {
      return downloadAuthorizedCsv(path, false);
    }
  }

  if (!response.ok) {
    const parsed = (await response.json().catch(() => null)) as ApiErrorEnvelope | null;
    throw new ApiRequestError(
      parsed?.error?.message || `Export failed (${response.status}).`,
      response.status,
      parsed?.error?.code || 'EXPORT_FAILED'
    );
  }

  const disposition = response.headers.get('content-disposition') || '';
  const match = disposition.match(/filename="?([^"]+)"?/i);
  const blob = await response.blob();

  return {
    blob,
    filename: match ? match[1] : null,
  };
}
