export type SkuId = 'redact_pro_lifetime' | 'workbench_pro_lifetime' | 'workbench_upgrade_addon';

export type ProTier = 'free' | 'redact_pro' | 'workbench_pro';

export interface QuotaState {
  monthKey: string;
  pdfRedactionsUsed: number;
  dayKey: string;
  invoiceOcrUsed: number;
}

export interface QuotaCheckResult {
  allowed: boolean;
  remaining: number;
}

export const FREE_PDF_MONTHLY_LIMIT = 3;
export const FREE_INVOICE_DAILY_LIMIT = 3;

function pad2(n: number): string {
  return n < 10 ? '0' + n.toString() : n.toString();
}

export function formatMonthKey(now: Date): string {
  return now.getFullYear().toString() + '-' + pad2(now.getMonth() + 1);
}

export function formatDayKey(now: Date): string {
  return formatMonthKey(now) + '-' + pad2(now.getDate());
}

export function resolveProTier(ownedSkus: string[]): ProTier {
  if (
    ownedSkus.includes('workbench_pro_lifetime') ||
    ownedSkus.includes('workbench_upgrade_addon')
  ) {
    return 'workbench_pro';
  }
  if (ownedSkus.includes('redact_pro_lifetime')) {
    return 'redact_pro';
  }
  return 'free';
}

export function availablePurchaseSkus(tier: ProTier): SkuId[] {
  if (tier === 'free') {
    return ['workbench_pro_lifetime', 'redact_pro_lifetime'];
  }
  if (tier === 'redact_pro') {
    return ['workbench_upgrade_addon'];
  }
  return [];
}

export function canRunPdfDestructiveRedaction(
  tier: ProTier,
  quota: QuotaState,
  now: Date
): QuotaCheckResult {
  if (tier === 'redact_pro' || tier === 'workbench_pro') {
    return { allowed: true, remaining: Number.MAX_SAFE_INTEGER };
  }
  const currentMonth: string = formatMonthKey(now);
  const used: number = quota.monthKey === currentMonth ? Math.max(0, quota.pdfRedactionsUsed) : 0;
  const remaining: number = Math.max(0, FREE_PDF_MONTHLY_LIMIT - used);
  return {
    allowed: remaining > 0,
    remaining: remaining
  };
}

export function canRunInvoiceOcr(
  tier: ProTier,
  quota: QuotaState,
  now: Date
): QuotaCheckResult {
  if (tier === 'workbench_pro') {
    return { allowed: true, remaining: Number.MAX_SAFE_INTEGER };
  }
  const currentDay: string = formatDayKey(now);
  const used: number = quota.dayKey === currentDay ? Math.max(0, quota.invoiceOcrUsed) : 0;
  const remaining: number = Math.max(0, FREE_INVOICE_DAILY_LIMIT - used);
  return {
    allowed: remaining > 0,
    remaining: remaining
  };
}

export function canExportInvoiceCsv(tier: ProTier): boolean {
  return tier === 'workbench_pro';
}

export function canUseAutoPiiBatch(tier: ProTier): boolean {
  return tier === 'redact_pro' || tier === 'workbench_pro';
}
