import { sendSuccess } from '../utils/apiResponse.js';

export class IncidentController {
  constructor({ incidentService }) {
    this.service = incidentService;
  }

  listIncidents = async (req, res) => {
    const data = await this.service.listIncidents({
      ...req.query,
      actorUserId: req.auth.userId,
      actorRole: req.auth.role,
    });
    return sendSuccess(res, {
      statusCode: 200,
      message: 'Incident reports retrieved.',
      data,
    });
  };

  getIncidentById = async (req, res) => {
    const incident = await this.service.getIncidentById({
      id: req.params.id,
      actorUserId: req.auth.userId,
      actorRole: req.auth.role,
    });
    return sendSuccess(res, {
      statusCode: 200,
      message: 'Incident report retrieved.',
      data: { incident },
    });
  };

  createIncident = async (req, res) => {
    const result = await this.service.createIncident({
      reporterUserId: req.auth.userId,
      actorRole: req.auth.role,
      disasterType: req.body.disaster_type,
      severity: req.body.severity,
      isSos: req.body.is_sos ?? false,
      district: req.body.district,
      locationText: req.body.location_text,
      description: req.body.description,
      photoUrl: req.uploadedIncidentPhoto?.relativeUrl ?? null,
      latitude: req.body.latitude ?? null,
      longitude: req.body.longitude ?? null,
      roadBlocked: req.body.road_blocked ?? false,
      suggestedRouteNote: req.body.suggested_route_note ?? null,
      ipAddress: req.ip || req.socket?.remoteAddress || null,
    });
    return sendSuccess(res, {
      statusCode: 201,
      message: result.message,
      data: result,
    });
  };

  updateIncidentStatus = async (req, res) => {
    const incident = await this.service.updateIncidentStatus({
      id: req.params.id,
      status: req.body.status,
      reviewNotes: req.body.review_notes ?? null,
      roadBlocked: req.body.road_blocked,
      suggestedRouteNote: req.body.suggested_route_note,
      broadcastAlert: req.body.broadcast_alert,
      actorUserId: req.auth.userId,
      actorRole: req.auth.role,
      ipAddress: req.ip || req.socket?.remoteAddress || null,
    });
    return sendSuccess(res, {
      statusCode: 200,
      message: `Incident marked as ${incident.status}.`,
      data: { incident },
    });
  };

  updateReporterLocation = async (req, res) => {
    const incident = await this.service.updateReporterLocation({
      id: req.params.id,
      actorUserId: req.auth.userId,
      latitude: req.body.latitude,
      longitude: req.body.longitude,
    });
    return sendSuccess(res, {
      statusCode: 200,
      message: 'Reporter live location updated.',
      data: { incident },
    });
  };

  updateResponderLocation = async (req, res) => {
    const incident = await this.service.updateResponderLocation({
      id: req.params.id,
      latitude: req.body.latitude,
      longitude: req.body.longitude,
    });
    return sendSuccess(res, {
      statusCode: 200,
      message: 'Responder live location updated.',
      data: { incident },
    });
  };

  deleteIncident = async (req, res) => {
    const deleted = await this.service.deleteIncident({
      id: req.params.id,
      actorUserId: req.auth.userId,
      actorRole: req.auth.role,
      ipAddress: req.ip || req.socket?.remoteAddress || null,
    });
    return sendSuccess(res, {
      statusCode: 200,
      message: 'Incident report deleted.',
      data: deleted,
    });
  };
}
