import { describe, it, expect } from '@ohos/hypium';
import {
  deduplicateInvoices,
  exportInvoicesToCsv,
  InvoiceRecord,
  InvoiceSummary,
  parseInvoiceFromOcrText,
  summarizeInvoices
} from '../main/ets/core/InvoiceParser';

export default function invoiceParserTests() {
  describe('InvoiceParser', () => {
    it('parsesStandardChineseEInvoiceAndValidatesAmounts', 0, () => {
      const ocrText: string = [
        '电子发票（普通发票）',
        '发票号码：26322000000012345678',
        '开票日期：2026年12月18日',
        '销售方信息 名称：苏州终北科技有限公司',
        '统一社会信用代码/纳税人识别号：91320594MA1X2B3C4U',
        '合计 ¥1000.00 ¥60.00',
        '价税合计（大写）壹仟零陆拾元整 （小写）¥1060.00'
      ].join('\n');

      const rec: InvoiceRecord = parseInvoiceFromOcrText(ocrText, 'inv_001.pdf', 'pdf');
      expect(rec.invoiceNumber).assertEqual('26322000000012345678');
      expect(rec.issueDate).assertEqual('2026-12-18');
      expect(rec.sellerName).assertContain('苏州终北科技');
      expect(rec.sellerTaxId).assertEqual('91320594MA1X2B3C4U');
      expect(Math.abs(rec.amountExclTax - 1000.0) < 0.01).assertTrue();
      expect(Math.abs(rec.taxAmount - 60.0) < 0.01).assertTrue();
      expect(Math.abs(rec.totalAmount - 1060.0) < 0.01).assertTrue();
      expect(rec.needsReview).assertFalse();
    });

    it('flagsNeedsReviewWhenAmountsMismatchOrFieldsMissing', 0, () => {
      const badText: string = [
        '发票号码：88776655',
        '开票日期：2026-12-01',
        '合计 ¥500.00 ¥30.00',
        '价税合计（小写）¥580.00'
      ].join('\n');

      const rec: InvoiceRecord = parseInvoiceFromOcrText(badText, 'blur.jpg', 'image');
      expect(rec.needsReview).assertTrue();
      expect(rec.reviewReasons.length > 0).assertTrue();
    });

    it('summarizesDeduplicatesAndExportsBomRfc4180Csv', 0, () => {
      const a: InvoiceRecord = {
        id: '1',
        sourceType: 'pdf',
        fileName: 'a.pdf',
        sellerName: '杭州"测试",有限公司',
        sellerTaxId: '91320594MA1X2B3C4U',
        invoiceNumber: '26322000000011112222',
        issueDate: '2026-12-10',
        amountExclTax: 100,
        taxAmount: 6,
        totalAmount: 106,
        confidence: 0.95,
        needsReview: false,
        reviewReasons: [],
        selected: true,
        rawLines: []
      };
      const dup: InvoiceRecord = {
        id: '2',
        sourceType: 'image',
        fileName: 'a_dup.jpg',
        sellerName: '杭州"测试",有限公司',
        sellerTaxId: '91320594MA1X2B3C4U',
        invoiceNumber: '26322000000011112222',
        issueDate: '2026-12-10',
        amountExclTax: 100,
        taxAmount: 6,
        totalAmount: 106,
        confidence: 0.88,
        needsReview: false,
        reviewReasons: [],
        selected: true,
        rawLines: []
      };
      const b: InvoiceRecord = {
        id: '3',
        sourceType: 'image',
        fileName: 'b.jpg',
        sellerName: '上海云计算服务部',
        sellerTaxId: '91110000710923456T',
        invoiceNumber: '26322000000033334444',
        issueDate: '2026-12-11',
        amountExclTax: 200,
        taxAmount: 12,
        totalAmount: 212,
        confidence: 0.72,
        needsReview: true,
        reviewReasons: ['低置信度'],
        selected: false,
        rawLines: []
      };

      const deduped: InvoiceRecord[] = deduplicateInvoices([a, dup, b]);
      expect(deduped.length).assertEqual(2);

      const summary: InvoiceSummary = summarizeInvoices(deduped);
      expect(summary.count).assertEqual(2);
      expect(summary.selectedCount).assertEqual(1);
      expect(summary.needsReviewCount).assertEqual(1);
      expect(Math.abs(summary.totalAmount - 318) < 0.01).assertTrue();
      expect(Math.abs(summary.totalTax - 18) < 0.01).assertTrue();

      const csv: string = exportInvoicesToCsv(deduped);
      expect(csv.charCodeAt(0)).assertEqual(0xfeff);
      const lines: string[] = csv.slice(1).trim().split('\n');
      expect(lines.length).assertEqual(3);
      expect(lines[0].split(',').length).assertEqual(8);
      // RFC 4180 escaping: internal quotes doubled and field quoted
      expect(csv.includes('"杭州""测试"",有限公司"')).assertTrue();
    });

    it('regression_parsesCommaFormattedAmounts', 0, () => {
      const ocrText: string = [
        '电子发票（增值税专用发票）',
        '发票号码：26322000000099887766',
        '开票日期：2026年12月18日',
        '销售方信息 名称：苏州终北科技有限公司',
        '统一社会信用代码：91320594MA1X2B3C4U',
        '合计 ¥1,234.56 ¥74.07',
        '价税合计（大写）壹仟叁佰零捌元陆角叁分 （小写）¥1,308.63'
      ].join('\n');

      const rec: InvoiceRecord = parseInvoiceFromOcrText(ocrText, 'comma_amounts.pdf', 'pdf');
      expect(Math.abs(rec.amountExclTax - 1234.56) < 0.01).assertTrue();
      expect(Math.abs(rec.taxAmount - 74.07) < 0.01).assertTrue();
      expect(Math.abs(rec.totalAmount - 1308.63) < 0.01).assertTrue();
      expect(rec.needsReview).assertFalse();
    });

    it('regression_extractsSellerInsteadOfBuyerWhenBuyerAppearsFirst', 0, () => {
      const ocrText: string = [
        '电子发票（普通发票）',
        '发票号码：26322000000055667788',
        '开票日期：2026/12/18',
        '购买方信息 名称：我的报销公司 统一社会信用代码：91110000000000001X',
        '销售方信息 名称：阿里云计算有限公司 统一社会信用代码：91330106673959654P',
        '合计 ￥1000.00 ￥60.00',
        '价税合计（小写）￥1060.00'
      ].join('\n');

      const rec: InvoiceRecord = parseInvoiceFromOcrText(ocrText, 'buyer_first.pdf', 'pdf');
      expect(rec.sellerName).assertEqual('阿里云计算有限公司');
      expect(rec.sellerTaxId).assertEqual('91330106673959654P');
    });

    it('regression_missingInvoiceNumberProducesDistinctIdsForSameFilename', 0, () => {
      const rec1: InvoiceRecord = parseInvoiceFromOcrText('价税合计 ¥88.00', '拍照发票.jpg', 'image');
      const rec2: InvoiceRecord = parseInvoiceFromOcrText('价税合计 ¥99.00', '拍照发票.jpg', 'image');
      expect(rec1.id === rec2.id).assertFalse();
    });
  });
}
