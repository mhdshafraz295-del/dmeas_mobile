import { sendSuccess } from '../utils/apiResponse.js';

function mapAuditRow(row) {
  return {
    id: row.id,
    action: row.action,
    actorUserId: row.actor_user_id ?? null,
    actorName: row.actor_name ?? null,
    actorEmail: row.actor_email ?? null,
    resourceType: row.resource_type ?? null,
    resourceId: row.resource_id ?? null,
    ipAddress: row.ip_address ?? null,
    createdAt:
      row.created_at instanceof Date
        ? row.created_at.toISOString()
        : row.created_at,
  };
}

function escapeCsvCell(value) {
  let str = value === null || value === undefined ? '' : String(value);
  // Prevent spreadsheet formula injection on untrusted text fields
  if (/^[=+\-@\t\r]/.test(str)) {
    str = `'${str}`;
  }
  if (/[",\n\r]/.test(str)) {
    return `"${str.replace(/"/g, '""')}"`;
  }
  return str;
}

function resolveResultLabel(action) {
  const lower = String(action || '').toLowerCase();
  if (
    lower.includes('fail') ||
    lower.includes('error') ||
    lower.includes('denied') ||
    lower.includes('invalid')
  ) {
    return 'Failed';
  }
  return 'Success';
}

export class AuditLogController {
  constructor({ auditRepository }) {
    this.auditRepository = auditRepository;
  }

  listForAdmin = async (req, res) => {
    const { page, limit, search, action, from, to } = req.query;
    const { rows, total } = await this.auditRepository.listRecent({
      page,
      limit,
      search,
      action,
      from,
      to,
    });

    return sendSuccess(res, {
      statusCode: 200,
      message: 'Audit logs retrieved.',
      data: {
        items: rows.map(mapAuditRow),
        pagination: {
          page,
          limit,
          total,
          totalPages: total === 0 ? 0 : Math.ceil(total / limit),
        },
      },
    });
  };

  exportForAdmin = async (req, res) => {
    const { search, action, from, to } = req.query;
    const rows = await this.auditRepository.listAllForExport({
      search,
      action,
      from,
      to,
    });

    const headers = [
      'ID',
      'Timestamp',
      'Actor Name',
      'Actor Email',
      'Action',
      'Resource Type',
      'Resource ID',
      'IP Address',
      'Result',
    ];

    const lines = [headers.join(',')];
    for (const rawRow of rows) {
      const entry = mapAuditRow(rawRow);
      lines.push(
        [
          entry.id,
          entry.createdAt,
          entry.actorName ?? '',
          entry.actorEmail ?? '',
          entry.action,
          entry.resourceType ?? '',
          entry.resourceId ?? '',
          entry.ipAddress ?? '',
          resolveResultLabel(entry.action),
        ]
          .map(escapeCsvCell)
          .join(',')
      );
    }

    const today = new Date().toISOString().slice(0, 10);
    const filename = `dmeas-audit-logs-${today}.csv`;

    res.setHeader('Content-Type', 'text/csv; charset=utf-8');
    res.setHeader('Content-Disposition', `attachment; filename="${filename}"`);
    res.setHeader('Cache-Control', 'no-store');
    // Prepend UTF-8 BOM so Excel opens Unicode text cleanly
    return res.status(200).send(`\uFEFF${lines.join('\r\n')}`);
  };
}
