import { sendSuccess } from '../utils/apiResponse.js';

export class UserAdminController {
  constructor({ userAdminService }) {
    this.service = userAdminService;
  }

  listUsers = async (req, res) => {
    const data = await this.service.listUsers(req.query);
    return sendSuccess(res, {
      statusCode: 200,
      message: 'Users retrieved.',
      data,
    });
  };

  updateUserStatus = async (req, res) => {
    const user = await this.service.updateUserStatus({
      targetUserId: req.params.id,
      newStatus: req.body.status,
      adminUserId: req.auth.userId,
      ipAddress: req.ip || req.socket?.remoteAddress || null,
    });
    return sendSuccess(res, {
      statusCode: 200,
      message: `User status updated to ${user.accountStatus}.`,
      data: { user },
    });
  };

  createUser = async (req, res) => {
    const user = await this.service.createUser({
      fullName: req.body.full_name,
      email: req.body.email,
      phone: req.body.phone,
      role: req.body.role,
      password: req.body.password,
      adminUserId: req.auth.userId,
      ipAddress: req.ip || req.socket?.remoteAddress || null,
    });
    return sendSuccess(res, {
      statusCode: 201,
      message: `User account created for ${user.fullName}.`,
      data: { user },
    });
  };

  updateUser = async (req, res) => {
    const user = await this.service.updateUser({
      targetUserId: req.params.id,
      fullName: req.body.full_name,
      phone: req.body.phone,
      role: req.body.role,
      adminUserId: req.auth.userId,
      ipAddress: req.ip || req.socket?.remoteAddress || null,
    });
    return sendSuccess(res, {
      statusCode: 200,
      message: `User account updated for ${user.fullName}.`,
      data: { user },
    });
  };

  deleteUser = async (req, res) => {
    const user = await this.service.deleteUser({
      targetUserId: req.params.id,
      adminUserId: req.auth.userId,
      ipAddress: req.ip || req.socket?.remoteAddress || null,
    });
    return sendSuccess(res, {
      statusCode: 200,
      message: `User account deactivated for ${user.fullName}.`,
      data: { user },
    });
  };
}
