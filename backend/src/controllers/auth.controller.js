import {
  ADMIN_CSRF_COOKIE_NAME,
  ADMIN_REFRESH_COOKIE_NAME,
  assertValidAdminCsrf,
} from '../middleware/csrf.js';
import { sendSuccess } from '../utils/apiResponse.js';
import { AppError } from '../utils/appError.js';
import { generateSecureToken } from '../utils/crypto.js';

export class AuthController {
  constructor({ env, authService, jwtService }) {
    this.env = env;
    this.authService = authService;
    this.jwtService = jwtService;
    this.allowedOrigins = new Set(env.ALLOWED_ORIGINS);
  }

  #getClientIp(req) {
    return req.ip || req.socket?.remoteAddress || null;
  }

  #setAdminCookies(res, { refreshToken, csrfToken }) {
    const isProd = this.env.NODE_ENV === 'production';
    const maxAgeMs = this.env.REFRESH_TOKEN_TTL_DAYS * 24 * 60 * 60 * 1000;

    res.cookie(ADMIN_REFRESH_COOKIE_NAME, refreshToken, {
      httpOnly: true,
      secure: isProd,
      sameSite: 'strict',
      path: '/api/auth',
      maxAge: maxAgeMs,
    });

    res.cookie(ADMIN_CSRF_COOKIE_NAME, csrfToken, {
      httpOnly: false,
      secure: isProd,
      sameSite: 'strict',
      path: '/',
      maxAge: maxAgeMs,
    });
  }

  #clearAdminCookies(res) {
    const isProd = this.env.NODE_ENV === 'production';
    res.clearCookie(ADMIN_REFRESH_COOKIE_NAME, {
      httpOnly: true,
      secure: isProd,
      sameSite: 'strict',
      path: '/api/auth',
    });
    res.clearCookie(ADMIN_CSRF_COOKIE_NAME, {
      httpOnly: false,
      secure: isProd,
      sameSite: 'strict',
      path: '/',
    });
  }

  register = async (req, res) => {
    const result = await this.authService.registerCivilian({
      fullName: req.body.fullName,
      email: req.body.email,
      phone: req.body.phone,
      password: req.body.password,
      ipAddress: this.#getClientIp(req),
    });

    return sendSuccess(res, {
      statusCode: 202,
      message: result.message,
      data: null,
    });
  };

  verifyEmail = async (req, res) => {
    const result = await this.authService.verifyCivilianEmail({
      token: req.body.token,
      ipAddress: this.#getClientIp(req),
    });

    return sendSuccess(res, {
      statusCode: 200,
      message: result.message,
      data: null,
    });
  };

  resendVerification = async (req, res) => {
    const result = await this.authService.resendVerificationEmail({
      email: req.body.email,
      ipAddress: this.#getClientIp(req),
    });

    return sendSuccess(res, {
      statusCode: 200,
      message: result.message,
      data: null,
    });
  };

  loginMobile = async (req, res) => {
    const data = await this.authService.loginMobile({
      email: req.body.email,
      password: req.body.password,
      ipAddress: this.#getClientIp(req),
    });

    return sendSuccess(res, {
      statusCode: 200,
      message: 'Signed in successfully.',
      data,
    });
  };

  loginAdmin = async (req, res) => {
    const result = await this.authService.loginAdmin({
      email: req.body.email,
      password: req.body.password,
      ipAddress: this.#getClientIp(req),
    });

    const csrfToken = generateSecureToken(32);
    this.#setAdminCookies(res, {
      refreshToken: result.refreshToken,
      csrfToken,
    });

    // Admin refresh token is transported strictly in an HttpOnly cookie,
    // never returned in JSON or stored in browser localStorage.
    return sendSuccess(res, {
      statusCode: 200,
      message: 'Administrator signed in successfully.',
      data: {
        accessToken: result.accessToken,
        tokenType: result.tokenType,
        expiresIn: result.expiresIn,
        csrfToken,
        user: result.user,
      },
    });
  };

  refresh = async (req, res) => {
    const adminCookieToken = req.cookies?.[ADMIN_REFRESH_COOKIE_NAME];
    const bodyToken = req.body?.refreshToken;

    if (adminCookieToken && bodyToken) {
      throw new AppError('Conflicting refresh token transport detected.', {
        statusCode: 400,
        code: 'INVALID_REQUEST',
      });
    }

    if (adminCookieToken) {
      assertValidAdminCsrf(req, this.allowedOrigins);
      const rotated = await this.authService.refreshSession({
        clientType: 'admin',
        rawRefreshToken: adminCookieToken,
        ipAddress: this.#getClientIp(req),
      });

      const nextCsrfToken = generateSecureToken(32);
      this.#setAdminCookies(res, {
        refreshToken: rotated.refreshToken,
        csrfToken: nextCsrfToken,
      });

      return sendSuccess(res, {
        statusCode: 200,
        message: 'Administrator session refreshed.',
        data: {
          accessToken: rotated.accessToken,
          tokenType: rotated.tokenType,
          expiresIn: rotated.expiresIn,
          csrfToken: nextCsrfToken,
          user: rotated.user,
        },
      });
    }

    const rotated = await this.authService.refreshSession({
      clientType: 'mobile',
      rawRefreshToken: bodyToken,
      ipAddress: this.#getClientIp(req),
    });

    return sendSuccess(res, {
      statusCode: 200,
      message: 'Session refreshed.',
      data: rotated,
    });
  };

  logout = async (req, res) => {
    const adminCookieToken = req.cookies?.[ADMIN_REFRESH_COOKIE_NAME];
    const bodyToken = req.body?.refreshToken;

    let authContext = null;
    const authHeader = req.headers.authorization;
    if (authHeader?.startsWith('Bearer ')) {
      try {
        authContext = await this.jwtService.verifyAccessToken(
          authHeader.slice('Bearer '.length).trim()
        );
      } catch {
        // Ignore invalid/expired access token during logout; still revoke refresh token.
      }
    }

    if (adminCookieToken) {
      assertValidAdminCsrf(req, this.allowedOrigins);
      const result = await this.authService.logout({
        clientType: 'admin',
        rawRefreshToken: adminCookieToken,
        authContext,
        ipAddress: this.#getClientIp(req),
      });
      this.#clearAdminCookies(res);
      return sendSuccess(res, {
        statusCode: 200,
        message: result.message,
        data: null,
      });
    }

    const clientType = authContext?.clientType ?? 'mobile';
    const result = await this.authService.logout({
      clientType,
      rawRefreshToken: bodyToken,
      authContext,
      ipAddress: this.#getClientIp(req),
    });

    return sendSuccess(res, {
      statusCode: 200,
      message: result.message,
      data: null,
    });
  };

  forgotPassword = async (req, res) => {
    const result = await this.authService.forgotPassword({
      email: req.body.email,
      ipAddress: this.#getClientIp(req),
    });

    return sendSuccess(res, {
      statusCode: 200,
      message: result.message,
      data: null,
    });
  };

  resetPassword = async (req, res) => {
    const result = await this.authService.resetPassword({
      token: req.body.token,
      newPassword: req.body.newPassword,
      ipAddress: this.#getClientIp(req),
    });

    return sendSuccess(res, {
      statusCode: 200,
      message: result.message,
      data: null,
    });
  };

  updateLocation = async (req, res) => {
    const location = await this.authService.updateUserLocation({
      userId: req.auth.userId,
      latitude: req.body.latitude,
      longitude: req.body.longitude,
    });

    return sendSuccess(res, {
      statusCode: 200,
      message: 'Location updated.',
      data: { location },
    });
  };
}
