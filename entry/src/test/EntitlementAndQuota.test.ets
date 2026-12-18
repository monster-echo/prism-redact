import { describe, it, expect } from '@ohos/hypium';
import {
  availablePurchaseSkus,
  canExportInvoiceCsv,
  canRunInvoiceOcr,
  canRunPdfDestructiveRedaction,
  canUseAutoPiiBatch,
  FREE_INVOICE_DAILY_LIMIT,
  FREE_PDF_MONTHLY_LIMIT,
  QuotaCheckResult,
  QuotaState,
  resolveProTier,
  SkuId
} from '../main/ets/core/EntitlementModel';

export default function entitlementTests() {
  describe('EntitlementAndQuota', () => {
    it('resolvesTiersAndAntiBackstabUpgradePath', 0, () => {
      expect(resolveProTier([])).assertEqual('free');
      expect(resolveProTier(['redact_pro_lifetime'])).assertEqual('redact_pro');
      expect(resolveProTier(['workbench_pro_lifetime'])).assertEqual('workbench_pro');
      expect(resolveProTier(['redact_pro_lifetime', 'workbench_upgrade_addon'])).assertEqual('workbench_pro');

      const freeSkus: SkuId[] = availablePurchaseSkus('free');
      expect(freeSkus.includes('workbench_pro_lifetime')).assertTrue();
      expect(freeSkus.includes('redact_pro_lifetime')).assertTrue();

      const redactSkus: SkuId[] = availablePurchaseSkus('redact_pro');
      expect(redactSkus.length).assertEqual(1);
      expect(redactSkus[0]).assertEqual('workbench_upgrade_addon');

      const wbSkus: SkuId[] = availablePurchaseSkus('workbench_pro');
      expect(wbSkus.length).assertEqual(0);
    });

    it('enforcesMonthlyPdfQuotaWithRolloverAndProBypass', 0, () => {
      const dec18 = new Date(2026, 11, 18, 10, 0, 0);
      const jan01 = new Date(2027, 0, 1, 9, 0, 0);
      const quota: QuotaState = {
        monthKey: '2026-12',
        pdfRedactionsUsed: 2,
        dayKey: '2026-12-18',
        invoiceOcrUsed: 0
      };

      const ok1: QuotaCheckResult = canRunPdfDestructiveRedaction('free', quota, dec18);
      expect(ok1.allowed).assertTrue();
      expect(ok1.remaining).assertEqual(FREE_PDF_MONTHLY_LIMIT - 2);

      quota.pdfRedactionsUsed = 3;
      const blocked: QuotaCheckResult = canRunPdfDestructiveRedaction('free', quota, dec18);
      expect(blocked.allowed).assertFalse();
      expect(blocked.remaining).assertEqual(0);

      // Month rollover resets remaining to 3
      const rolled: QuotaCheckResult = canRunPdfDestructiveRedaction('free', quota, jan01);
      expect(rolled.allowed).assertTrue();
      expect(rolled.remaining).assertEqual(FREE_PDF_MONTHLY_LIMIT);

      // Redact Pro & Workbench Pro have unlimited PDF redactions
      expect(canRunPdfDestructiveRedaction('redact_pro', quota, dec18).allowed).assertTrue();
      expect(canRunPdfDestructiveRedaction('workbench_pro', quota, dec18).allowed).assertTrue();
    });

    it('enforcesDailyInvoiceOcrQuotaAndCapabilityGates', 0, () => {
      const day1 = new Date(2026, 11, 18, 10, 0, 0);
      const day2 = new Date(2026, 11, 19, 8, 0, 0);
      const quota: QuotaState = {
        monthKey: '2026-12',
        pdfRedactionsUsed: 0,
        dayKey: '2026-12-18',
        invoiceOcrUsed: 3
      };

      expect(canRunInvoiceOcr('free', quota, day1).allowed).assertFalse();
      expect(canRunInvoiceOcr('redact_pro', quota, day1).allowed).assertFalse();
      expect(canRunInvoiceOcr('free', quota, day2).allowed).assertTrue();
      expect(canRunInvoiceOcr('free', quota, day2).remaining).assertEqual(FREE_INVOICE_DAILY_LIMIT);
      expect(canRunInvoiceOcr('workbench_pro', quota, day1).allowed).assertTrue();

      expect(canExportInvoiceCsv('free')).assertFalse();
      expect(canExportInvoiceCsv('redact_pro')).assertFalse();
      expect(canExportInvoiceCsv('workbench_pro')).assertTrue();

      expect(canUseAutoPiiBatch('free')).assertFalse();
      expect(canUseAutoPiiBatch('redact_pro')).assertTrue();
      expect(canUseAutoPiiBatch('workbench_pro')).assertTrue();
    });
  });
}
