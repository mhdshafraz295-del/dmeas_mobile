import { sendSuccess } from '../utils/apiResponse.js';

export class AnalyticsController {
  constructor(service) { this.service = service; }

  getDashboard = async (req, res) => {
    const dashboard = await this.service.getDashboard(req.query);
    return sendSuccess(res, {
      statusCode: 200,
      message: 'Incident analytics retrieved.',
      data: dashboard,
    });
  };

  getExport = async (req, res) => {
    const report = await this.service.getExport(req.query);
    return sendSuccess(res, { statusCode: 200, message: 'Filtered incident export data retrieved.', data: report });
  };
}
