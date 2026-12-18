import { TextOcrLine } from './PiiDetector';

export interface InvoiceRecord {
  id: string;
  sourceType: 'pdf' | 'image';
  fileName: string;
  sourceUri?: string;
  sellerName: string;
  sellerTaxId: string;
  invoiceNumber: string;
  issueDate: string;
  amountExclTax: number;
  taxAmount: number;
  totalAmount: number;
  confidence: number;
  needsReview: boolean;
  reviewReasons: string[];
  selected: boolean;
  rawLines: TextOcrLine[];
}

export interface InvoiceSummary {
  count: number;
  selectedCount: number;
  needsReviewCount: number;
  totalAmount: number;
  totalTax: number;
}

let invoiceIdSeq: number = 0;

function pad2(n: number): string {
  return n < 10 ? '0' + n.toString() : n.toString();
}

function roundMoney(value: number): number {
  return Math.round(value * 100) / 100;
}

function parseMoney(raw: string): number {
  return parseFloat(raw.replace(/,/g, ''));
}

function fnv1aHash(text: string): string {
  let hash: number = 2166136261;
  for (let i = 0; i < text.length; i++) {
    hash ^= text.charCodeAt(i);
    hash = Math.imul(hash, 16777619) >>> 0;
  }
  return hash.toString(16);
}

function cleanSellerName(raw: string): string {
  let s: string = raw.trim();
  const stopRe: RegExp =
    /\s+(?:统一社会信用代码|纳税人识别号|税号|合计|价税合计|地址|电话|开户行|账号|[0-9A-Za-z]{15,20})/;
  const stopMatch: RegExpExecArray | null = stopRe.exec(s);
  if (stopMatch !== null) {
    s = s.slice(0, stopMatch.index).trim();
  }
  return s;
}

function extractSellerScope(rawText: string): string {
  const sellerHeaderRe: RegExp = /(?:销售方信息|销售方|销方)/;
  const sellerHeaderMatch: RegExpExecArray | null = sellerHeaderRe.exec(rawText);
  if (sellerHeaderMatch !== null) {
    const startIdx: number = sellerHeaderMatch.index;
    const tail: string = rawText.slice(startIdx + sellerHeaderMatch[0].length);
    const endBoundaryRe: RegExp = /(?:购买方信息|购买方|购方|合计|价税合计|备注|开票人|收款人|复核)/;
    const endMatch: RegExpExecArray | null = endBoundaryRe.exec(tail);
    if (endMatch !== null) {
      return rawText.slice(startIdx, startIdx + sellerHeaderMatch[0].length + endMatch.index);
    }
    return rawText.slice(startIdx);
  }
  // No explicit seller block: exclude any explicit buyer line/section so buyer is not mistaken for seller
  return rawText.replace(/(?:购买方信息|购买方|购方)[^\r\n]*/g, '');
}

export function parseInvoiceFromOcrText(
  rawText: string,
  fileName: string,
  sourceType: 'pdf' | 'image',
  lines?: TextOcrLine[],
  sourceUri: string = ''
): InvoiceRecord {
  let invoiceNumber: string = '';
  const invNumMatch: RegExpExecArray | null =
    /(?:发票号码|号码)\s*[:：]?\s*(\d{20}|\d{8,12})/.exec(rawText);
  if (invNumMatch !== null) {
    invoiceNumber = invNumMatch[1];
  } else {
    const fallbackNum: RegExpExecArray | null = /\b(\d{20})\b/.exec(rawText);
    if (fallbackNum !== null) {
      invoiceNumber = fallbackNum[1];
    }
  }

  let issueDate: string = '';
  const dateMatch: RegExpExecArray | null =
    /(?:开票日期|日期)?\s*[:：]?\s*(\d{4})\s*[年\-/.]\s*(\d{1,2})\s*[月\-/.]\s*(\d{1,2})\s*日?/.exec(
      rawText
    );
  if (dateMatch !== null) {
    const year: number = parseInt(dateMatch[1], 10);
    const month: number = parseInt(dateMatch[2], 10);
    const day: number = parseInt(dateMatch[3], 10);
    if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
      issueDate = year.toString() + '-' + pad2(month) + '-' + pad2(day);
    }
  }

  const sellerScope: string = extractSellerScope(rawText);

  let sellerTaxId: string = '';
  const taxIdMatch: RegExpExecArray | null =
    /(?:纳税人识别号|统一社会信用代码|税号)\s*[:：]?\s*([0-9A-Za-z]{15,20})/.exec(sellerScope);
  if (taxIdMatch !== null) {
    sellerTaxId = taxIdMatch[1].toUpperCase();
  } else {
    const fallbackTax: RegExpExecArray | null = /\b([0-9A-Z]{18}|[0-9A-Z]{15})\b/.exec(sellerScope);
    if (fallbackTax !== null && fallbackTax[1] !== invoiceNumber) {
      sellerTaxId = fallbackTax[1];
    }
  }

  let sellerName: string = '';
  const sellerMatch: RegExpExecArray | null =
    /(?:销售方信息\s*)?(?:销售方名称|销方名称|名称)\s*[:：]\s*([^\r\n]+)/.exec(sellerScope);
  if (sellerMatch !== null) {
    sellerName = cleanSellerName(sellerMatch[1]);
  }

  let amountExclTax: number = 0;
  let taxAmount: number = 0;
  let totalAmount: number = 0;

  // Match 合计 (excluding 价税合计), supporting comma-formatted numbers
  const sanitizedForSubtotal: string = rawText.replace(/价税合计/g, 'TOTAL_WITH_TAX');
  const subtotalMatch: RegExpExecArray | null =
    /合计\s*[¥￥]?\s*([0-9]+(?:,[0-9]{3})*(?:\.[0-9]{1,2})?)(?:\s*[¥￥]?\s*([0-9]+(?:,[0-9]{3})*(?:\.[0-9]{1,2})?))?/.exec(
      sanitizedForSubtotal
    );
  if (subtotalMatch !== null) {
    amountExclTax = parseMoney(subtotalMatch[1]);
    if (subtotalMatch[2] !== undefined) {
      taxAmount = parseMoney(subtotalMatch[2]);
    }
  } else {
    const amtMatch: RegExpExecArray | null =
      /(?:不含税金额|金额)\s*[:：]?\s*[¥￥]?\s*([0-9]+(?:,[0-9]{3})*(?:\.[0-9]{1,2})?)/.exec(rawText);
    if (amtMatch !== null) {
      amountExclTax = parseMoney(amtMatch[1]);
    }
    const taxMatch: RegExpExecArray | null =
      /税额\s*[:：]?\s*[¥￥]?\s*([0-9]+(?:,[0-9]{3})*(?:\.[0-9]{1,2})?)/.exec(rawText);
    if (taxMatch !== null) {
      taxAmount = parseMoney(taxMatch[1]);
    }
  }

  const totalMatch: RegExpExecArray | null =
    /价税合计[^\r\n0-9]*?(?:（小写）|\(小写\)|小写)?\s*[¥￥]?\s*([0-9]+(?:,[0-9]{3})*(?:\.[0-9]{1,2})?)/.exec(
      rawText
    );
  if (totalMatch !== null) {
    totalAmount = parseMoney(totalMatch[1]);
  } else {
    const smallMatch: RegExpExecArray | null =
      /(?:（小写）|\(小写\))\s*[¥￥]?\s*([0-9]+(?:,[0-9]{3})*(?:\.[0-9]{1,2})?)/.exec(rawText);
    if (smallMatch !== null) {
      totalAmount = parseMoney(smallMatch[1]);
    }
  }

  const reviewReasons: string[] = [];
  let confidence: number = 0.98;

  if (invoiceNumber.length === 0) {
    reviewReasons.push('缺少发票号码');
    confidence -= 0.14;
  }
  if (issueDate.length === 0) {
    reviewReasons.push('缺少开票日期');
    confidence -= 0.1;
  }
  if (sellerName.length === 0) {
    reviewReasons.push('缺少销售方名称');
    confidence -= 0.12;
  }
  if (sellerTaxId.length === 0) {
    reviewReasons.push('缺少销售方税号');
    confidence -= 0.12;
  }
  if (totalAmount <= 0) {
    reviewReasons.push('缺少价税合计金额');
    confidence -= 0.16;
  }
  if (
    (amountExclTax > 0 || taxAmount > 0 || totalAmount > 0) &&
    Math.abs(amountExclTax + taxAmount - totalAmount) > 0.02
  ) {
    reviewReasons.push('价税合计勾稽校验不一致');
    confidence -= 0.25;
  }

  if (confidence < 0.1) {
    confidence = 0.1;
  }
  confidence = Math.round(confidence * 100) / 100;

  const needsReview: boolean = reviewReasons.length > 0 || confidence < 0.8;
  invoiceIdSeq++;
  const uniqueId: string = invoiceNumber.length > 0
    ? 'inv_' + invoiceNumber
    : 'inv_' + invoiceIdSeq.toString() + '_' + fnv1aHash(sourceUri + '|' + fileName + '|' + rawText);

  return {
    id: uniqueId,
    sourceType: sourceType,
    fileName: fileName,
    sourceUri: sourceUri,
    sellerName: sellerName,
    sellerTaxId: sellerTaxId,
    invoiceNumber: invoiceNumber,
    issueDate: issueDate,
    amountExclTax: roundMoney(amountExclTax),
    taxAmount: roundMoney(taxAmount),
    totalAmount: roundMoney(totalAmount),
    confidence: confidence,
    needsReview: needsReview,
    reviewReasons: reviewReasons,
    selected: false,
    rawLines: lines ? lines.slice() : []
  };
}

export function summarizeInvoices(items: InvoiceRecord[]): InvoiceSummary {
  let selectedCount: number = 0;
  let needsReviewCount: number = 0;
  let totalAmount: number = 0;
  let totalTax: number = 0;

  for (let i = 0; i < items.length; i++) {
    const item: InvoiceRecord = items[i];
    if (item.selected) {
      selectedCount++;
    }
    if (item.needsReview) {
      needsReviewCount++;
    }
    totalAmount += item.totalAmount;
    totalTax += item.taxAmount;
  }

  return {
    count: items.length,
    selectedCount: selectedCount,
    needsReviewCount: needsReviewCount,
    totalAmount: roundMoney(totalAmount),
    totalTax: roundMoney(totalTax)
  };
}

export function deduplicateInvoices(items: InvoiceRecord[]): InvoiceRecord[] {
  const seenNumbers: Set<string> = new Set();
  const result: InvoiceRecord[] = [];
  for (let i = 0; i < items.length; i++) {
    const item: InvoiceRecord = items[i];
    const num: string = item.invoiceNumber.trim();
    if (num.length > 0) {
      if (seenNumbers.has(num)) {
        continue;
      }
      seenNumbers.add(num);
    }
    result.push(item);
  }
  return result;
}

function escapeCsvCell(raw: string): string {
  if (
    raw.includes(',') ||
    raw.includes('"') ||
    raw.includes('\n') ||
    raw.includes('\r')
  ) {
    return '"' + raw.replace(/"/g, '""') + '"';
  }
  return raw;
}

export function exportInvoicesToCsv(items: InvoiceRecord[]): string {
  const header: string[] = [
    '发票号码',
    '开票日期',
    '销售方名称',
    '销售方税号',
    '不含税金额',
    '税额',
    '价税合计',
    '需核对'
  ];
  const rows: string[] = [header.map((h: string) => escapeCsvCell(h)).join(',')];

  for (let i = 0; i < items.length; i++) {
    const item: InvoiceRecord = items[i];
    const cols: string[] = [
      item.invoiceNumber,
      item.issueDate,
      item.sellerName,
      item.sellerTaxId,
      item.amountExclTax.toFixed(2),
      item.taxAmount.toFixed(2),
      item.totalAmount.toFixed(2),
      item.needsReview ? '是' : '否'
    ];
    rows.push(cols.map((c: string) => escapeCsvCell(c)).join(','));
  }

  return '\uFEFF' + rows.join('\n');
}
