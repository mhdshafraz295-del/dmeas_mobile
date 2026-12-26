export interface PrintableEmergencyAlert {
  id: number;
  title: string;
  title_si?: string | null;
  title_ta?: string | null;
  message: string;
  message_si?: string | null;
  message_ta?: string | null;
  disasterType: string;
  severity: 'low' | 'moderate' | 'high' | 'critical';
  targetDistricts: string[];
  status: 'active' | 'resolved' | 'cancelled';
  createdByName: string | null;
  createdByEmail: string | null;
  createdAt: string;
  resolvedAt: string | null;
  resolvedByName: string | null;
  resolvedByEmail: string | null;
}

const SEVERITY_COLORS: Record<
  PrintableEmergencyAlert['severity'],
  { bar: string; bg: string; text: string; label: string }
> = {
  critical: {
    bar: '#DC2626',
    bg: '#FEF2F2',
    text: '#B91C1C',
    label: 'CRITICAL',
  },
  high: {
    bar: '#EA580C',
    bg: '#FFF7ED',
    text: '#C2410C',
    label: 'HIGH',
  },
  moderate: {
    bar: '#D97706',
    bg: '#FFFBEB',
    text: '#B45309',
    label: 'MODERATE',
  },
  low: {
    bar: '#0284C7',
    bg: '#F0F9FF',
    text: '#0369A1',
    label: 'LOW',
  },
};

const STATUS_STYLES: Record<
  PrintableEmergencyAlert['status'],
  { bg: string; text: string; label: string }
> = {
  active: { bg: '#FEF2F2', text: '#DC2626', label: 'ACTIVE' },
  resolved: { bg: '#ECFDF5', text: '#059669', label: 'RESOLVED' },
  cancelled: { bg: '#F4F4F5', text: '#71717A', label: 'CANCELLED' },
};

function escapeHtml(value: string | null | undefined): string {
  return String(value ?? '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

function formatUtcAndLocal(iso: string | null): string {
  if (!iso) return '—';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return iso;
  return d.toLocaleString(undefined, {
    year: 'numeric',
    month: 'short',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
  });
}

/**
 * Opens a government-standard, print-ready Official Emergency Alert Bulletin
 * with full Noto Sans Sinhala & Noto Sans Tamil Unicode font support and
 * triggers the browser's Print / Save as PDF dialog.
 */
export function openOfficialAlertBulletinPdf(
  alert: PrintableEmergencyAlert
): boolean {
  const win = window.open('', '_blank', 'width=900,height=1050');
  if (!win) {
    return false;
  }

  const sev = SEVERITY_COLORS[alert.severity] ?? SEVERITY_COLORS.moderate;
  const st = STATUS_STYLES[alert.status] ?? STATUS_STYLES.active;
  const districts = alert.targetDistricts.includes('ALL')
    ? 'All Districts (National Broadcast — 25 Districts)'
    : alert.targetDistricts.join(', ');
  const disasterLabel =
    alert.disasterType.charAt(0).toUpperCase() + alert.disasterType.slice(1);
  const logoUrl = `${window.location.origin}/branding/logo_light.png`;
  const generatedAt = new Date().toLocaleString(undefined, {
    year: 'numeric',
    month: 'short',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
  });

  const hasSi = Boolean(alert.title_si || alert.message_si);
  const hasTa = Boolean(alert.title_ta || alert.message_ta);

  const sinhalaSection = hasSi
    ? `
      <section class="lang-section">
        <div class="lang-label">සිංහල (SINHALA)</div>
        ${alert.title_si ? `<h3 class="lang-title si-font">${escapeHtml(alert.title_si)}</h3>` : ''}
        ${alert.message_si ? `<div class="lang-body si-font">${escapeHtml(alert.message_si).replace(/\r?\n/g, '<br />')}</div>` : ''}
      </section>`
    : '';

  const tamilSection = hasTa
    ? `
      <section class="lang-section">
        <div class="lang-label">தமிழ் (TAMIL)</div>
        ${alert.title_ta ? `<h3 class="lang-title ta-font">${escapeHtml(alert.title_ta)}</h3>` : ''}
        ${alert.message_ta ? `<div class="lang-body ta-font">${escapeHtml(alert.message_ta).replace(/\r?\n/g, '<br />')}</div>` : ''}
      </section>`
    : '';

  const html = `<!doctype html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <title>DMEAS Official Alert Bulletin #${alert.id}</title>
  <link rel="preconnect" href="https://fonts.googleapis.com" />
  <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin />
  <link
    href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600&family=Noto+Sans+Sinhala:wght@400;600;700&family=Noto+Sans+Tamil:wght@400;600;700&family=Plus+Jakarta+Sans:wght@600;700&display=swap"
    rel="stylesheet"
  />
  <style>
    @page {
      size: A4;
      margin: 14mm;
    }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      padding: 24px;
      background: #F4F4F5;
      color: #18181B;
      font-family: 'Inter', -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif;
      -webkit-print-color-adjust: exact;
      print-color-adjust: exact;
    }
    .si-font { font-family: 'Noto Sans Sinhala', 'Inter', sans-serif; }
    .ta-font { font-family: 'Noto Sans Tamil', 'Inter', sans-serif; }
    .toolbar {
      max-width: 780px;
      margin: 0 auto 16px;
      display: flex;
      justify-content: flex-end;
      gap: 10px;
    }
    .btn {
      padding: 9px 16px;
      border-radius: 8px;
      border: 1px solid #D4D4D8;
      background: #FFFFFF;
      color: #18181B;
      font-size: 13px;
      font-weight: 600;
      cursor: pointer;
    }
    .btn-primary {
      background: #18181B;
      border-color: #18181B;
      color: #FFFFFF;
    }
    .sheet {
      max-width: 780px;
      margin: 0 auto;
      background: #FFFFFF;
      border: 1px solid #E4E4E7;
      border-radius: 10px;
      overflow: hidden;
    }
    .severity-bar {
      height: 6px;
      background: ${sev.bar};
    }
    .header {
      padding: 22px 28px 18px;
      border-bottom: 1px solid #E4E4E7;
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 16px;
    }
    .brand {
      display: flex;
      align-items: center;
      gap: 14px;
    }
    .brand img {
      width: 44px;
      height: 44px;
      object-fit: contain;
    }
    .brand-kicker {
      font-size: 11px;
      font-weight: 700;
      letter-spacing: 0.08em;
      text-transform: uppercase;
      color: #71717A;
    }
    .brand-title {
      margin: 2px 0 0;
      font-family: 'Plus Jakarta Sans', sans-serif;
      font-size: 17px;
      font-weight: 700;
      letter-spacing: -0.02em;
      color: #18181B;
    }
    .header-meta {
      text-align: right;
      display: flex;
      flex-direction: column;
      align-items: flex-end;
      gap: 6px;
    }
    .alert-id {
      font-family: 'Plus Jakarta Sans', sans-serif;
      font-size: 14px;
      font-weight: 700;
      font-variant-numeric: tabular-nums;
      color: #18181B;
    }
    .pill {
      display: inline-block;
      padding: 3px 10px;
      border-radius: 999px;
      font-size: 11px;
      font-weight: 700;
      letter-spacing: 0.05em;
    }
    .body {
      padding: 24px 28px;
    }
    .badges {
      display: flex;
      align-items: center;
      gap: 8px;
      margin-bottom: 14px;
    }
    .alert-title {
      margin: 0 0 18px;
      font-family: 'Plus Jakarta Sans', sans-serif;
      font-size: 22px;
      font-weight: 700;
      letter-spacing: -0.02em;
      line-height: 1.3;
      color: #18181B;
    }
    .meta-grid {
      display: grid;
      grid-template-columns: repeat(2, minmax(0, 1fr));
      gap: 12px 20px;
      padding: 16px 18px;
      background: #FAFAFA;
      border: 1px solid #E4E4E7;
      border-radius: 8px;
      margin-bottom: 22px;
    }
    .meta-item { display: flex; flex-direction: column; gap: 2px; }
    .meta-label {
      font-size: 11px;
      font-weight: 600;
      text-transform: uppercase;
      letter-spacing: 0.04em;
      color: #71717A;
    }
    .meta-val {
      font-size: 13px;
      font-weight: 600;
      color: #18181B;
      font-variant-numeric: tabular-nums;
    }
    .meta-sub {
      font-size: 12px;
      color: #71717A;
    }
    .lang-section {
      padding: 16px 18px;
      border: 1px solid #E4E4E7;
      border-radius: 8px;
      margin-bottom: 14px;
      background: #FFFFFF;
    }
    .lang-label {
      font-size: 11px;
      font-weight: 700;
      letter-spacing: 0.06em;
      color: #71717A;
      margin-bottom: 8px;
    }
    .lang-title {
      margin: 0 0 8px;
      font-size: 16px;
      font-weight: 700;
      color: #18181B;
    }
    .lang-body {
      font-size: 14px;
      line-height: 1.7;
      color: #18181B;
    }
    .footer {
      padding: 14px 28px;
      border-top: 1px solid #E4E4E7;
      background: #FAFAFA;
      display: flex;
      justify-content: space-between;
      align-items: center;
      gap: 12px;
      font-size: 11.5px;
      color: #71717A;
      font-variant-numeric: tabular-nums;
    }
    @media print {
      body { background: #FFFFFF; padding: 0; }
      .toolbar { display: none !important; }
      .sheet { border: none; border-radius: 0; max-width: 100%; }
    }
  </style>
</head>
<body>
  <div class="toolbar">
    <button class="btn" onclick="window.close()">Close</button>
    <button class="btn btn-primary" onclick="window.print()">Print / Save as PDF</button>
  </div>

  <article class="sheet">
    <div class="severity-bar"></div>
    <header class="header">
      <div class="brand">
        <img src="${escapeHtml(logoUrl)}" alt="DMEAS" />
        <div>
          <div class="brand-kicker">Official Alert Bulletin</div>
          <h1 class="brand-title">DMEAS — Disaster Management &amp; Emergency Alert System</h1>
        </div>
      </div>
      <div class="header-meta">
        <span class="alert-id">Bulletin #${alert.id}</span>
        <span class="pill" style="background:${st.bg};color:${st.text};">${st.label}</span>
      </div>
    </header>

    <div class="body">
      <div class="badges">
        <span class="pill" style="background:${sev.bg};color:${sev.text};">${sev.label} SEVERITY</span>
        <span class="pill" style="background:#F4F4F5;color:#52525B;">${escapeHtml(disasterLabel.toUpperCase())}</span>
      </div>

      <h2 class="alert-title">${escapeHtml(alert.title)}</h2>

      <div class="meta-grid">
        <div class="meta-item">
          <span class="meta-label">Disaster Type</span>
          <span class="meta-val">${escapeHtml(disasterLabel)}</span>
        </div>
        <div class="meta-item">
          <span class="meta-label">Target Districts</span>
          <span class="meta-val">${escapeHtml(districts)}</span>
        </div>
        <div class="meta-item">
          <span class="meta-label">Issued At</span>
          <span class="meta-val">${escapeHtml(formatUtcAndLocal(alert.createdAt))}</span>
        </div>
        <div class="meta-item">
          <span class="meta-label">Issued By</span>
          <span class="meta-val">${escapeHtml(alert.createdByName || '—')}</span>
          ${alert.createdByEmail ? `<span class="meta-sub">${escapeHtml(alert.createdByEmail)}</span>` : ''}
        </div>
        ${
          alert.resolvedAt
            ? `
        <div class="meta-item">
          <span class="meta-label">${alert.status === 'cancelled' ? 'Cancelled At' : 'Resolved At'}</span>
          <span class="meta-val">${escapeHtml(formatUtcAndLocal(alert.resolvedAt))}</span>
        </div>
        <div class="meta-item">
          <span class="meta-label">${alert.status === 'cancelled' ? 'Cancelled By' : 'Resolved By'}</span>
          <span class="meta-val">${escapeHtml(alert.resolvedByName || '—')}</span>
        </div>`
            : ''
        }
      </div>

      <section class="lang-section">
        <div class="lang-label">ENGLISH</div>
        <div class="lang-body">${escapeHtml(alert.message).replace(/\r?\n/g, '<br />')}</div>
      </section>

      ${sinhalaSection}
      ${tamilSection}
    </div>

    <footer class="footer">
      <span>Issued via DMEAS Admin Portal</span>
      <span>Generated: ${escapeHtml(generatedAt)}</span>
    </footer>
  </article>

  <script>
    window.addEventListener('load', function () {
      if (document.fonts && document.fonts.ready) {
        document.fonts.ready.then(function () {
          setTimeout(function () { window.print(); }, 250);
        });
      } else {
        setTimeout(function () { window.print(); }, 350);
      }
    });
  </script>
</body>
</html>`;

  win.document.open();
  win.document.write(html);
  win.document.close();
  return true;
}
