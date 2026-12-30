export class AnalyticsService {
  constructor(repository) { this.repository = repository; }

  getDashboard(filters) {
    return this.repository.getDashboard(filters);
  }

  getExport(filters) {
    return this.repository.getExport(filters);
  }
}
