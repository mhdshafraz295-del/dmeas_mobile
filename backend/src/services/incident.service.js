import { AppError } from '../utils/appError.js';

const ALLOWED_TRANSITIONS = Object.freeze({
  pending: new Set(['verified', 'rejected']),
  verified: new Set(['dispatched', 'resolved', 'rejected']),
  dispatched: new Set(['resolved']),
  resolved: new Set(),
  rejected: new Set(),
});

const ACTIVE_STATUSES = new Set(['pending', 'verified', 'dispatched']);

export function resolveTargetService(disasterType) {
  switch (String(disasterType || '').toLowerCase()) {
    case 'medical':
    case 'ambulance':
      return 'ambulance';
    case 'fire':
      return 'fire';
    case 'accident':
    case 'police':
      return 'police';
    default:
      return 'dmc';
  }
}

function toIso(value) {
  if (!value) return null;
  return value instanceof Date ? value.toISOString() : String(value);
}

function toNullableNumber(value) {
  if (value === null || value === undefined) return null;
  const num = Number(value);
  return Number.isNaN(num) ? null : num;
}

function mapIncidentRow(row, { relation = null, distanceKm = null, hideReporterPhone = false } = {}) {
  const mapped = {
    id: Number(row.id),
    reporterUserId: Number(row.reporter_user_id),
    reporterName: row.reporter_name ?? null,
    reporterPhone: hideReporterPhone ? null : (row.reporter_phone ?? null),
    disasterType: row.disaster_type,
    targetService: row.target_service ?? 'dmc',
    severity: row.severity,
    isSos: Boolean(row.is_sos),
    district: row.district,
    locationText: row.location_text,
    description: row.description,
    photoUrl: row.photo_url ?? null,
    latitude: toNullableNumber(row.latitude),
    longitude: toNullableNumber(row.longitude),
    liveTrackingActive: Boolean(row.live_tracking_active),
    reporterLocationUpdatedAt: toIso(row.reporter_location_updated_at),
    helpRadiusKm: toNullableNumber(row.help_radius_km) ?? 1.0,
    routeAlertRadiusKm: toNullableNumber(row.route_alert_radius_km) ?? 5.0,
    roadBlocked: Boolean(row.road_blocked),
    suggestedRouteNote: row.suggested_route_note ?? null,
    responderLat: toNullableNumber(row.responder_lat),
    responderLng: toNullableNumber(row.responder_lng),
    responderUpdatedAt: toIso(row.responder_updated_at),
    status: row.status,
    reviewedBy:
      row.reviewed_by !== null && row.reviewed_by !== undefined
        ? Number(row.reviewed_by)
        : null,
    reviewedByName: row.reviewed_by_name ?? null,
    reviewedAt: toIso(row.reviewed_at),
    reviewNotes: row.review_notes ?? null,
    createdAt: toIso(row.created_at),
    updatedAt: toIso(row.updated_at),
  };

  if (relation !== null) {
    mapped.relation = relation;
  }
  if (distanceKm !== null) {
    mapped.distanceKm = Number(Number(distanceKm).toFixed(2));
  }
  return mapped;
}

export class IncidentService {
  constructor({ incidentRepository, auditRepository, emailService = null }) {
    this.incidentRepository = incidentRepository;
    this.auditRepository = auditRepository;
    this.emailService = emailService;
  }

  async listIncidents({
    actorUserId,
    actorRole,
    status,
    severity,
    disaster_type: disasterType,
    target_service: targetService,
    district,
    lat,
    lng,
    page,
    limit,
  }) {
    const isCivilian = actorRole === 'civilian';
    const { rows, total } = await this.incidentRepository.listIncidents({
      reporterUserId: isCivilian ? actorUserId : null,
      status,
      severity,
      disasterType,
      targetService,
      district,
      page,
      limit,
    });

    const ownItems = rows.map((row) =>
      mapIncidentRow(row, { relation: isCivilian ? 'own' : null })
    );

    if (isCivilian && lat !== undefined && lng !== undefined) {
      const nearbyRows =
        await this.incidentRepository.listNearbyActiveIncidents({
          excludeReporterUserId: actorUserId,
          latitude: lat,
          longitude: lng,
          maxRadiusKm: 5.0,
          limit: 30,
        });

      const nearbyItems = [];
      for (const row of nearbyRows) {
        const dist = Number(row.distance_km);
        const helpKm = toNullableNumber(row.help_radius_km) ?? 1.0;
        const routeKm = toNullableNumber(row.route_alert_radius_km) ?? 5.0;
        if (dist <= helpKm) {
          nearbyItems.push(
            mapIncidentRow(row, {
              relation: 'help_1km',
              distanceKm: dist,
              hideReporterPhone: true,
            })
          );
        } else if (dist <= routeKm) {
          nearbyItems.push(
            mapIncidentRow(row, {
              relation: 'route_5km',
              distanceKm: dist,
              hideReporterPhone: true,
            })
          );
        }
      }

      return {
        items: [...ownItems, ...nearbyItems],
        pagination: {
          page,
          limit,
          total: total + nearbyItems.length,
          totalPages:
            total + nearbyItems.length === 0
              ? 0
              : Math.ceil((total + nearbyItems.length) / limit),
        },
      };
    }

    return {
      items: ownItems,
      pagination: {
        page,
        limit,
        total,
        totalPages: total === 0 ? 0 : Math.ceil(total / limit),
      },
    };
  }

  async getIncidentById({ id, actorUserId, actorRole }) {
    const row = await this.incidentRepository.findIncidentById(id);
    if (!row) {
      throw new AppError('Incident report not found.', {
        statusCode: 404,
        code: 'INCIDENT_NOT_FOUND',
      });
    }
    if (
      actorRole === 'civilian' &&
      Number(row.reporter_user_id) !== Number(actorUserId)
    ) {
      throw new AppError('You do not have access to this incident report.', {
        statusCode: 403,
        code: 'FORBIDDEN',
      });
    }
    return mapIncidentRow(row);
  }

  async createIncident({
    reporterUserId,
    actorRole,
    disasterType = 'other',
    severity,
    isSos = false,
    district,
    locationText,
    description,
    photoUrl = null,
    latitude = null,
    longitude = null,
    roadBlocked = false,
    suggestedRouteNote = null,
    ipAddress,
  }) {
    const matchedService = resolveTargetService(disasterType);
    const effectiveSeverity = isSos ? 'critical' : severity;
    const effectiveLiveTracking = Boolean(isSos);
    const effectiveDistrict =
      district && district.trim().length > 0 ? district.trim() : 'Unknown';
    const effectiveLocation =
      locationText && locationText.trim().length > 0
        ? locationText.trim()
        : isSos
          ? 'Live GPS SOS'
          : locationText;
    const effectiveDescription =
      description && description.trim().length > 0
        ? description.trim()
        : isSos
          ? 'Instant SOS emergency alert triggered.'
          : description;

    let helpNearbyCount = 0;
    let routeAlertNearbyCount = 0;
    if (latitude !== null && longitude !== null) {
      const counts = await this.incidentRepository.countNearbyUsers({
        excludeUserId: reporterUserId,
        latitude,
        longitude,
        helpRadiusKm: 1.0,
        routeAlertRadiusKm: 5.0,
      });
      helpNearbyCount = counts.helpNearbyCount;
      routeAlertNearbyCount = counts.routeAlertNearbyCount;
    }

    const createdRow = await this.incidentRepository.withTransaction(
      async (conn) => {
        const incidentId = await this.incidentRepository.createIncident(
          {
            reporterUserId,
            disasterType,
            targetService: matchedService,
            severity: effectiveSeverity,
            isSos,
            district: effectiveDistrict,
            locationText: effectiveLocation,
            description: effectiveDescription,
            photoUrl,
            latitude,
            longitude,
            liveTrackingActive: effectiveLiveTracking,
            roadBlocked,
            suggestedRouteNote,
          },
          conn
        );

        await this.auditRepository.record(
          {
            actorUserId: reporterUserId,
            action: isSos
              ? `${actorRole}.incident.sos_created`
              : `${actorRole}.incident.created`,
            resourceType: 'incident',
            resourceId: `${incidentId}|svc:${matchedService}|sos:${isSos ? 1 : 0}|h1:${helpNearbyCount}|r5:${routeAlertNearbyCount}`,
            ipAddress,
          },
          conn
        );

        return this.incidentRepository.findIncidentById(incidentId, conn);
      }
    );

    const incident = mapIncidentRow(createdRow, { relation: 'own' });

    // Non-blocking async SMTP alert dispatch to officers/admins
    if (this.emailService?.isConfigured) {
      this.#dispatchResponderEmailsAsync({
        incident,
        matchedService,
        helpNearbyCount,
        routeAlertNearbyCount,
      });
    }

    const message = isSos
      ? `SOS alert dispatched to ${matchedService.toUpperCase()}. ${helpNearbyCount} nearby user(s) within 1 km notified.`
      : `Incident reported and routed to ${matchedService.toUpperCase()}.`;

    return {
      incident,
      matchedService,
      helpNearbyCount,
      routeAlertNearbyCount,
      message,
    };
  }

  #dispatchResponderEmailsAsync({
    incident,
    matchedService,
    helpNearbyCount,
    routeAlertNearbyCount,
  }) {
    this.incidentRepository
      .listDispatchRecipients({
        district: incident.district,
        targetService: matchedService,
      })
      .then((recipients) => {
        if (!recipients.length) return;
        return Promise.allSettled(
          recipients.map((r) =>
            this.emailService.sendIncidentDispatchEmail({
              to: r.email,
              recipientName: r.full_name,
              incident,
              matchedService,
              helpNearbyCount,
              routeAlertNearbyCount,
            })
          )
        );
      })
      .catch((err) => {
        console.error(
          `[DMEAS][IncidentDispatch] Async email error: ${err?.message || err}`
        );
      });
  }

  async updateIncidentStatus({
    id,
    status,
    reviewNotes = null,
    roadBlocked,
    suggestedRouteNote,
    actorUserId,
    actorRole,
    ipAddress,
  }) {
    const updatedRow = await this.incidentRepository.withTransaction(
      async (conn) => {
        const existing =
          await this.incidentRepository.findIncidentByIdForUpdate(id, conn);
        if (!existing) {
          throw new AppError('Incident report not found.', {
            statusCode: 404,
            code: 'INCIDENT_NOT_FOUND',
          });
        }

        const allowed = ALLOWED_TRANSITIONS[existing.status] ?? new Set();
        if (!allowed.has(status)) {
          const message =
            existing.status === 'pending' && status === 'dispatched'
              ? 'Incident must be verified before dispatch.'
              : `Cannot transition incident from ${existing.status} to ${status}.`;
          throw new AppError(message, {
            statusCode: 409,
            code: 'INVALID_INCIDENT_TRANSITION',
          });
        }

        const stopLiveTracking = status === 'resolved' || status === 'rejected';
        await this.incidentRepository.updateIncidentStatus(
          {
            id,
            status,
            reviewedBy: actorUserId,
            reviewNotes,
            roadBlocked,
            suggestedRouteNote,
            stopLiveTracking,
          },
          conn
        );

        await this.auditRepository.record(
          {
            actorUserId,
            action: `${actorRole}.incident.${status}`,
            resourceType: 'incident',
            resourceId: id,
            ipAddress,
          },
          conn
        );

        return this.incidentRepository.findIncidentById(id, conn);
      }
    );

    return mapIncidentRow(updatedRow);
  }

  async updateReporterLocation({ id, actorUserId, latitude, longitude }) {
    const updatedRow = await this.incidentRepository.withTransaction(
      async (conn) => {
        const existing =
          await this.incidentRepository.findIncidentByIdForUpdate(id, conn);
        if (!existing) {
          throw new AppError('Incident report not found.', {
            statusCode: 404,
            code: 'INCIDENT_NOT_FOUND',
          });
        }
        if (Number(existing.reporter_user_id) !== Number(actorUserId)) {
          throw new AppError(
            'Only the incident reporter can update reporter live location.',
            { statusCode: 403, code: 'FORBIDDEN' }
          );
        }
        if (!ACTIVE_STATUSES.has(existing.status)) {
          throw new AppError(
            'Live tracking is closed for resolved or rejected incidents.',
            { statusCode: 409, code: 'LIVE_TRACKING_CLOSED' }
          );
        }

        await this.incidentRepository.updateReporterLocation(
          { id, latitude, longitude },
          conn
        );
        return this.incidentRepository.findIncidentById(id, conn);
      }
    );
    return mapIncidentRow(updatedRow, { relation: 'own' });
  }

  async updateResponderLocation({ id, latitude, longitude }) {
    const updatedRow = await this.incidentRepository.withTransaction(
      async (conn) => {
        const existing =
          await this.incidentRepository.findIncidentByIdForUpdate(id, conn);
        if (!existing) {
          throw new AppError('Incident report not found.', {
            statusCode: 404,
            code: 'INCIDENT_NOT_FOUND',
          });
        }
        if (!ACTIVE_STATUSES.has(existing.status)) {
          throw new AppError(
            'Cannot update responder location for closed incidents.',
            { statusCode: 409, code: 'LIVE_TRACKING_CLOSED' }
          );
        }

        await this.incidentRepository.updateResponderLocation(
          { id, latitude, longitude },
          conn
        );
        return this.incidentRepository.findIncidentById(id, conn);
      }
    );
    return mapIncidentRow(updatedRow);
  }

  async deleteIncident({ id, actorUserId, actorRole, ipAddress }) {
    return this.incidentRepository.withTransaction(async (conn) => {
      const existing =
        await this.incidentRepository.findIncidentByIdForUpdate(id, conn);
      if (!existing) {
        throw new AppError('Incident report not found.', {
          statusCode: 404,
          code: 'INCIDENT_NOT_FOUND',
        });
      }

      if (
        actorRole !== 'admin' &&
        Number(existing.reporter_user_id) !== Number(actorUserId)
      ) {
        throw new AppError(
          'You can only delete your own incident reports.',
          { statusCode: 403, code: 'FORBIDDEN' }
        );
      }

      await this.incidentRepository.deleteIncidentById(id, conn);

      await this.auditRepository.record(
        {
          actorUserId,
          action: `${actorRole}.incident.deleted`,
          resourceType: 'incident',
          resourceId: id,
          ipAddress,
        },
        conn
      );

      return { id: Number(id) };
    });
  }
}
