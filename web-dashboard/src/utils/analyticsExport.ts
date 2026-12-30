import { zipSync } from 'fflate';

export type WorkbookCell = string | number | boolean | null | undefined;

/** Creates an Office Open XML workbook with inline strings, avoiding spreadsheet formula interpretation. */
export function createAnalyticsWorkbook(sheets: Array<{ name: string; rows: WorkbookCell[][] }>): Blob {
  const selected = sheets.slice(0, 10).map((sheet, index) => ({
    name: sheet.name.replace(/[\\/?*:[\]]/g, ' ').slice(0, 31) || `Sheet${index + 1}`,
    rows: sheet.rows,
  }));
  const files: Record<string, Uint8Array> = {
    '[Content_Types].xml': enc(contentTypes(selected.length)),
    '_rels/.rels': enc(rootRelationships),
    'xl/workbook.xml': enc(workbookXml(selected.map((sheet) => sheet.name))),
    'xl/_rels/workbook.xml.rels': enc(workbookRelationships(selected.length)),
  };
  selected.forEach((sheet, index) => { files[`xl/worksheets/sheet${index + 1}.xml`] = enc(worksheetXml(sheet.rows)); });
  const zipped = zipSync(files, { level: 6 });
  return new Blob([zipped.buffer.slice(zipped.byteOffset, zipped.byteOffset + zipped.byteLength) as ArrayBuffer], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' });
}

function enc(value: string): Uint8Array { return new TextEncoder().encode(value); }
function escapeXml(value: unknown): string { return String(value ?? '').replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F]/g,'').replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;').replaceAll("'",'&apos;'); }
function column(index: number): string { let n=index+1, out=''; while(n>0){const rem=(n-1)%26;out=String.fromCharCode(65+rem)+out;n=Math.floor((n-1)/26);}return out; }
function worksheetXml(rows: WorkbookCell[][]): string {
  const xmlRows=rows.map((row,ri)=>`<row r="${ri+1}">${row.map((value,ci)=>{const ref=`${column(ci)}${ri+1}`;if(typeof value==='number'&&Number.isFinite(value))return `<c r="${ref}" t="n"><v>${value}</v></c>`;if(typeof value==='boolean')return `<c r="${ref}" t="b"><v>${value?1:0}</v></c>`;return `<c r="${ref}" t="inlineStr"><is><t xml:space="preserve">${escapeXml(value)}</t></is></c>`;}).join('')}</row>`).join('');
  return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>${xmlRows}</sheetData></worksheet>`;
}
function contentTypes(count:number):string {const sheets=Array.from({length:count},(_,i)=>`<Override PartName="/xl/worksheets/sheet${i+1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>`).join('');return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>${sheets}</Types>`;}
function workbookXml(names:string[]):string {const sheets=names.map((name,i)=>`<sheet name="${escapeXml(name)}" sheetId="${i+1}" r:id="rId${i+1}"/>`).join('');return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>${sheets}</sheets></workbook>`;}
function workbookRelationships(count:number):string {const items=Array.from({length:count},(_,i)=>`<Relationship Id="rId${i+1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i+1}.xml"/>`).join('');return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">${items}</Relationships>`;}
const rootRelationships='<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>';
