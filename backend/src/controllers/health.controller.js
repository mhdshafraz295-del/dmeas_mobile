import { sendSuccess } from '../utils/apiResponse.js';

export class HealthController {
  constructor(healthService) {
    this.healthService = healthService;
  }

  getHealth = (req, res) => {
    const data = this.healthService.getLiveness();
    return sendSuccess(res, {
      statusCode: 200,
      message: 'DMEAS backend service is running.',
      data,
    });
  };

  getReadiness = async (req, res) => {
    const data = await this.healthService.getReadiness();
    return sendSuccess(res, {
      statusCode: 200,
      message: 'DMEAS backend and database are ready.',
      data,
    });
  };
}
