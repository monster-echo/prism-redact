export type PiiKind = 'id_card' | 'phone' | 'bank_card' | 'credit_code' | 'license_plate' | 'email';

export interface BoundingBox {
  left: number;
  top: number;
  width: number;
  height: number;
}

export interface TextOcrLine {
  text: string;
  left: number;
  top: number;
  width: number;
  height: number;
}

export interface PiiMatch {
  id: string;
  kind: PiiKind;
  label: string;
  maskedPreview: string;
  start: number;
  end: number;
  box: BoundingBox;
}

const ID_WEIGHTS: number[] = [7, 9, 10, 5, 8, 4, 2, 1, 6, 3, 7, 9, 10, 5, 8, 4, 2];
const ID_CHECK_CHARS: string[] = ['1', '0', 'X', '9', '8', '7', '6', '5', '4', '3', '2'];

const USCC_CHARSET: string = '0123456789ABCDEFGHJKLMNPQRTUWXY';
const USCC_WEIGHTS: number[] = [1, 3, 9, 27, 19, 26, 16, 17, 20, 29, 25, 13, 8, 24, 10, 30, 28];

function isAsciiAlphaNum(ch: string): boolean {
  if (ch.length === 0) {
    return false;
  }
  const code: number = ch.charCodeAt(0);
  return (code >= 48 && code <= 57) || (code >= 65 && code <= 90) || (code >= 97 && code <= 122);
}

function isAsciiDigit(ch: string): boolean {
  if (ch.length === 0) {
    return false;
  }
  const code: number = ch.charCodeAt(0);
  return code >= 48 && code <= 57;
}

function hasAlnumBoundary(text: string, start: number, end: number): boolean {
  const prev: string = start > 0 ? text.charAt(start - 1) : '';
  const next: string = end < text.length ? text.charAt(end) : '';
  return !isAsciiAlphaNum(prev) && !isAsciiAlphaNum(next);
}

function hasDigitBoundary(text: string, start: number, end: number): boolean {
  const prev: string = start > 0 ? text.charAt(start - 1) : '';
  const next: string = end < text.length ? text.charAt(end) : '';
  return !isAsciiDigit(prev) && !isAsciiDigit(next);
}

export function isValidChineseIdCard(id: string): boolean {
  const normalized: string = id.trim().toUpperCase();
  if (!/^[1-9]\d{5}(18|19|20)\d{2}(0[1-9]|1[0-2])(0[1-9]|[12]\d|3[01])\d{3}[0-9X]$/.test(normalized)) {
    return false;
  }
  const year: number = parseInt(normalized.slice(6, 10), 10);
  const month: number = parseInt(normalized.slice(10, 12), 10);
  const day: number = parseInt(normalized.slice(12, 14), 10);
  const dateCheck: Date = new Date(year, month - 1, day);
  if (
    dateCheck.getFullYear() !== year ||
    dateCheck.getMonth() !== month - 1 ||
    dateCheck.getDate() !== day
  ) {
    return false;
  }
  let sum: number = 0;
  for (let i = 0; i < 17; i++) {
    sum += parseInt(normalized.charAt(i), 10) * ID_WEIGHTS[i];
  }
  const expected: string = ID_CHECK_CHARS[sum % 11];
  return normalized.charAt(17) === expected;
}

export function isValidLuhnBankCard(card: string): boolean {
  const digits: string = card.replace(/[\s-]/g, '');
  if (!/^\d{13,19}$/.test(digits)) {
    return false;
  }
  let sum: number = 0;
  let shouldDouble: boolean = false;
  for (let i = digits.length - 1; i >= 0; i--) {
    let d: number = parseInt(digits.charAt(i), 10);
    if (shouldDouble) {
      d *= 2;
      if (d > 9) {
        d -= 9;
      }
    }
    sum += d;
    shouldDouble = !shouldDouble;
  }
  return sum % 10 === 0;
}

export function isValidUnifiedSocialCreditCode(code: string): boolean {
  const normalized: string = code.trim().toUpperCase();
  if (normalized.length !== 18) {
    return false;
  }
  if (!/^[159Y][1239]\d{6}[0-9A-HJ-NPQRTUWXY]{10}$/.test(normalized)) {
    return false;
  }
  let sum: number = 0;
  for (let i = 0; i < 17; i++) {
    const idx: number = USCC_CHARSET.indexOf(normalized.charAt(i));
    if (idx < 0) {
      return false;
    }
    sum += idx * USCC_WEIGHTS[i];
  }
  const checkIdx: number = (31 - (sum % 31)) % 31;
  return normalized.charAt(17) === USCC_CHARSET.charAt(checkIdx);
}

function maskToken(kind: PiiKind, raw: string): string {
  const clean: string = raw.trim();
  if (kind === 'id_card') {
    return clean.slice(0, 6) + '********' + clean.slice(clean.length - 4);
  }
  if (kind === 'phone') {
    const digits: string = clean.replace(/[\s-]/g, '');
    return digits.slice(0, 3) + '****' + digits.slice(digits.length - 4);
  }
  if (kind === 'bank_card') {
    const digits: string = clean.replace(/[\s-]/g, '');
    return digits.slice(0, 4) + '****' + digits.slice(digits.length - 4);
  }
  if (kind === 'credit_code') {
    return clean.slice(0, 4) + '**********' + clean.slice(clean.length - 4);
  }
  if (kind === 'license_plate') {
    return clean.slice(0, 2) + '***' + clean.slice(clean.length - 2);
  }
  const atIdx: number = clean.indexOf('@');
  if (atIdx > 1) {
    return clean.slice(0, 2) + '***' + clean.slice(atIdx);
  }
  return '***' + (atIdx >= 0 ? clean.slice(atIdx) : '');
}

function overlapsExisting(matches: PiiMatch[], start: number, end: number): boolean {
  for (let i = 0; i < matches.length; i++) {
    const m: PiiMatch = matches[i];
    if (start < m.end && end > m.start) {
      return true;
    }
  }
  return false;
}

export function detectPiiInText(text: string): PiiMatch[] {
  if (text.length === 0) {
    return [];
  }
  const matches: PiiMatch[] = [];
  let seq: number = 0;

  // 1. Chinese 18-digit Resident ID Card
  const idRe: RegExp = /[1-9]\d{16}[0-9Xx]/g;
  let m: RegExpExecArray | null = idRe.exec(text);
  while (m !== null) {
    const start: number = m.index;
    const end: number = start + m[0].length;
    if (hasAlnumBoundary(text, start, end) && isValidChineseIdCard(m[0])) {
      matches.push({
        id: 'pii_' + (seq++).toString(),
        kind: 'id_card',
        label: '身份证号',
        maskedPreview: maskToken('id_card', m[0]),
        start: start,
        end: end,
        box: { left: 0, top: 0, width: 0, height: 0 }
      });
    }
    m = idRe.exec(text);
  }

  // 2. Unified Social Credit Code
  const usccRe: RegExp = /[0-9A-Za-z]{18}/g;
  m = usccRe.exec(text);
  while (m !== null) {
    const start: number = m.index;
    const end: number = start + m[0].length;
    if (
      !overlapsExisting(matches, start, end) &&
      hasAlnumBoundary(text, start, end) &&
      isValidUnifiedSocialCreditCode(m[0])
    ) {
      matches.push({
        id: 'pii_' + (seq++).toString(),
        kind: 'credit_code',
        label: '统一社会信用代码',
        maskedPreview: maskToken('credit_code', m[0]),
        start: start,
        end: end,
        box: { left: 0, top: 0, width: 0, height: 0 }
      });
    }
    m = usccRe.exec(text);
  }

  // 3. Bank Card (13-19 digits, optional single-line spaces/hyphens without crossing newlines)
  const lineRunsRe: RegExp = /\d[\d \t-]{11,}\d/g;
  m = lineRunsRe.exec(text);
  while (m !== null) {
    const runStart: number = m.index;
    const runEnd: number = runStart + m[0].length;
    if (hasDigitBoundary(text, runStart, runEnd)) {
      const runText: string = m[0];
      // Tokenize digit groups separated by [ \t-] within this single-line run
      const groupStarts: number[] = [];
      const groupEnds: number[] = [];
      const groupTexts: string[] = [];
      const grpRe: RegExp = /\d+/g;
      let gm: RegExpExecArray | null = grpRe.exec(runText);
      while (gm !== null) {
        groupStarts.push(runStart + gm.index);
        groupEnds.push(runStart + gm.index + gm[0].length);
        groupTexts.push(gm[0]);
        gm = grpRe.exec(runText);
      }

      let gi: number = 0;
      while (gi < groupTexts.length) {
        let matchedEndGroup: number = -1;
        // First check single contiguous 13-19 digit token
        if (
          groupTexts[gi].length >= 13 &&
          groupTexts[gi].length <= 19 &&
          !overlapsExisting(matches, groupStarts[gi], groupEnds[gi]) &&
          isValidLuhnBankCard(groupTexts[gi])
        ) {
          matchedEndGroup = gi;
        } else if (groupTexts[gi].length >= 2 && groupTexts[gi].length <= 6) {
          // Check grouped card digits (each group 2..6 digits, e.g. 4-4-4-4 or 4-4-4-4-3)
          let combinedDigits: string = groupTexts[gi];
          for (let gj: number = gi + 1; gj < groupTexts.length; gj++) {
            if (groupTexts[gj].length < 2 || groupTexts[gj].length > 6) {
              break;
            }
            combinedDigits += groupTexts[gj];
            if (combinedDigits.length > 19) {
              break;
            }
            if (
              combinedDigits.length >= 13 &&
              !overlapsExisting(matches, groupStarts[gi], groupEnds[gj]) &&
              isValidLuhnBankCard(combinedDigits)
            ) {
              matchedEndGroup = gj;
            }
          }
        }

        if (matchedEndGroup >= gi) {
          const hitStart: number = groupStarts[gi];
          const hitEnd: number = groupEnds[matchedEndGroup];
          const rawSlice: string = text.slice(hitStart, hitEnd);
          matches.push({
            id: 'pii_' + (seq++).toString(),
            kind: 'bank_card',
            label: '银行卡号',
            maskedPreview: maskToken('bank_card', rawSlice),
            start: hitStart,
            end: hitEnd,
            box: { left: 0, top: 0, width: 0, height: 0 }
          });
          gi = matchedEndGroup + 1;
        } else {
          gi++;
        }
      }
    }
    m = lineRunsRe.exec(text);
  }

  // 4. Chinese Mobile Phone (single line only)
  const phoneRe: RegExp = /1[3-9]\d[ \t-]?\d{4}[ \t-]?\d{4}/g;
  m = phoneRe.exec(text);
  while (m !== null) {
    const start: number = m.index;
    const end: number = start + m[0].length;
    if (!overlapsExisting(matches, start, end) && hasDigitBoundary(text, start, end)) {
      matches.push({
        id: 'pii_' + (seq++).toString(),
        kind: 'phone',
        label: '手机号',
        maskedPreview: maskToken('phone', m[0]),
        start: start,
        end: end,
        box: { left: 0, top: 0, width: 0, height: 0 }
      });
    }
    m = phoneRe.exec(text);
  }

  // 5. Email Address
  const emailRe: RegExp = /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g;
  m = emailRe.exec(text);
  while (m !== null) {
    const start: number = m.index;
    const end: number = start + m[0].length;
    if (!overlapsExisting(matches, start, end)) {
      matches.push({
        id: 'pii_' + (seq++).toString(),
        kind: 'email',
        label: '电子邮箱',
        maskedPreview: maskToken('email', m[0]),
        start: start,
        end: end,
        box: { left: 0, top: 0, width: 0, height: 0 }
      });
    }
    m = emailRe.exec(text);
  }

  // 6. Chinese Vehicle License Plate (traditional 7 chars & new-energy 8 chars)
  const plateRe: RegExp =
    /[京津沪渝冀豫云辽黑湘皖鲁新苏浙赣鄂桂甘晋蒙陕吉闽贵粤青藏川宁琼使领][A-Z][A-HJ-NP-Z0-9]{5,6}/g;
  m = plateRe.exec(text);
  while (m !== null) {
    const start: number = m.index;
    const end: number = start + m[0].length;
    const nextChar: string = end < text.length ? text.charAt(end) : '';
    if (!overlapsExisting(matches, start, end) && !isAsciiAlphaNum(nextChar)) {
      matches.push({
        id: 'pii_' + (seq++).toString(),
        kind: 'license_plate',
        label: '车牌号',
        maskedPreview: maskToken('license_plate', m[0]),
        start: start,
        end: end,
        box: { left: 0, top: 0, width: 0, height: 0 }
      });
    }
    m = plateRe.exec(text);
  }

  matches.sort((a: PiiMatch, b: PiiMatch) => a.start - b.start);
  return matches;
}

function boxesOverlap(a: BoundingBox, b: BoundingBox): boolean {
  return (
    a.left < b.left + b.width &&
    b.left < a.left + a.width &&
    a.top < b.top + b.height &&
    b.top < a.top + a.height
  );
}

function mergeTwoBoxes(a: BoundingBox, b: BoundingBox): BoundingBox {
  const left: number = Math.min(a.left, b.left);
  const top: number = Math.min(a.top, b.top);
  const right: number = Math.max(a.left + a.width, b.left + b.width);
  const bottom: number = Math.max(a.top + a.height, b.top + b.height);
  return {
    left: left,
    top: top,
    width: right - left,
    height: bottom - top
  };
}

export function detectPiiInOcrLines(lines: TextOcrLine[]): PiiMatch[] {
  const rawMatches: PiiMatch[] = [];
  let seq: number = 0;

  for (let i = 0; i < lines.length; i++) {
    const line: TextOcrLine = lines[i];
    if (line.text.length === 0) {
      continue;
    }
    const lineHits: PiiMatch[] = detectPiiInText(line.text);
    const totalLen: number = Math.max(1, line.text.length);
    for (let j = 0; j < lineHits.length; j++) {
      const hit: PiiMatch = lineHits[j];
      const boxLeft: number = line.left + (hit.start / totalLen) * line.width;
      const boxWidth: number = Math.max(1, ((hit.end - hit.start) / totalLen) * line.width);
      rawMatches.push({
        id: 'ocr_pii_' + (seq++).toString(),
        kind: hit.kind,
        label: hit.label,
        maskedPreview: hit.maskedPreview,
        start: hit.start,
        end: hit.end,
        box: {
          left: boxLeft,
          top: line.top,
          width: boxWidth,
          height: line.height
        }
      });
    }
  }

  // Merge overlapping bounding boxes
  const merged: PiiMatch[] = [];
  for (let i = 0; i < rawMatches.length; i++) {
    const candidate: PiiMatch = rawMatches[i];
    let mergedIntoExisting: boolean = false;
    for (let j = 0; j < merged.length; j++) {
      const target: PiiMatch = merged[j];
      if (boxesOverlap(target.box, candidate.box)) {
        target.box = mergeTwoBoxes(target.box, candidate.box);
        mergedIntoExisting = true;
        break;
      }
    }
    if (!mergedIntoExisting) {
      merged.push(candidate);
    }
  }

  return merged;
}
