import { sendSuccess } from '../utils/apiResponse.js';

export class OfficerApplicationController {
  constructor({ officerApplicationService }) {
    this.service = officerApplicationService;
  }

  #getClientIp(req) {
    return req.ip || req.socket?.remoteAddress || null;
  }

  create = async (req, res) => {
    const result = await this.service.createApplication({
      ...req.body,
      ipAddress: this.#getClientIp(req),
    });
    return sendSuccess(res, {
      statusCode: 202,
      message: result.message,
      data: null,
    });
  };

  verifyEmail = async (req, res) => {
    const data = await this.service.verifyApplicantEmail({
      token: req.body.token,
      ipAddress: this.#getClientIp(req),
    });
    return sendSuccess(res, {
      statusCode: 200,
      message:
        'Applicant email verified. You may now upload your employment proof document.',
      data,
    });
  };

  resendVerification = async (req, res) => {
    const result = await this.service.resendApplicantVerification({
      email: req.body.email,
      ipAddress: this.#getClientIp(req),
    });
    return sendSuccess(res, {
      statusCode: 200,
      message: result.message,
      data: null,
    });
  };

  requestStatusLink = async (req, res) => {
    const result = await this.service.requestStatusAccessLink({
      email: req.body.email,
      ipAddress: this.#getClientIp(req),
    });
    return sendSuccess(res, {
      statusCode: 200,
      message: result.message,
      data: null,
    });
  };

  redeemStatusSession = async (req, res) => {
    const data = await this.service.redeemStatusAccessToken({
      token: req.body.token,
      ipAddress: this.#getClientIp(req),
    });
    return sendSuccess(res, {
      statusCode: 200,
      message: 'Applicant status session verified.',
      data,
    });
  };

  uploadDocument = async (req, res) => {
    const document = await this.service.uploadEmploymentProof({
      applicationId: req.applicantAuth.applicationId,
      applicantEmail: req.applicantAuth.email,
      file: req.file,
      ipAddress: this.#getClientIp(req),
    });
    return sendSuccess(res, {
      statusCode: 201,
      message: 'Employment proof document uploaded securely.',
      data: { document },
    });
  };

  submit = async (req, res) => {
    const application = await this.service.submitApplication({
      applicationId: req.applicantAuth.applicationId,
      applicantEmail: req.applicantAuth.email,
      ipAddress: this.#getClientIp(req),
    });
    return sendSuccess(res, {
      statusCode: 200,
      message:
        'Officer application submitted for administrator review.',
      data: { application },
    });
  };

  getApplicantStatus = async (req, res) => {
    const data = await this.service.getApplicantStatus({
      applicationId: req.applicantAuth.applicationId,
      applicantEmail: req.applicantAuth.email,
    });
    return sendSuccess(res, {
      statusCode: 200,
      message: 'Officer application status retrieved.',
      data,
    });
  };

  reapply = async (req, res) => {
    const result = await this.service.reapplyAfterRejection({
      previousApplicationId: req.applicantAuth.applicationId,
      applicantEmail: req.applicantAuth.email,
      ...req.body,
      ipAddress: this.#getClientIp(req),
    });
    return sendSuccess(res, {
      statusCode: 201,
      message: result.message,
      data: null,
    });
  };

  activateOfficer = async (req, res) => {
    const result = await this.service.activateOfficerAccount({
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

  // ---- Admin Handlers ----

  listForAdmin = async (req, res) => {
    const data = await this.service.listApplicationsForAdmin(req.query);
    return sendSuccess(res, {
      statusCode: 200,
      message: 'Officer applications retrieved.',
      data,
    });
  };

  getDetailForAdmin = async (req, res) => {
    const data = await this.service.getApplicationDetailForAdmin(req.params.id);
    return sendSuccess(res, {
      statusCode: 200,
      message: 'Officer application details retrieved.',
      data,
    });
  };

  downloadDocumentForAdmin = async (req, res) => {
    const fileData = await this.service.downloadDocumentForAdmin({
      applicationId: req.params.id,
      documentId: req.params.documentId,
      adminUserId: req.auth.userId,
      ipAddress: this.#getClientIp(req),
    });

    res.setHeader('Content-Type', fileData.mimeType);
    res.setHeader(
      'Content-Disposition',
      `attachment; filename="${fileData.originalFilename.replaceAll('"', '_')}"`
    );
    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.setHeader('Cache-Control', 'no-store');
    res.setHeader('Content-Length', String(fileData.buffer.length));
    return res.status(200).send(fileData.buffer);
  };

  reviewForAdmin = async (req, res) => {
    const data = await this.service.reviewApplication({
      applicationId: req.params.id,
      adminUserId: req.auth.userId,
      decision: req.body.decision,
      rejectionReason: req.body.rejectionReason,
      ipAddress: this.#getClientIp(req),
    });

    const message =
      req.body.decision === 'reject'
        ? 'Officer application rejected.'
        : data.activationEmailSent
          ? 'Officer application approved and activation email sent.'
          : 'Officer application approved, but the activation email could not be delivered. Use resend-activation to retry.';

    return sendSuccess(res, {
      statusCode: 200,
      message,
      data,
    });
  };

  resendActivationForAdmin = async (req, res) => {
    const result = await this.service.resendOfficerActivationEmail({
      applicationId: req.params.id,
      adminUserId: req.auth.userId,
      ipAddress: this.#getClientIp(req),
    });
    return sendSuccess(res, {
      statusCode: 200,
      message: result.message,
      data: null,
    });
  };
}
