export type CompressionPreset = 'high_archive' | 'balanced' | 'extreme';

export interface RedactRect {
  pageIndex: number;
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface PdfMetadataReport {
  hadAuthor: boolean;
  hadCreator: boolean;
  hadProducer: boolean;
  hadDates: boolean;
  hadXmp: boolean;
  hasCompressedStreams: boolean;
  requiresPdfRebuild: boolean;
  strippedFields: string[];
}

export interface PenetrationCheckResult {
  passed: boolean;
  regionCount: number;
  extractedChars: number;
  extractedBytes: number;
  usedRasterFallbackPages: number[];
}

export interface PdfStripResult {
  bytes: Uint8Array;
  report: PdfMetadataReport;
}

const INFO_KEYS: string[] = [
  'Author',
  'Creator',
  'Producer',
  'Title',
  'Subject',
  'Keywords',
  'CreationDate',
  'ModDate'
];

function bytesToLatin1(bytes: Uint8Array): string {
  let out: string = '';
  for (let i = 0; i < bytes.length; i++) {
    out += String.fromCharCode(bytes[i]);
  }
  return out;
}

function isPdfDelimiterOrSpace(ch: string): boolean {
  return (
    ch === ' ' ||
    ch === '\t' ||
    ch === '\r' ||
    ch === '\n' ||
    ch === '(' ||
    ch === '<' ||
    ch === '/' ||
    ch === '[' ||
    ch === ']' ||
    ch === '>' ||
    ch === ')'
  );
}

function addUniqueField(list: string[], field: string): void {
  if (!list.includes(field)) {
    list.push(field);
  }
}

function blankRangeWithSpaces(bytes: Uint8Array, start: number, end: number): void {
  for (let i = start; i < end && i < bytes.length; i++) {
    bytes[i] = 0x20;
  }
}

function utf8ByteLength(text: string): number {
  let total: number = 0;
  for (let i = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    if (code <= 0x7f) {
      total += 1;
    } else if (code <= 0x7ff) {
      total += 2;
    } else if (code >= 0xd800 && code <= 0xdbff && i + 1 < text.length) {
      const next: number = text.charCodeAt(i + 1);
      if (next >= 0xdc00 && next <= 0xdfff) {
        total += 4;
        i++;
        continue;
      }
      total += 3;
    } else {
      total += 3;
    }
  }
  return total;
}

export function stripPdfBytesMetadata(pdfBytes: Uint8Array): PdfStripResult {
  const out: Uint8Array = new Uint8Array(pdfBytes);
  const text: string = bytesToLatin1(out);
  const strippedFields: string[] = [];

  let hadAuthor: boolean = false;
  let hadCreator: boolean = false;
  let hadProducer: boolean = false;
  let hadDates: boolean = false;
  let hadXmp: boolean = false;

  const hasCompressedStreams: boolean =
    text.includes('/ObjStm') || text.includes('/XRef') || text.includes('/FlateDecode');

  // 1. Strip uncompressed /Info dictionary string values in-place with spaces
  for (let k = 0; k < INFO_KEYS.length; k++) {
    const key: string = INFO_KEYS[k];
    const token: string = '/' + key;
    let searchFrom: number = 0;
    while (searchFrom < text.length) {
      const idx: number = text.indexOf(token, searchFrom);
      if (idx < 0) {
        break;
      }
      const afterKeyIdx: number = idx + token.length;
      searchFrom = afterKeyIdx;
      if (afterKeyIdx < text.length && !isPdfDelimiterOrSpace(text.charAt(afterKeyIdx))) {
        continue;
      }
      let valPos: number = afterKeyIdx;
      while (valPos < text.length) {
        const c: string = text.charAt(valPos);
        if (c === ' ' || c === '\t' || c === '\r' || c === '\n') {
          valPos++;
        } else {
          break;
        }
      }
      if (valPos >= text.length) {
        break;
      }
      const openChar: string = text.charAt(valPos);
      if (openChar === '(') {
        let depth: number = 1;
        let p: number = valPos + 1;
        let escaped: boolean = false;
        while (p < text.length && depth > 0) {
          const ch: string = text.charAt(p);
          if (escaped) {
            escaped = false;
          } else if (ch === '\\') {
            escaped = true;
          } else if (ch === '(') {
            depth++;
          } else if (ch === ')') {
            depth--;
            if (depth === 0) {
              break;
            }
          }
          p++;
        }
        if (depth === 0) {
          blankRangeWithSpaces(out, valPos + 1, p);
          addUniqueField(strippedFields, key);
          if (key === 'Author') hadAuthor = true;
          if (key === 'Creator') hadCreator = true;
          if (key === 'Producer') hadProducer = true;
          if (key === 'CreationDate' || key === 'ModDate') hadDates = true;
          searchFrom = p + 1;
        }
      } else if (openChar === '<' && text.charAt(valPos + 1) !== '<') {
        const closeIdx: number = text.indexOf('>', valPos + 1);
        if (closeIdx > valPos) {
          blankRangeWithSpaces(out, valPos + 1, closeIdx);
          addUniqueField(strippedFields, key);
          if (key === 'Author') hadAuthor = true;
          if (key === 'Creator') hadCreator = true;
          if (key === 'Producer') hadProducer = true;
          if (key === 'CreationDate' || key === 'ModDate') hadDates = true;
          searchFrom = closeIdx + 1;
        }
      }
    }
  }

  // 2. Strip XMP metadata blocks while preserving exact byte length
  let xmpStart: number = text.indexOf('<x:xmpmeta');
  while (xmpStart >= 0) {
    const closeTag: string = '</x:xmpmeta>';
    const xmpEnd: number = text.indexOf(closeTag, xmpStart);
    if (xmpEnd < 0) {
      break;
    }
    blankRangeWithSpaces(out, xmpStart, xmpEnd + closeTag.length);
    hadXmp = true;
    addUniqueField(strippedFields, 'XMP');
    xmpStart = text.indexOf('<x:xmpmeta', xmpEnd + closeTag.length);
  }

  // Strip bare <rdf:RDF>...</rdf:RDF> blocks even without <x:xmpmeta> wrapper
  let rdfStart: number = text.indexOf('<rdf:RDF');
  while (rdfStart >= 0) {
    const rdfCloseTag: string = '</rdf:RDF>';
    const rdfEnd: number = text.indexOf(rdfCloseTag, rdfStart);
    if (rdfEnd < 0) {
      break;
    }
    blankRangeWithSpaces(out, rdfStart, rdfEnd + rdfCloseTag.length);
    hadXmp = true;
    addUniqueField(strippedFields, 'XMP');
    rdfStart = text.indexOf('<rdf:RDF', rdfEnd + rdfCloseTag.length);
  }

  // Also check xpacket wrapper if present
  let pktStart: number = text.indexOf('<?xpacket');
  while (pktStart >= 0) {
    const pktEnd: number = text.indexOf('?>', pktStart);
    if (pktEnd < 0) {
      break;
    }
    blankRangeWithSpaces(out, pktStart, pktEnd + 2);
    hadXmp = true;
    addUniqueField(strippedFields, 'XMP');
    pktStart = text.indexOf('<?xpacket', pktEnd + 2);
  }

  return {
    bytes: out,
    report: {
      hadAuthor: hadAuthor,
      hadCreator: hadCreator,
      hadProducer: hadProducer,
      hadDates: hadDates,
      hadXmp: hadXmp,
      hasCompressedStreams: hasCompressedStreams,
      requiresPdfRebuild: hasCompressedStreams,
      strippedFields: strippedFields
    }
  };
}

export function evaluatePenetrationCheck(
  regionTexts: string[],
  usedRasterFallbackPages: number[]
): PenetrationCheckResult {
  let extractedChars: number = 0;
  let extractedBytes: number = 0;
  for (let i = 0; i < regionTexts.length; i++) {
    const cleaned: string = regionTexts[i].replace(/\s+/g, '');
    if (cleaned.length > 0) {
      extractedChars += cleaned.length;
      extractedBytes += utf8ByteLength(cleaned);
    }
  }
  return {
    passed: extractedChars === 0,
    regionCount: regionTexts.length,
    extractedChars: extractedChars,
    extractedBytes: extractedBytes,
    usedRasterFallbackPages: usedRasterFallbackPages.slice()
  };
}

export function estimateCompressedPdfSize(originalBytes: number, preset: CompressionPreset): number {
  if (originalBytes <= 0) {
    return 0;
  }
  let ratio: number = 0.55;
  if (preset === 'high_archive') {
    ratio = 0.85;
  } else if (preset === 'extreme') {
    ratio = 0.25;
  }
  const estimated: number = Math.round(originalBytes * ratio);
  return Math.max(1, Math.min(originalBytes, estimated));
}

export function reorderPages<T>(pages: T[], fromIndex: number, toIndex: number): T[] {
  const copy: T[] = pages.slice();
  if (
    fromIndex < 0 ||
    fromIndex >= copy.length ||
    toIndex < 0 ||
    toIndex >= copy.length ||
    fromIndex === toIndex
  ) {
    return copy;
  }
  const moved: T[] = copy.splice(fromIndex, 1);
  if (moved.length > 0) {
    copy.splice(toIndex, 0, moved[0]);
  }
  return copy;
}

export function deletePageAt<T>(pages: T[], index: number): T[] {
  const copy: T[] = pages.slice();
  if (index >= 0 && index < copy.length) {
    copy.splice(index, 1);
  }
  return copy;
}
