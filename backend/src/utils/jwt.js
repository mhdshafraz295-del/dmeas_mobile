import crypto from 'node:crypto';
import { SignJWT, jwtVerify } from 'jose';

export const JWT_ALGORITHM = 'HS256';
export const CLIENT_AUDIENCE = Object.freeze({
  mobile: 'dmeas-mobile',
  admin: 'dmeas-admin',
  applicant: 'dmeas-applicant',
});

export class JwtService {
  constructor(env) {
    this.secretKey = new TextEncoder().encode(env.JWT_ACCESS_SECRET);
    this.issuer = env.JWT_ISSUER;
    this.accessTtlSeconds = env.JWT_ACCESS_TTL_SECONDS;
  }

  async signAccessToken({ userId, role, sessionId, clientType }) {
    const audience = CLIENT_AUDIENCE[clientType];
    if (!audience) {
      throw new Error(`Unsupported JWT clientType: ${clientType}`);
    }

    return new SignJWT({
      role,
      sid: String(sessionId),
      ctype: clientType,
    })
      .setProtectedHeader({ alg: JWT_ALGORITHM, typ: 'JWT' })
      .setSubject(String(userId))
      .setIssuer(this.issuer)
      .setAudience(audience)
      .setJti(crypto.randomUUID())
      .setIssuedAt()
      .setExpirationTime(`${this.accessTtlSeconds}s`)
      .sign(this.secretKey);
  }

  async verifyAccessToken(token, { allowedAudiences } = {}) {
    const audiences = allowedAudiences ?? [
      CLIENT_AUDIENCE.mobile,
      CLIENT_AUDIENCE.admin,
    ];

    const { payload } = await jwtVerify(token, this.secretKey, {
      algorithms: [JWT_ALGORITHM],
      issuer: this.issuer,
      audience: audiences,
    });

    if (!payload.sub || !payload.role || !payload.sid || !payload.ctype) {
      throw new Error('Malformed JWT claims.');
    }

    return {
      userId: Number(payload.sub),
      role: String(payload.role),
      sessionId: Number(payload.sid),
      clientType: String(payload.ctype),
      audience: Array.isArray(payload.aud) ? payload.aud[0] : String(payload.aud),
    };
  }

  /**
   * Signs a short-lived, restricted Applicant Session JWT bound strictly to a
   * specific officer application ID and verified email address.
   */
  async signApplicantToken({ applicationId, email, ttlSeconds = 7200 }) {
    return new SignJWT({
      email,
      ctype: 'applicant',
    })
      .setProtectedHeader({ alg: JWT_ALGORITHM, typ: 'JWT' })
      .setSubject(String(applicationId))
      .setIssuer(this.issuer)
      .setAudience(CLIENT_AUDIENCE.applicant)
      .setJti(crypto.randomUUID())
      .setIssuedAt()
      .setExpirationTime(`${ttlSeconds}s`)
      .sign(this.secretKey);
  }

  async verifyApplicantToken(token) {
    const { payload } = await jwtVerify(token, this.secretKey, {
      algorithms: [JWT_ALGORITHM],
      issuer: this.issuer,
      audience: CLIENT_AUDIENCE.applicant,
    });

    if (!payload.sub || !payload.email || payload.ctype !== 'applicant') {
      throw new Error('Malformed applicant token claims.');
    }

    return {
      applicationId: Number(payload.sub),
      email: String(payload.email),
    };
  }
}
