import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useRef,
  useState,
  type ReactNode,
} from 'react';
import {
  apiRequest,
  readCsrfCookie,
  registerTokenBridge,
} from '../api/client';
import type { UserProfile } from '../types/api';

interface AdminLoginPayload {
  accessToken: string;
  tokenType: string;
  expiresIn: number;
  csrfToken: string;
  user: UserProfile;
}

interface AuthContextValue {
  user: UserProfile | null;
  isInitializing: boolean;
  login: (email: string, password: string) => Promise<void>;
  logout: () => Promise<void>;
  refreshProfile: () => Promise<void>;
}

const AuthContext = createContext<AuthContextValue | null>(null);

/**
 * Memory-only Admin Auth Context.
 * Access tokens and CSRF tokens are NEVER stored in localStorage or sessionStorage.
 * Refresh tokens are managed strictly via HttpOnly; SameSite=Strict cookies.
 */
export function AuthProvider({ children }: { children: ReactNode }) {
  const [user, setUser] = useState<UserProfile | null>(null);
  const [isInitializing, setIsInitializing] = useState(true);

  const accessTokenRef = useRef<string | null>(null);
  const csrfTokenRef = useRef<string | null>(null);
  const refreshInFlightRef = useRef<Promise<string | null> | null>(null);

  const clearMemoryAuth = useCallback(() => {
    accessTokenRef.current = null;
    csrfTokenRef.current = null;
    setUser(null);
  }, []);

  const tryRefreshSession = useCallback(async (): Promise<string | null> => {
    const csrf = csrfTokenRef.current || readCsrfCookie();
    if (!csrf) {
      clearMemoryAuth();
      return null;
    }

    if (refreshInFlightRef.current) {
      return refreshInFlightRef.current;
    }

    const promise = (async () => {
      try {
        const res = await apiRequest<AdminLoginPayload>('/api/auth/refresh', {
          method: 'POST',
          auth: false,
          includeCsrf: true,
          retryOnUnauthorized: false,
        });
        if (res.data.user.role !== 'admin') {
          clearMemoryAuth();
          return null;
        }
        accessTokenRef.current = res.data.accessToken;
        csrfTokenRef.current = res.data.csrfToken;
        setUser(res.data.user);
        return res.data.accessToken;
      } catch {
        clearMemoryAuth();
        return null;
      } finally {
        refreshInFlightRef.current = null;
      }
    })();

    refreshInFlightRef.current = promise;
    return promise;
  }, [clearMemoryAuth]);

  useEffect(() => {
    registerTokenBridge({
      getAccessToken: () => accessTokenRef.current,
      getCsrfToken: () => csrfTokenRef.current,
      tryRefreshSession,
    });
  }, [tryRefreshSession]);

  useEffect(() => {
    let mounted = true;
    (async () => {
      await tryRefreshSession();
      if (mounted) {
        setIsInitializing(false);
      }
    })();
    return () => {
      mounted = false;
    };
  }, [tryRefreshSession]);

  const login = useCallback(async (email: string, password: string) => {
    const res = await apiRequest<AdminLoginPayload>('/api/auth/admin/login', {
      method: 'POST',
      auth: false,
      body: { email, password },
      retryOnUnauthorized: false,
    });

    if (res.data.user.role !== 'admin') {
      throw new Error('Administrator authorization required.');
    }

    accessTokenRef.current = res.data.accessToken;
    csrfTokenRef.current = res.data.csrfToken;
    setUser(res.data.user);
  }, []);

  const logout = useCallback(async () => {
    try {
      await apiRequest<null>('/api/auth/logout', {
        method: 'POST',
        auth: true,
        includeCsrf: true,
        retryOnUnauthorized: false,
      });
    } catch {
      // Clear local memory state even if session was already revoked.
    } finally {
      clearMemoryAuth();
    }
  }, [clearMemoryAuth]);

  const refreshProfile = useCallback(async () => {
    const res = await apiRequest<{ user: UserProfile }>('/api/users/me');
    setUser(res.data.user);
  }, []);

  return (
    <AuthContext.Provider
      value={{ user, isInitializing, login, logout, refreshProfile }}
    >
      {children}
    </AuthContext.Provider>
  );
}

export function useAuth() {
  const ctx = useContext(AuthContext);
  if (!ctx) {
    throw new Error('useAuth must be used inside AuthProvider');
  }
  return ctx;
}
