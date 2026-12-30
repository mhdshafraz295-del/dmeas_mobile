import { sendSuccess } from '../utils/apiResponse.js';

export class AuthorityDispatchController {
  constructor({ service }) { this.service = service; }

  listIncidents = async (req, res) => sendSuccess(res, { message: 'Coordinated incidents retrieved.', data: { items: await this.service.listIncidents({ actor: actor(req), status: req.query.status }) } });
  getIncident = async (req, res) => sendSuccess(res, { message: 'Incident coordination details retrieved.', data: await this.service.getIncident(Number(req.params.id), actor(req)) });
  listAuthorities = async (req, res) => sendSuccess(res, { message: 'Authorities retrieved.', data: { items: await this.service.listAuthorities(actor(req)) } });
  createAuthority = async (req, res) => sendSuccess(res, { statusCode: 201, message: 'Authority created.', data: { authority: await this.service.saveAuthority({ input: req.body, actor: actor(req) }) } });
  updateAuthority = async (req, res) => sendSuccess(res, { message: 'Authority updated.', data: { authority: await this.service.saveAuthority({ id: Number(req.params.id), input: req.body, actor: actor(req) }) } });
  listTeams = async (req, res) => sendSuccess(res, { message: 'Response teams retrieved.', data: { items: await this.service.listTeams(actor(req), req.query.available === 'true') } });
  createTeam = async (req, res) => sendSuccess(res, { statusCode: 201, message: 'Response team created.', data: { team: await this.service.saveTeam({ input: req.body, actor: actor(req) }) } });
  updateTeam = async (req, res) => sendSuccess(res, { message: 'Response team updated.', data: { team: await this.service.saveTeam({ id: Number(req.params.id), input: req.body, actor: actor(req) }) } });
  routeIncident = async (req, res) => sendSuccess(res, { statusCode: 201, message: 'Incident routed to matching authorities.', data: { notifications: await this.service.routeIncident(Number(req.params.id), actor(req)) } });
  forwardIncident = async (req, res) => sendSuccess(res, { statusCode: 201, message: 'Incident forwarded to authority.', data: { notification: await this.service.forwardIncident(Number(req.params.id), req.body.authority_id, actor(req)) } });
  respondToNotification = async (req, res) => {
    const result = await this.service.respondToNotification({ incidentId: Number(req.params.id), authorityId: Number(req.params.authorityId), response: req.body.response, reason: req.body.reason, actor: actor(req) });
    return sendSuccess(res, { message: `Incident ${req.body.response === 'accept' ? 'accepted' : 'declined'}.`, data: result });
  };
  retryNotification = async (req, res) => {
    const notification = await this.service.retryNotification({ incidentId: Number(req.params.id), notificationId: Number(req.params.notificationId), actor: actor(req) });
    return sendSuccess(res, {
      message: notification.deliveryStatus === 'sent' ? 'Notification sent successfully.' : 'Notification retry failed; check the authority contact and email configuration.',
      data: { notification },
    });
  };
  assignTeam = async (req, res) => sendSuccess(res, { statusCode: 201, message: 'Response team assigned.', data: { assignment: await this.service.assignTeam({ incidentId: Number(req.params.id), input: { teamId: req.body.team_id, responsibleOfficerId: req.body.responsible_officer_id, notes: req.body.notes }, actor: actor(req) }) } });
  updateAssignment = async (req, res) => sendSuccess(res, { message: 'Dispatch status updated.', data: { assignment: await this.service.updateAssignment({ assignmentId: Number(req.params.assignmentId), status: req.body.status, actor: actor(req) }) } });
  updateEscalation = async (req, res) => sendSuccess(res, { message: `Escalation ${req.body.status}.`, data: { escalation: await this.service.updateEscalation({ escalationId: Number(req.params.escalationId), status: req.body.status, actor: actor(req) }) } });
  createEscalation = async (req, res) => sendSuccess(res, { statusCode: 201, message: 'Incident escalated.', data: { escalation: await this.service.createEscalation({ incidentId: Number(req.params.id), authorityId: req.body.authority_id, reason: req.body.reason, actor: actor(req) }) } });
}

function actor(req) { return { userId: req.auth.userId, role: req.auth.role, ipAddress: req.ip || req.socket?.remoteAddress || null }; }
