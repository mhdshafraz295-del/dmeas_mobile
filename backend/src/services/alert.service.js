import { AppError } from '../utils/appError.js';

function parseTargetDistricts(raw) {
  if (Array.isArray(raw)) return raw;
  if (typeof raw === 'string') {
    try {
      const parsed = JSON.parse(raw);
      return Array.isArray(parsed) ? parsed : [];
    } catch {
      return [];
    }
  }
  return [];
}

function toIso(value) {
  if (!value) return null;
  return value instanceof Date ? value.toISOString() : String(value);
}

function toNullableNum(value) {
  if (value === null || value === undefined || value === '') return null;
  const num = Number(value);
  return Number.isNaN(num) ? null : num;
}

function mapAlertRow(row, { sanitizeForCivilian = false } = {}) {
  const base = {
    id: Number(row.id),
    title: row.title,
    title_si: row.title_si ?? null,
    title_ta: row.title_ta ?? null,
    message: row.message,
    message_si: row.message_si ?? null,
    message_ta: row.message_ta ?? null,
    disasterType: row.disaster_type,
    severity: row.severity,
    targetDistricts: parseTargetDistricts(row.target_districts),
    status: row.status,
    alertScope: row.alert_scope ?? 'district',
    latitude: toNullableNum(row.latitude),
    longitude: toNullableNum(row.longitude),
    radiusKm: toNullableNum(row.radius_km),
    sourceIncidentId:
      row.source_incident_id !== null && row.source_incident_id !== undefined
        ? Number(row.source_incident_id)
        : null,
    distanceKm: toNullableNum(row.distance_km),
    safeCount: Number(row.safe_count ?? 0),
    markedSafeByMe: Boolean(Number(row.marked_safe_by_me ?? 0)),
    createdByName: row.created_by_name ?? null,
    createdAt: toIso(row.created_at),
    resolvedAt: toIso(row.resolved_at),
    resolvedByName: row.resolved_by_name ?? null,
  };

  if (sanitizeForCivilian) {
    return base;
  }

  return {
    ...base,
    createdBy: Number(row.created_by),
    createdByEmail: row.created_by_email ?? null,
    resolvedBy:
      row.resolved_by !== null && row.resolved_by !== undefined
        ? Number(row.resolved_by)
        : null,
    resolvedByEmail: row.resolved_by_email ?? null,
  };
}

export class AlertService {
  constructor({ alertRepository, auditRepository, emailService }) {
    this.alertRepository = alertRepository;
    this.auditRepository = auditRepository;
    this.emailService = emailService;
  }

  async listAlerts({
    status,
    severity,
    disaster_type: disasterType,
    district,
    lat = null,
    lng = null,
    search,
    page,
    limit,
    viewerRole = null,
    viewerUserId = null,
  }) {
    const isCivilian = viewerRole === 'civilian';
    if (isCivilian && status === 'cancelled') {
      return {
        items: [],
        pagination: { page, limit, total: 0, totalPages: 0 },
        summary: { activeCount: 0, criticalCount: 0, resolvedCount: 0 },
      };
    }

    const { rows, total, summary } = await this.alertRepository.listAlerts({
      status,
      excludeCancelled: isCivilian,
      severity,
      disasterType,
      district,
      lat,
      lng,
      viewerRole,
      viewerUserId,
      search,
      page,
      limit,
    });

    return {
      items: rows.map((row) =>
        mapAlertRow(row, { sanitizeForCivilian: isCivilian })
      ),
      pagination: {
        page,
        limit,
        total,
        totalPages: total === 0 ? 0 : Math.ceil(total / limit),
      },
      summary,
    };
  }

  async getAlertById(id, { viewerRole = null, viewerUserId = null } = {}) {
    const row = await this.alertRepository.findAlertById(
      id,
      null,
      viewerUserId
    );
    const isCivilian = viewerRole === 'civilian';
    if (!row || (isCivilian && row.status === 'cancelled')) {
      throw new AppError('Emergency alert not found.', {
        statusCode: 404,
        code: 'ALERT_NOT_FOUND',
      });
    }
    return mapAlertRow(row, { sanitizeForCivilian: isCivilian });
  }

  async createAlert({
    title,
    titleSi = null,
    titleTa = null,
    message,
    messageSi = null,
    messageTa = null,
    disasterType,
    severity,
    targetDistricts,
    actorUserId,
    actorRole,
    ipAddress,
  }) {
    if (actorRole === 'officer') {
      const assignedDistrict =
        await this.alertRepository.findOfficerAssignedDistrict(actorUserId);
      const isWithinScope =
        assignedDistrict !== null &&
        targetDistricts.length === 1 &&
        targetDistricts[0] === assignedDistrict;
      if (!isWithinScope) {
        throw new AppError(
          'Officers can only issue alerts for their own assigned district.',
          { statusCode: 403, code: 'ALERT_SCOPE_FORBIDDEN' }
        );
      }
    }

    const auditAction =
      actorRole === 'admin' ? 'admin.alert.created' : 'officer.alert.created';

    const createdRow = await this.alertRepository.withTransaction(
      async (conn) => {
        const alertId = await this.alertRepository.createAlert(
          {
            title,
            titleSi,
            titleTa,
            message,
            messageSi,
            messageTa,
            disasterType,
            severity,
            targetDistricts,
            createdBy: actorUserId,
          },
          conn
        );

        await this.auditRepository.record(
          {
            actorUserId,
            action: auditAction,
            resourceType: 'emergency_alert',
            resourceId: alertId,
            ipAddress,
          },
          conn
        );

        return this.alertRepository.findAlertById(alertId, conn);
      }
    );

    const alert = mapAlertRow(createdRow);

    // Query active recipients & dispatch SMTP alert emails asynchronously
    let targetedCount = 0;
    let recipients = [];
    try {
      const result = await this.alertRepository.listActiveEmailRecipients(
        alert.targetDistricts
      );
      recipients = result.recipients;
      targetedCount = recipients.length;
    } catch (err) {
      console.error('[DMEAS] Failed to query alert email recipients:', err.message);
    }

    const smtpConfigured = Boolean(this.emailService?.isConfigured);

    if (smtpConfigured && targetedCount > 0) {
      this.#dispatchEmailsAsync({
        alert,
        recipients,
        actorUserId,
        ipAddress,
      });
    } else if (!smtpConfigured) {
      console.warn(
        `[DMEAS] Alert #${alert.id} saved, but SMTP is not configured (targeted=${targetedCount}, sent=0).`
      );
    }

    return {
      alert,
      emailDelivery: {
        configured: smtpConfigured,
        targetedCount,
        queued: smtpConfigured && targetedCount > 0,
      },
    };
  }

  #dispatchEmailsAsync({ alert, recipients, actorUserId, ipAddress }) {
    Promise.allSettled(
      recipients.map((recipient) =>
        this.emailService.sendEmergencyAlertEmail({
          to: recipient.email,
          fullName: recipient.full_name,
          title: alert.title,
          titleSi: alert.title_si,
          titleTa: alert.title_ta,
          message: alert.message,
          messageSi: alert.message_si,
          messageTa: alert.message_ta,
          disasterType: alert.disasterType,
          severity: alert.severity,
          targetDistricts: alert.targetDistricts,
          createdAt: alert.createdAt,
        })
      )
    )
      .then(async (results) => {
        const sentCount = results.filter((r) => r.status === 'fulfilled').length;
        const failedCount = results.length - sentCount;
        console.log(
          `[DMEAS] Alert #${alert.id} email dispatch complete: targetedCount=${recipients.length}, sentCount=${sentCount}, failedCount=${failedCount}`
        );
        results.forEach((result, idx) => {
          if (result.status === 'rejected') {
            const recipientEmail = recipients[idx]?.email || 'unknown';
            const reason =
              result.reason?.details?.reason ||
              result.reason?.message ||
              String(result.reason);
            console.error(
              `[DMEAS] Alert #${alert.id} email failed for ${recipientEmail}: ${reason}`
            );
          }
        });
        try {
          await this.auditRepository.record({
            actorUserId,
            action: 'alert.email.dispatched',
            resourceType: 'emergency_alert',
            resourceId: `${alert.id} (targeted:${recipients.length},sent:${sentCount},failed:${failedCount})`.slice(
              0,
              64
            ),
            ipAddress,
          });
        } catch (auditErr) {
          console.error(
            `[DMEAS] Failed to record email dispatch audit for Alert #${alert.id}:`,
            auditErr.message
          );
        }
      })
      .catch((err) => {
        console.error(
          `[DMEAS] Unexpected error dispatching emails for Alert #${alert.id}:`,
          err.message
        );
      });
  }

  async updateAlertStatus({ id, status, actorUserId, actorRole, ipAddress }) {
    if (actorRole === 'officer' && status === 'cancelled') {
      throw new AppError(
        'Officers cannot cancel emergency alerts. Only administrators may cancel alerts.',
        { statusCode: 403, code: 'OFFICER_CANCEL_FORBIDDEN' }
      );
    }

    const updatedRow = await this.alertRepository.withTransaction(
      async (conn) => {
        const existing = await this.alertRepository.findAlertByIdForUpdate(
          id,
          conn
        );
        if (!existing) {
          throw new AppError('Emergency alert not found.', {
            statusCode: 404,
            code: 'ALERT_NOT_FOUND',
          });
        }

        if (existing.status !== 'active') {
          throw new AppError(
            `Alert is already ${existing.status} and cannot be modified.`,
            { statusCode: 409, code: 'ALERT_ALREADY_CLOSED' }
          );
        }

        if (actorRole === 'officer') {
          const assignedDistrict =
            await this.alertRepository.findOfficerAssignedDistrict(
              actorUserId,
              conn
            );
          const districts = parseTargetDistricts(existing.target_districts);
          const withinScope =
            assignedDistrict !== null &&
            districts.length === 1 &&
            districts[0] === assignedDistrict;
          if (!withinScope) {
            throw new AppError(
              'Officers can only resolve alerts scoped to their own assigned district.',
              { statusCode: 403, code: 'ALERT_SCOPE_FORBIDDEN' }
            );
          }
        }

        await this.alertRepository.updateAlertStatus(
          { id, status, resolvedBy: actorUserId },
          conn
        );

        await this.auditRepository.record(
          {
            actorUserId,
            action:
              actorRole === 'admin'
                ? 'admin.alert.status_updated'
                : 'officer.alert.status_updated',
            resourceType: 'emergency_alert',
            resourceId: id,
            ipAddress,
          },
          conn
        );

        return this.alertRepository.findAlertById(id, conn);
      }
    );

    return mapAlertRow(updatedRow);
  }

  async markAlertSafe({ id, actorUserId, ipAddress }) {
    return this.alertRepository.withTransaction(async (conn) => {
      const existing = await this.alertRepository.findAlertByIdForUpdate(
        id,
        conn
      );
      if (!existing || existing.status === 'cancelled') {
        throw new AppError('Emergency alert not found.', {
          statusCode: 404,
          code: 'ALERT_NOT_FOUND',
        });
      }
      if (existing.status !== 'active') {
        throw new AppError('This emergency alert is no longer active.', {
          statusCode: 409,
          code: 'ALERT_NOT_ACTIVE',
        });
      }

      const { inserted, safeCount } = await this.alertRepository.markAlertSafe(
        { alertId: id, userId: actorUserId },
        conn
      );

      if (inserted) {
        await this.auditRepository.record(
          {
            actorUserId,
            action: 'civilian.alert.marked_safe',
            resourceType: 'emergency_alert',
            resourceId: id,
            ipAddress,
          },
          conn
        );
      }

      return {
        alertId: Number(id),
        safeCount,
        markedSafeByMe: true,
      };
    });
  }

  async deleteAlert({ id, actorUserId, actorRole, ipAddress }) {
    if (actorRole !== 'admin') {
      throw new AppError(
        'Only administrators may delete emergency alerts.',
        { statusCode: 403, code: 'FORBIDDEN' }
      );
    }

    return this.alertRepository.withTransaction(async (conn) => {
      const existing = await this.alertRepository.findAlertByIdForUpdate(
        id,
        conn
      );
      if (!existing) {
        throw new AppError('Emergency alert not found.', {
          statusCode: 404,
          code: 'ALERT_NOT_FOUND',
        });
      }

      await this.alertRepository.deleteAlertById(id, conn);

      await this.auditRepository.record(
        {
          actorUserId,
          action: 'admin.alert.deleted',
          resourceType: 'emergency_alert',
          resourceId: id,
          ipAddress,
        },
        conn
      );

      return { id: Number(id) };
    });
  }
}
