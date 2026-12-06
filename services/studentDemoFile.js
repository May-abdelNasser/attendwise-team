'use strict';
/**
 * services/studentDemoFile.js
 * Mock attachments and seeded submissions have no real file on disk. This helper builds a tiny,
 * valid placeholder so the Download buttons work in the demo. It is only used while the mock
 * data has no stored file; real uploads are streamed from disk instead.
 */

const path = require('path');

function pdfEscape(text) {
  return String(text)
    .replace(/[\\()]/g, '\\$&')
    .replace(/[^\x20-\x7E]/g, '?');
}

/** Minimal one-page PDF (Helvetica text only). */
function buildPdf(lines) {
  const stream = `BT\n/F1 14 Tf\n72 740 Td\n20 TL\n${lines.map((l) => `(${pdfEscape(l)}) Tj T*`).join('\n')}\nET`;
  const objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>',
    `<< /Length ${Buffer.byteLength(stream)} >>\nstream\n${stream}\nendstream`,
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ];

  let out = '%PDF-1.4\n';
  const offsets = [];
  objects.forEach((body, i) => {
    offsets.push(Buffer.byteLength(out));
    out += `${i + 1} 0 obj\n${body}\nendobj\n`;
  });
  const xrefAt = Buffer.byteLength(out);
  out += `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n`;
  out += offsets.map((o) => `${String(o).padStart(10, '0')} 00000 n \n`).join('');
  out += `trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n${xrefAt}\n%%EOF\n`;
  return Buffer.from(out, 'latin1');
}

/** Empty but valid ZIP archive (just the end-of-central-directory record). */
function buildEmptyZip() {
  return Buffer.concat([Buffer.from([0x50, 0x4b, 0x05, 0x06]), Buffer.alloc(18)]);
}

/**
 * @returns {{ buffer: Buffer, contentType: string }}
 */
function buildDemoFile(fileName, description) {
  const ext = path.extname(fileName).toLowerCase();
  const lines = [
    'KSU Portal - demo placeholder',
    '',
    `File: ${fileName}`,
    description || 'This file is mock data. Real files come from the database module.',
  ];

  if (ext === '.pdf') return { buffer: buildPdf(lines), contentType: 'application/pdf' };
  if (ext === '.zip') return { buffer: buildEmptyZip(), contentType: 'application/zip' };
  return { buffer: Buffer.from(lines.join('\n'), 'utf8'), contentType: 'text/plain; charset=utf-8' };
}

module.exports = { buildDemoFile };
