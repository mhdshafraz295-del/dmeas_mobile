import { sendSuccess } from '../utils/apiResponse.js';

export class UserController {
  constructor({ userService }) {
    this.userService = userService;
  }

  getMe = async (req, res) => {
    const user = await this.userService.getCurrentUser(req.auth.userId);
    return sendSuccess(res, {
      statusCode: 200,
      message: 'User profile retrieved.',
      data: { user },
    });
  };

  updateMe = async (req, res) => {
    const user = await this.userService.updateCurrentUser({
      userId: req.auth.userId,
      fullName: req.body.fullName,
      phone: req.body.phone,
      ipAddress: req.ip || req.socket?.remoteAddress || null,
    });

    return sendSuccess(res, {
      statusCode: 200,
      message: 'User profile updated.',
      data: { user },
    });
  };

  changeMyPassword = async (req, res) => {
    await this.userService.changeCurrentPassword({
      userId: req.auth.userId,
      currentPassword: req.body.currentPassword,
      newPassword: req.body.newPassword,
      ipAddress: req.ip || req.socket?.remoteAddress || null,
    });

    return sendSuccess(res, {
      statusCode: 200,
      message: 'Password updated successfully.',
      data: {},
    });
  };

  revokeOtherSessions = async (req, res) => {
    const { revokedCount } = await this.userService.revokeOtherSessions({
      userId: req.auth.userId,
      currentSessionId: req.auth.sessionId,
      ipAddress: req.ip || req.socket?.remoteAddress || null,
      userAgent: req.headers['user-agent'] || null,
    });

    const message =
      revokedCount > 0
        ? `Signed out ${revokedCount} other active session${revokedCount === 1 ? '' : 's'}. Your current session remains active.`
        : 'No other active sessions were found. Your current session remains active.';

    return sendSuccess(res, {
      statusCode: 200,
      message,
      data: { revokedCount },
    });
  };
}
