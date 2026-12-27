import { sendSuccess } from '../utils/apiResponse.js';

export class AlertController {
  constructor({ alertService }) {
    this.service = alertService;
  }

  listAlerts = async (req, res) => {
    const data = await this.service.listAlerts({
      ...req.query,
      viewerRole: req.auth?.role ?? null,
      viewerUserId: req.auth?.userId ?? null,
    });
    return sendSuccess(res, {
      statusCode: 200,
      message: 'Emergency alerts retrieved.',
      data,
    });
  };

  getAlertById = async (req, res) => {
    const alert = await this.service.getAlertById(req.params.id, {
      viewerRole: req.auth?.role ?? null,
      viewerUserId: req.auth?.userId ?? null,
    });
    return sendSuccess(res, {
      statusCode: 200,
      message: 'Emergency alert retrieved.',
      data: { alert },
    });
  };

  createAlert = async (req, res) => {
    const { alert, emailDelivery } = await this.service.createAlert({
      title: req.body.title,
      titleSi: req.body.title_si ?? null,
      titleTa: req.body.title_ta ?? null,
      message: req.body.message,
      messageSi: req.body.message_si ?? null,
      messageTa: req.body.message_ta ?? null,
      disasterType: req.body.disaster_type,
      severity: req.body.severity,
      targetDistricts: req.body.target_districts,
      actorUserId: req.auth.userId,
      actorRole: req.auth.role,
      ipAddress: req.ip || req.socket?.remoteAddress || null,
    });

    const msg = emailDelivery.queued
      ? `Alert issued — email queued for ${emailDelivery.targetedCount} recipient(s).`
      : emailDelivery.configured
        ? 'Alert issued — no active email recipients matched.'
        : 'Alert issued (SMTP not configured; no emails sent).';

    return sendSuccess(res, {
      statusCode: 201,
      message: msg,
      data: { alert, emailDelivery },
    });
  };

  updateAlertStatus = async (req, res) => {
    const alert = await this.service.updateAlertStatus({
      id: req.params.id,
      status: req.body.status,
      actorUserId: req.auth.userId,
      actorRole: req.auth.role,
      ipAddress: req.ip || req.socket?.remoteAddress || null,
    });

    return sendSuccess(res, {
      statusCode: 200,
      message: `Emergency alert marked as ${alert.status}.`,
      data: { alert },
    });
  };

  markAlertSafe = async (req, res) => {
    const result = await this.service.markAlertSafe({
      id: req.params.id,
      actorUserId: req.auth.userId,
      ipAddress: req.ip || req.socket?.remoteAddress || null,
    });

    return sendSuccess(res, {
      statusCode: 200,
      message: 'Marked as safe.',
      data: result,
    });
  };

  deleteAlert = async (req, res) => {
    const deleted = await this.service.deleteAlert({
      id: req.params.id,
      actorUserId: req.auth.userId,
      actorRole: req.auth.role,
      ipAddress: req.ip || req.socket?.remoteAddress || null,
    });

    return sendSuccess(res, {
      statusCode: 200,
      message: 'Emergency alert deleted.',
      data: deleted,
    });
  };
}
