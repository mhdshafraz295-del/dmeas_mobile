const INCIDENT_FILTERS = Object.freeze([
  ['from', (value) => ['i.created_at >= ?', `${value} 00:00:00`]],
  ['to', (value) => ['i.created_at < DATE_ADD(?, INTERVAL 1 DAY)', value]],
  ['district', (value) => ['i.district = ?', value]],
  ['category', (value) => ['i.disaster_type = ?', value]],
  ['severity', (value) => ['i.severity = ?', value]],
  ['status', (value) => ['i.status = ?', value]],
  ['authority_id', (value) => ['EXISTS (SELECT 1 FROM incident_authority_notifications fn WHERE fn.incident_id = i.id AND fn.authority_id = ?)', value]],
  ['team_id', (value) => ['EXISTS (SELECT 1 FROM incident_team_assignments ft WHERE ft.incident_id = i.id AND ft.team_id = ?)', value]],
  ['search', (value) => ['(CAST(i.id AS CHAR) LIKE ? OR i.location_text LIKE ? OR i.disaster_type LIKE ?)', `%${value}%`, `%${value}%`, `%${value}%`]],
]);

export function buildIncidentWhere(filters = {}) {
  const clauses = [];
  const params = [];
  for (const [key, make] of INCIDENT_FILTERS) {
    if (filters[key] === undefined || filters[key] === '') continue;
    const parts = make(filters[key]);
    clauses.push(parts[0]);
    params.push(...parts.slice(1));
  }
  return { sql: clauses.length ? `WHERE ${clauses.join(' AND ')}` : '', params };
}

function bucketExpression(grain) {
  return {
    day: "DATE_FORMAT(i.created_at, '%Y-%m-%d')",
    week: "CONCAT(YEARWEEK(i.created_at, 3))",
    month: "DATE_FORMAT(i.created_at, '%Y-%m')",
    year: 'CAST(YEAR(i.created_at) AS CHAR)',
  }[grain] ?? "DATE_FORMAT(i.created_at, '%Y-%m')";
}

export class AnalyticsRepository {
  constructor(pool) { this.pool = pool; }

  async getExport(filters) {
    const dashboard = await this.getDashboard({ ...filters, page: 1, limit: 1 });
    const { sql, params } = buildIncidentWhere(filters);
    const [rows] = await this.pool.execute(
      `SELECT i.id,i.location_text AS title,i.disaster_type AS category,i.district,i.severity,i.created_at AS reportedAt,i.status,
        (SELECT GROUP_CONCAT(DISTINCT aa.name ORDER BY aa.name SEPARATOR ', ') FROM incident_authority_notifications nn INNER JOIN authorities aa ON aa.id=nn.authority_id WHERE nn.incident_id=i.id) AS authorities,
        (SELECT GROUP_CONCAT(DISTINCT tt.name ORDER BY tt.name SEPARATOR ', ') FROM incident_team_assignments xx INNER JOIN response_teams tt ON tt.id=xx.team_id WHERE xx.incident_id=i.id AND xx.assignment_status<>'cancelled') AS teams,
        (SELECT MIN(x.arrived_at) FROM incident_team_assignments x WHERE x.incident_id=i.id AND x.assignment_status<>'cancelled') AS firstArrivedAt,
        (SELECT MIN(l.created_at) FROM audit_logs l WHERE l.resource_type='incident' AND l.resource_id=CAST(i.id AS CHAR) AND l.action IN ('admin.incident.resolved','officer.incident.resolved')) AS resolvedAt
       FROM incidents i ${sql} ORDER BY i.created_at DESC,i.id DESC LIMIT 5001`, params);
    const items = rows.slice(0, 5000).map(mapIncident);
    return { generatedAt: new Date().toISOString(), filters, summary: dashboard.summary, items, total: dashboard.incidents.pagination.total, truncated: rows.length > 5000 };
  }

  async getDashboard(filters) {
    const { sql, params } = buildIncidentWhere(filters);
    const [summaryRows] = await this.pool.execute(
      `SELECT COUNT(*) AS totalIncidents,
        SUM(i.status='pending') AS pendingIncidents,
        SUM(i.status='verified') AS verifiedIncidents,
        SUM(i.status='dispatched') AS dispatchedIncidents,
        SUM(i.status='resolved') AS resolvedIncidents,
        SUM(i.status='rejected') AS rejectedIncidents,
        SUM(i.status IN ('pending','verified','dispatched')) AS activeIncidents,
        SUM(i.severity IN ('critical','high')) AS criticalHighIncidents
       FROM incidents i ${sql}`, params);
    const [notificationRows] = await this.pool.execute(
      `SELECT COUNT(*) AS totalNotifications
       FROM incident_authority_notifications n
       INNER JOIN incidents i ON i.id=n.incident_id ${sql}`, params);
    const [assignmentRows] = await this.pool.execute(
      `SELECT COUNT(*) AS totalAssignments,
        SUM(a.assignment_status='completed') AS completedAssignments,
        SUM(a.assignment_status IN ('assigned','dispatched','arrived')) AS pendingAssignments,
        SUM(a.assignment_status='dispatched' AND a.arrived_at IS NULL AND a.dispatched_at < UTC_TIMESTAMP() - INTERVAL 60 MINUTE) AS delayedResponses
       FROM incident_team_assignments a INNER JOIN incidents i ON i.id=a.incident_id ${sql}`, params);
    const summary = { ...summaryRows[0], ...notificationRows[0], ...assignmentRows[0] };

    const [category] = await this.pool.execute(
      `SELECT i.disaster_type AS category, COUNT(*) AS count FROM incidents i ${sql} GROUP BY i.disaster_type ORDER BY count DESC, category`, params);
    const [severity] = await this.pool.execute(
      `SELECT i.severity, COUNT(*) AS count FROM incidents i ${sql} GROUP BY i.severity ORDER BY FIELD(i.severity,'critical','high','moderate','low')`, params);
    const [district] = await this.pool.execute(
      `SELECT i.district, COUNT(*) AS count FROM incidents i ${sql} GROUP BY i.district ORDER BY count DESC, i.district`, params);
    const [status] = await this.pool.execute(
      `SELECT i.status, COUNT(*) AS count FROM incidents i ${sql} GROUP BY i.status ORDER BY FIELD(i.status,'pending','verified','dispatched','resolved','rejected')`, params);
    const bucket = bucketExpression(filters.grain);
    const [trends] = await this.pool.execute(
      `SELECT ${bucket} AS bucket, DATE(MIN(i.created_at)) AS periodStart, COUNT(*) AS total,
        SUM(i.status='pending') AS pending, SUM(i.status='verified') AS verified,
        SUM(i.status='dispatched') AS dispatched, SUM(i.status='resolved') AS resolved,
        SUM(i.status='rejected') AS rejected
       FROM incidents i ${sql} GROUP BY bucket ORDER BY MIN(i.created_at)`, params);
    const [monthlyTrends] = await this.pool.execute(
      `SELECT DATE_FORMAT(i.created_at, '%Y-%m') AS bucket, DATE(MIN(i.created_at)) AS periodStart, COUNT(*) AS total
       FROM incidents i ${sql} GROUP BY bucket ORDER BY MIN(i.created_at)`, params);
    const comparison = await this.getPeriodComparison(filters);

    const [performanceRows] = await this.pool.execute(
      `SELECT AVG(CASE WHEN v.event_at IS NOT NULL THEN TIMESTAMPDIFF(SECOND,i.created_at,v.event_at)/60 END) AS avgVerificationMinutes,
        AVG(TIMESTAMPDIFF(SECOND,i.created_at,d.first_dispatched_at))/60 AS avgDispatchMinutes,
        AVG(CASE WHEN d.first_arrived_at IS NOT NULL THEN TIMESTAMPDIFF(SECOND,i.created_at,d.first_arrived_at)/60 END) AS avgResponseMinutes,
        AVG(TIMESTAMPDIFF(SECOND,d.first_dispatched_at,d.first_arrived_at))/60 AS avgTravelMinutes,
        AVG(TIMESTAMPDIFF(SECOND,i.created_at,r.event_at))/60 AS avgResolutionMinutes,
        SUM(d.first_dispatched_at IS NOT NULL AND d.first_arrived_at IS NULL AND d.first_dispatched_at < UTC_TIMESTAMP() - INTERVAL 60 MINUTE) AS delayedResponses,
        SUM(e.escalation_count > 0) AS escalatedIncidents
       FROM incidents i
       LEFT JOIN (SELECT resource_id, MIN(created_at) AS event_at FROM audit_logs WHERE resource_type='incident' AND action IN ('admin.incident.verified','officer.incident.verified') GROUP BY resource_id) v ON v.resource_id=CAST(i.id AS CHAR)
       LEFT JOIN (SELECT resource_id, MIN(created_at) AS event_at FROM audit_logs WHERE resource_type='incident' AND action IN ('admin.incident.resolved','officer.incident.resolved') GROUP BY resource_id) r ON r.resource_id=CAST(i.id AS CHAR)
       LEFT JOIN (SELECT incident_id, MIN(dispatched_at) AS first_dispatched_at, MIN(arrived_at) AS first_arrived_at FROM incident_team_assignments WHERE assignment_status <> 'cancelled' GROUP BY incident_id) d ON d.incident_id=i.id
       LEFT JOIN (SELECT incident_id, COUNT(*) AS escalation_count FROM incident_escalations GROUP BY incident_id) e ON e.incident_id=i.id ${sql}`, params);
    const [authorityPerformance] = await this.pool.execute(
      `SELECT a.id AS authorityId, a.name AS authorityName, COUNT(n.id) AS notificationCount,
        SUM(n.delivery_status='acknowledged') AS acceptedCount, SUM(n.delivery_status='declined') AS declinedCount,
        AVG(CASE WHEN n.responded_at IS NOT NULL AND n.notified_at IS NOT NULL THEN TIMESTAMPDIFF(SECOND,n.notified_at,n.responded_at)/60 END) AS avgResponseMinutes
       FROM incident_authority_notifications n INNER JOIN authorities a ON a.id=n.authority_id
       INNER JOIN incidents i ON i.id=n.incident_id ${sql}
       GROUP BY a.id,a.name ORDER BY notificationCount DESC,a.name`, params);
    const [teamPerformance] = await this.pool.execute(
      `SELECT t.id AS teamId,t.name AS teamName,a.name AS authorityName,COUNT(x.id) AS assignmentCount,
        SUM(x.assignment_status='completed') AS completedCount,
        SUM(x.assignment_status IN ('assigned','dispatched','arrived')) AS pendingCount,
        AVG(CASE WHEN x.dispatched_at IS NOT NULL THEN TIMESTAMPDIFF(SECOND,x.assigned_at,x.dispatched_at)/60 END) AS avgDispatchMinutes,
        AVG(CASE WHEN x.dispatched_at IS NOT NULL AND x.arrived_at IS NOT NULL THEN TIMESTAMPDIFF(SECOND,x.dispatched_at,x.arrived_at)/60 END) AS avgArrivalMinutes
       FROM incident_team_assignments x INNER JOIN response_teams t ON t.id=x.team_id
       INNER JOIN authorities a ON a.id=t.authority_id INNER JOIN incidents i ON i.id=x.incident_id ${sql}
       GROUP BY t.id,t.name,a.name ORDER BY assignmentCount DESC,t.name`, params);

    const page = filters.page ?? 1;
    const limit = filters.limit ?? 25;
    const offset = (page - 1) * limit;
    const sortColumn = { id: 'i.id', category: 'i.disaster_type', district: 'i.district', severity: "FIELD(i.severity,'critical','high','moderate','low')", created_at: 'i.created_at', status: "FIELD(i.status,'pending','verified','dispatched','resolved','rejected')" }[filters.sort_by ?? 'created_at'];
    const sortDirection = filters.sort_order === 'asc' ? 'ASC' : 'DESC';
    const [[countRow]] = await this.pool.execute(`SELECT COUNT(*) AS total FROM incidents i ${sql}`, params);
    const [incidents] = await this.pool.execute(
      `SELECT i.id, i.location_text AS title, i.disaster_type AS category, i.district, i.severity,
        i.created_at AS reportedAt, i.status,
        (SELECT GROUP_CONCAT(DISTINCT aa.name ORDER BY aa.name SEPARATOR ', ') FROM incident_authority_notifications nn INNER JOIN authorities aa ON aa.id=nn.authority_id WHERE nn.incident_id=i.id) AS authorities,
        (SELECT GROUP_CONCAT(DISTINCT tt.name ORDER BY tt.name SEPARATOR ', ') FROM incident_team_assignments xx INNER JOIN response_teams tt ON tt.id=xx.team_id WHERE xx.incident_id=i.id AND xx.assignment_status<>'cancelled') AS teams,
        (SELECT MIN(x.dispatched_at) FROM incident_team_assignments x WHERE x.incident_id=i.id AND x.assignment_status<>'cancelled') AS firstDispatchedAt,
        (SELECT MIN(x.arrived_at) FROM incident_team_assignments x WHERE x.incident_id=i.id AND x.assignment_status<>'cancelled') AS firstArrivedAt,
        (SELECT MIN(l.created_at) FROM audit_logs l WHERE l.resource_type='incident' AND l.resource_id=CAST(i.id AS CHAR) AND l.action IN ('admin.incident.resolved','officer.incident.resolved')) AS resolvedAt,
        i.latitude, i.longitude
       FROM incidents i ${sql} ORDER BY ${sortColumn} ${sortDirection},i.id DESC LIMIT ? OFFSET ?`, [...params, limit, offset]);

    const [[mapCount]] = await this.pool.execute(
      `SELECT COUNT(*) AS total FROM incidents i ${sql}${sql ? ' AND' : ' WHERE'} i.latitude IS NOT NULL AND i.longitude IS NOT NULL`, params);
    const [mapRows] = await this.pool.execute(
      `SELECT i.id,i.latitude,i.longitude,i.disaster_type AS category,i.severity,i.district,i.status,i.created_at AS reportedAt
       FROM incidents i ${sql}${sql ? ' AND' : ' WHERE'} i.latitude IS NOT NULL AND i.longitude IS NOT NULL
       ORDER BY i.created_at DESC LIMIT 5000`, params);
    const [hotspotRows] = await this.pool.execute(
      `SELECT ROUND(i.latitude,2) AS latitude,ROUND(i.longitude,2) AS longitude,COUNT(*) AS incidentCount,
        SUM(i.severity='critical') AS criticalCount,SUM(i.severity='high') AS highCount
       FROM incidents i ${sql}${sql ? ' AND' : ' WHERE'} i.latitude IS NOT NULL AND i.longitude IS NOT NULL
       GROUP BY ROUND(i.latitude,2),ROUND(i.longitude,2) HAVING COUNT(*) >= 2
       ORDER BY SUM(i.severity IN ('critical','high')) DESC,COUNT(*) DESC LIMIT 50`, params);
    return {
      summary: numericRow(summary),
      comparison,
      performance: numericRow(performanceRows[0] ?? {}),
      breakdowns: { category: numericRows(category), severity: numericRows(severity), district: numericRows(district), status: numericRows(status), trends: numericRows(trends), monthlyTrends: numericRows(monthlyTrends) },
      authorityPerformance: numericRows(authorityPerformance),
      teamPerformance: numericRows(teamPerformance),
      incidents: { items: incidents.map(mapIncident), pagination: { page, limit, total: Number(countRow.total), totalPages: Math.ceil(Number(countRow.total) / limit) } },
      map: { items: mapRows.map((row) => ({ id: Number(row.id), latitude: Number(row.latitude), longitude: Number(row.longitude), category: row.category, severity: row.severity, district: row.district, status: row.status, reportedAt: toIso(row.reportedAt) })), total: Number(mapCount.total), truncated: Number(mapCount.total) > mapRows.length,
        hotspots: numericRows(hotspotRows).map((row) => ({ latitude: Number(row.latitude), longitude: Number(row.longitude), incidentCount: Number(row.incidentCount), criticalCount: Number(row.criticalCount ?? 0), highCount: Number(row.highCount ?? 0) })) },
      delayedResponseThresholdMinutes: 60,
    };
  }

  async getPeriodComparison(filters) {
    const baseFilters = { ...filters };
    delete baseFilters.from;
    delete baseFilters.to;
    delete baseFilters.page;
    delete baseFilters.limit;
    const { sql, params } = buildIncidentWhere(baseFilters);
    const now = new Date();
    const today = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate()));
    const endExclusive = filters.to ? addUtcDays(dateStart(filters.to), 1) : addUtcDays(today, 1);
    const start = filters.from ? dateStart(filters.from) : addUtcDays(endExclusive, -30);
    const periodDays = Math.max(1, Math.round((endExclusive - start) / 86_400_000));
    const previousEnd = start;
    const previousStart = addUtcDays(previousEnd, -periodDays);
    const [[row]] = await this.pool.execute(
      `SELECT SUM(i.created_at >= ? AND i.created_at < ?) AS currentCount,
        SUM(i.created_at >= ? AND i.created_at < ?) AS previousCount
       FROM incidents i ${sql}`,
      [dateTime(start), dateTime(endExclusive), dateTime(previousStart), dateTime(previousEnd), ...params]
    );
    const currentCount = Number(row?.currentCount ?? 0);
    const previousCount = Number(row?.previousCount ?? 0);
    return {
      from: dateOnly(start), to: dateOnly(addUtcDays(endExclusive, -1)),
      previousFrom: dateOnly(previousStart), previousTo: dateOnly(addUtcDays(previousEnd, -1)),
      periodDays, currentCount, previousCount, changeCount: currentCount - previousCount,
      changePercent: previousCount === 0 ? null : Number((((currentCount - previousCount) / previousCount) * 100).toFixed(1)),
    };
  }
}

function numericRows(rows) { return rows.map(numericRow); }
function numericRow(row) {
  const counts = new Set(['totalIncidents','pendingIncidents','verifiedIncidents','dispatchedIncidents','resolvedIncidents','rejectedIncidents','activeIncidents','criticalHighIncidents','totalNotifications','totalAssignments','completedAssignments','pendingAssignments','delayedResponses','escalatedIncidents','total','count','pending','verified','dispatched','resolved','rejected','notificationCount','acceptedCount','declinedCount','assignmentCount','completedCount','pendingCount']);
  return Object.fromEntries(Object.entries(row).map(([key, value]) => [key, value == null && counts.has(key) ? 0 : typeof value === 'bigint' || (key !== 'bucket' && typeof value === 'string' && /^-?\d+(\.\d+)?$/.test(value)) ? Number(value) : value instanceof Date ? value.toISOString() : value]));
}
function mapIncident(row) {
  const created = new Date(row.reportedAt).getTime();
  const dispatched = row.firstDispatchedAt ? new Date(row.firstDispatchedAt).getTime() : null;
  const arrived = row.firstArrivedAt ? new Date(row.firstArrivedAt).getTime() : null;
  const resolved = row.resolvedAt ? new Date(row.resolvedAt).getTime() : null;
  return { id: Number(row.id), title: row.title, category: row.category, district: row.district, severity: row.severity, reportedAt: toIso(row.reportedAt), status: row.status, authorities: row.authorities, teams: row.teams, responseMinutes: arrived == null ? null : Math.max(0, Math.round((arrived - created) / 60000)), resolutionMinutes: resolved == null ? null : Math.max(0, Math.round((resolved - created) / 60000)), latitude: row.latitude == null ? null : Number(row.latitude), longitude: row.longitude == null ? null : Number(row.longitude), dispatchedAt: toIso(row.firstDispatchedAt) };
}
function toIso(value) { return value == null ? null : value instanceof Date ? value.toISOString() : String(value); }
function dateStart(value) { return new Date(`${value}T00:00:00.000Z`); }
function addUtcDays(value, days) { const result = new Date(value); result.setUTCDate(result.getUTCDate() + days); return result; }
function dateOnly(value) { return value.toISOString().slice(0, 10); }
function dateTime(value) { return `${dateOnly(value)} 00:00:00`; }
