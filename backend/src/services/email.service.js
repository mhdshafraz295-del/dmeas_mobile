import nodemailer from 'nodemailer';
import { AppError } from '../utils/appError.js';

/**
 * Real SMTP email delivery service.
 *
 * Never fakes delivery and never logs raw verification/reset tokens.
 * When SMTP credentials are not configured in the external env file, throws
 * an honest HTTP 503 EMAIL_SERVICE_UNAVAILABLE error.
 */
export class EmailService {
  constructor(env, { transporter } = {}) {
    this.appPublicBaseUrl = env.APP_PUBLIC_BASE_URL;
    this.fromAddress = env.SMTP_FROM;
    this.transporter = transporter ?? this.#createRealTransporter(env);
  }

  #createRealTransporter(env) {
    if (!env.SMTP_HOST || !env.SMTP_PORT || !env.SMTP_USER || !env.SMTP_PASS || !env.SMTP_FROM) {
      return null;
    }

    return nodemailer.createTransport({
      host: env.SMTP_HOST,
      port: env.SMTP_PORT,
      secure: Boolean(env.SMTP_SECURE),
      family: 4,
      auth: {
        user: env.SMTP_USER,
        pass: env.SMTP_PASS,
      },
      connectionTimeout: 10000,
      greetingTimeout: 10000,
      socketTimeout: 15000,
    });
  }

  get isConfigured() {
    return this.transporter !== null;
  }

  async #sendMail({ to, subject, text, html }) {
    if (!this.transporter) {
      throw new AppError(
        'Email delivery service is not configured. No email was sent.',
        {
          statusCode: 503,
          code: 'EMAIL_SERVICE_UNAVAILABLE',
        }
      );
    }

    try {
      await this.transporter.sendMail({
        from: this.fromAddress || 'no-reply@dmeas.local',
        to,
        subject,
        text,
        html,
        encoding: 'utf-8',
      });
    } catch (err) {
      const code = err?.code || err?.responseCode || 'SMTP_ERROR';
      const detail = err?.response || err?.message || 'Unknown SMTP failure';
      console.error(
        `[DMEAS][SMTP] Delivery failed (code=${code}): ${detail}`
      );
      throw new AppError(
        `Unable to deliver email through the configured provider (${code}).`,
        {
          statusCode: 503,
          code: 'EMAIL_DELIVERY_FAILED',
          details: { smtpCode: code, reason: String(detail).slice(0, 240) },
        }
      );
    }
  }

  async sendCivilianVerificationEmail({ to, fullName, rawToken, ttlMinutes }) {
    const verificationUrl = `${this.appPublicBaseUrl}/#/verify-email?token=${encodeURIComponent(rawToken)}`;
    await this.#sendMail({
      to,
      subject: 'DMEAS — Verify your email address',
      text: [
        `Hello ${fullName},`,
        '',
        'Please verify your email address to activate your DMEAS Civilian account:',
        verificationUrl,
        '',
        `This single-use link expires in ${ttlMinutes} minutes.`,
        'If you did not create a DMEAS account, you may ignore this email.',
      ].join('\n'),
      html: [
        `<p>Hello ${escapeHtml(fullName)},</p>`,
        '<p>Please verify your email address to activate your DMEAS Civilian account:</p>',
        `<p><a href="${verificationUrl}">Verify Email Address</a></p>`,
        `<p>This single-use link expires in ${ttlMinutes} minutes.</p>`,
        '<p>If you did not create a DMEAS account, you may ignore this email.</p>',
      ].join(''),
    });
  }

  async sendPasswordResetEmail({ to, fullName, rawToken, ttlMinutes }) {
    const resetUrl = `${this.appPublicBaseUrl}/#/reset-password?token=${encodeURIComponent(rawToken)}`;
    await this.#sendMail({
      to,
      subject: 'DMEAS — Password reset request',
      text: [
        `Hello ${fullName},`,
        '',
        'We received a request to reset your DMEAS account password:',
        resetUrl,
        '',
        `This single-use link expires in ${ttlMinutes} minutes.`,
        'If you did not request a password reset, you may safely ignore this email.',
      ].join('\n'),
      html: [
        `<p>Hello ${escapeHtml(fullName)},</p>`,
        '<p>We received a request to reset your DMEAS account password:</p>',
        `<p><a href="${resetUrl}">Reset Password</a></p>`,
        `<p>This single-use link expires in ${ttlMinutes} minutes.</p>`,
        '<p>If you did not request a password reset, you may safely ignore this email.</p>',
      ].join(''),
    });
  }

  async sendOfficerApplicationVerificationEmail({ to, fullName, rawToken, ttlMinutes }) {
    const verifyUrl = `${this.appPublicBaseUrl}/#/officer-application/verify-email?token=${encodeURIComponent(rawToken)}`;
    await this.#sendMail({
      to,
      subject: 'DMEAS — Verify your Emergency Officer application email',
      text: [
        `Hello ${fullName},`,
        '',
        'Verify your email address to unlock employment proof upload for your DMEAS Emergency Officer application:',
        verifyUrl,
        '',
        `This single-use link expires in ${ttlMinutes} minutes.`,
        'Submitting an application does not grant officer access; administrator approval is mandatory.',
      ].join('\n'),
      html: [
        `<p>Hello ${escapeHtml(fullName)},</p>`,
        '<p>Verify your email address to unlock employment proof upload for your DMEAS Emergency Officer application:</p>',
        `<p><a href="${verifyUrl}">Verify Application Email</a></p>`,
        `<p>This single-use link expires in ${ttlMinutes} minutes.</p>`,
        '<p>Submitting an application does not grant officer access; administrator approval is mandatory.</p>',
      ].join(''),
    });
  }

  async sendOfficerStatusAccessEmail({ to, fullName, rawToken, ttlMinutes }) {
    const statusUrl = `${this.appPublicBaseUrl}/#/officer-application/status?token=${encodeURIComponent(rawToken)}`;
    await this.#sendMail({
      to,
      subject: 'DMEAS — Secure link to check your Officer application status',
      text: [
        `Hello ${fullName},`,
        '',
        'Use this single-use secure link to check your DMEAS Emergency Officer application status:',
        statusUrl,
        '',
        `This link expires in ${ttlMinutes} minutes.`,
      ].join('\n'),
      html: [
        `<p>Hello ${escapeHtml(fullName)},</p>`,
        '<p>Use this single-use secure link to check your DMEAS Emergency Officer application status:</p>',
        `<p><a href="${statusUrl}">Check Application Status</a></p>`,
        `<p>This link expires in ${ttlMinutes} minutes.</p>`,
      ].join(''),
    });
  }

  async sendOfficerActivationEmail({ to, fullName, rawToken, ttlHours }) {
    const activateUrl = `${this.appPublicBaseUrl}/#/officer-activation?token=${encodeURIComponent(rawToken)}`;
    await this.#sendMail({
      to,
      subject: 'DMEAS — Your Emergency Officer application was approved',
      text: [
        `Hello ${fullName},`,
        '',
        'Your DMEAS Emergency Officer application has been approved by an administrator.',
        'Use this single-use link to set your password and activate your officer account:',
        activateUrl,
        '',
        `This activation link expires in ${ttlHours} hours.`,
      ].join('\n'),
      html: [
        `<p>Hello ${escapeHtml(fullName)},</p>`,
        '<p>Your DMEAS Emergency Officer application has been approved by an administrator.</p>',
        '<p>Use this single-use link to set your password and activate your officer account:</p>',
        `<p><a href="${activateUrl}">Activate Officer Account</a></p>`,
        `<p>This activation link expires in ${ttlHours} hours.</p>`,
      ].join(''),
    });
  }

  async sendEmergencyAlertEmail({
    to,
    fullName,
    title,
    titleSi = null,
    titleTa = null,
    message,
    messageSi = null,
    messageTa = null,
    disasterType,
    severity,
    targetDistricts,
    createdAt,
  }) {
    const severityUpper = String(severity || 'moderate').toUpperCase();
    const severityStyles = {
      critical: { accent: '#DC2626', pillBg: '#FEF2F2', pillText: '#B91C1C' },
      high: { accent: '#EA580C', pillBg: '#FFF7ED', pillText: '#C2410C' },
      moderate: { accent: '#D97706', pillBg: '#FFFBEB', pillText: '#B45309' },
      low: { accent: '#0284C7', pillBg: '#F0F9FF', pillText: '#0369A1' },
    };
    const palette = severityStyles[severity] || severityStyles.moderate;
    const districtLabel =
      Array.isArray(targetDistricts) && targetDistricts.includes('ALL')
        ? 'All Districts (National Broadcast)'
        : Array.isArray(targetDistricts)
          ? targetDistricts.join(', ')
          : String(targetDistricts || '');
    const disasterLabel = String(disasterType || 'other').replace(
      /^\w/,
      (c) => c.toUpperCase()
    );
    const issuedStr = createdAt
      ? new Date(createdAt).toUTCString()
      : new Date().toUTCString();
    const escapedMessageHtml = escapeHtml(message).replace(/\r?\n/g, '<br />');

    const safeTitleSi = typeof titleSi === 'string' ? titleSi.trim() : '';
    const safeMessageSi = typeof messageSi === 'string' ? messageSi.trim() : '';
    const safeTitleTa = typeof titleTa === 'string' ? titleTa.trim() : '';
    const safeMessageTa = typeof messageTa === 'string' ? messageTa.trim() : '';

    const hasSi = Boolean(safeTitleSi || safeMessageSi);
    const hasTa = Boolean(safeTitleTa || safeMessageTa);

    const siHtmlBlock = hasSi
      ? `
        <div style="padding: 14px 18px; background-color: #FAFAFA; border: 1px solid #E4E4E7; border-radius: 8px; margin-bottom: 14px;">
          <div style="font-size: 11px; font-weight: 700; color: #71717A; text-transform: uppercase; letter-spacing: 0.04em; margin-bottom: 6px;">සිංහල (Sinhala)</div>
          ${safeTitleSi ? `<div style="font-size: 15px; font-weight: 700; color: #18181B; margin-bottom: 6px;">${escapeHtml(safeTitleSi)}</div>` : ''}
          ${safeMessageSi ? `<div style="font-size: 14px; line-height: 1.65; color: #18181B;">${escapeHtml(safeMessageSi).replace(/\r?\n/g, '<br />')}</div>` : ''}
        </div>`
      : '';

    const taHtmlBlock = hasTa
      ? `
        <div style="padding: 14px 18px; background-color: #FAFAFA; border: 1px solid #E4E4E7; border-radius: 8px; margin-bottom: 14px;">
          <div style="font-size: 11px; font-weight: 700; color: #71717A; text-transform: uppercase; letter-spacing: 0.04em; margin-bottom: 6px;">தமிழ் (Tamil)</div>
          ${safeTitleTa ? `<div style="font-size: 15px; font-weight: 700; color: #18181B; margin-bottom: 6px;">${escapeHtml(safeTitleTa)}</div>` : ''}
          ${safeMessageTa ? `<div style="font-size: 14px; line-height: 1.65; color: #18181B;">${escapeHtml(safeMessageTa).replace(/\r?\n/g, '<br />')}</div>` : ''}
        </div>`
      : '';

    const textParts = [
      `DMEAS EMERGENCY ALERT — ${severityUpper}`,
      '',
      `Title: ${title}`,
      `Disaster Type: ${disasterLabel}`,
      `Severity: ${severityUpper}`,
      `Target Districts: ${districtLabel}`,
      `Issued: ${issuedStr}`,
      '',
      message,
    ];
    if (hasSi) {
      textParts.push('', '--- සිංහල (Sinhala) ---');
      if (safeTitleSi) textParts.push(safeTitleSi);
      if (safeMessageSi) textParts.push(safeMessageSi);
    }
    if (hasTa) {
      textParts.push('', '--- தமிழ் (Tamil) ---');
      if (safeTitleTa) textParts.push(safeTitleTa);
      if (safeMessageTa) textParts.push(safeMessageTa);
    }
    textParts.push('', '---', 'DMEAS Emergency Alert System');

    await this.#sendMail({
      to,
      subject: `[DMEAS ${severityUpper}] ${title}`,
      text: textParts.join('\n'),
      html: `<!doctype html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
</head>
<body style="margin: 0; padding: 0; background-color: #F4F4F5;">
        <table role="presentation" cellpadding="0" cellspacing="0" width="100%" style="background-color: #F4F4F5; padding: 28px 16px; font-family: Inter, 'Segoe UI', Arial, sans-serif;">
          <tr>
            <td align="center">
              <table role="presentation" cellpadding="0" cellspacing="0" width="600" style="max-width: 600px; width: 100%; background-color: #FFFFFF; border: 1px solid #E4E4E7; border-radius: 10px; overflow: hidden;">
                <tr>
                  <td style="height: 4px; background-color: ${palette.accent}; font-size: 0; line-height: 0;">&nbsp;</td>
                </tr>
                <tr>
                  <td style="padding: 24px 28px 20px;">
                    <div style="margin-bottom: 14px;">
                      <span style="display: inline-block; padding: 4px 10px; border-radius: 999px; background-color: ${palette.pillBg}; color: ${palette.pillText}; font-size: 11px; font-weight: 700; letter-spacing: 0.05em; text-transform: uppercase;">${escapeHtml(severityUpper)}</span>
                      <span style="display: inline-block; margin-left: 6px; padding: 4px 10px; border-radius: 999px; background-color: #F4F4F5; color: #52525B; font-size: 11px; font-weight: 600;">${escapeHtml(disasterLabel)}</span>
                    </div>

                    <h1 style="margin: 0 0 12px; font-size: 20px; font-weight: 700; line-height: 1.3; color: #18181B;">
                      ${escapeHtml(title)}
                    </h1>

                    ${fullName ? `<p style="margin: 0 0 14px; font-size: 14px; line-height: 1.5; color: #52525B;">Hello ${escapeHtml(fullName)},</p>` : ''}

                    <div style="padding: 16px 18px; background-color: #FAFAFA; border: 1px solid #E4E4E7; border-radius: 8px; font-size: 14px; line-height: 1.65; color: #18181B; margin-bottom: 16px;">
                      ${escapedMessageHtml}
                    </div>

                    ${siHtmlBlock}
                    ${taHtmlBlock}

                    <table role="presentation" cellpadding="0" cellspacing="0" width="100%" style="border-top: 1px solid #E4E4E7; font-size: 13px;">
                      <tr>
                        <td style="padding: 10px 12px 6px 0; color: #71717A; width: 130px; vertical-align: top;">Target Districts</td>
                        <td style="padding: 10px 0 6px; color: #18181B; font-weight: 600;">${escapeHtml(districtLabel)}</td>
                      </tr>
                      <tr>
                        <td style="padding: 6px 12px 0 0; color: #71717A; vertical-align: top;">Issued At (UTC)</td>
                        <td style="padding: 6px 0 0; color: #18181B; font-weight: 500;">${escapeHtml(issuedStr)}</td>
                      </tr>
                    </table>
                  </td>
                </tr>
                <tr>
                  <td style="padding: 14px 28px; background-color: #FAFAFA; border-top: 1px solid #E4E4E7; font-size: 12px; color: #71717A;">
                    DMEAS Emergency Alert System
                  </td>
                </tr>
              </table>
            </td>
          </tr>
        </table>
</body>
</html>`,
    });
  }

  async sendIncidentDispatchEmail({
    to,
    recipientName,
    incident,
    matchedService,
    helpNearbyCount,
    routeAlertNearbyCount,
  }) {
    const sevLabel = String(incident.severity || 'high').toUpperCase();
    const svcLabel = String(matchedService || 'dmc').toUpperCase();
    const sosPrefix = incident.isSos ? '[SOS] ' : '';
    const subject = `${sosPrefix}[${sevLabel} · ${svcLabel}] DMEAS Incident #${incident.id} — ${incident.district}`;
    const coords =
      incident.latitude !== null && incident.longitude !== null
        ? `${incident.latitude}, ${incident.longitude}`
        : 'Not provided';

    await this.#sendMail({
      to,
      subject,
      text: [
        `Hello ${recipientName || 'Responder'},`,
        '',
        `${sosPrefix}New incident #${incident.id} routed to ${svcLabel}.`,
        `Type: ${incident.disasterType} | Severity: ${sevLabel}`,
        `District: ${incident.district}`,
        `Location: ${incident.locationText}`,
        `Coordinates: ${coords}`,
        `Nearby civilians (<=1 km help): ${helpNearbyCount} | (1-5 km route alert): ${routeAlertNearbyCount}`,
        '',
        incident.description,
        '',
        '— DMEAS Emergency Dispatch',
      ].join('\n'),
      html: `<!DOCTYPE html><html lang="en"><head><meta charset="UTF-8" /></head><body style="margin:0;padding:24px;background:#F4F4F5;font-family:Inter,'Segoe UI',Arial,sans-serif;color:#18181B;">
        <div style="max-width:560px;margin:0 auto;background:#FFFFFF;border:1px solid #E4E4E7;border-radius:10px;overflow:hidden;">
          <div style="height:4px;background:${incident.isSos || incident.severity === 'critical' ? '#DC2626' : '#EA580C'};"></div>
          <div style="padding:24px;">
            <p style="margin:0 0 8px;font-size:12px;font-weight:700;color:#71717A;text-transform:uppercase;">${escapeHtml(`${sosPrefix}${sevLabel} · ${svcLabel} DISPATCH`)}</p>
            <h2 style="margin:0 0 12px;font-size:18px;">Incident #${escapeHtml(incident.id)} — ${escapeHtml(incident.district)}</h2>
            <p style="margin:0 0 14px;font-size:14px;line-height:1.5;color:#27272A;">${escapeHtml(incident.description)}</p>
            <table role="presentation" cellpadding="0" cellspacing="0" width="100%" style="border-top:1px solid #E4E4E7;font-size:13px;">
              <tr><td style="padding:8px 8px 4px 0;color:#71717A;">Location</td><td style="padding:8px 0 4px;font-weight:600;">${escapeHtml(incident.locationText)}</td></tr>
              <tr><td style="padding:4px 8px 4px 0;color:#71717A;">Coordinates</td><td style="padding:4px 0;">${escapeHtml(coords)}</td></tr>
              <tr><td style="padding:4px 8px 0 0;color:#71717A;">Geo-Alerts</td><td style="padding:4px 0 0;">${helpNearbyCount} within 1 km · ${routeAlertNearbyCount} within 1–5 km</td></tr>
            </table>
          </div>
        </div>
      </body></html>`,
    });
  }
}

function escapeHtml(value) {
  return String(value)
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}
