import { describe, it, expect } from '@ohos/hypium';
import {
  detectPiiInOcrLines,
  detectPiiInText,
  isValidChineseIdCard,
  isValidLuhnBankCard,
  isValidUnifiedSocialCreditCode,
  PiiMatch,
  TextOcrLine
} from '../main/ets/core/PiiDetector';

export default function piiDetectorTests() {
  describe('PiiDetector', () => {
    it('validatesChineseIdCardChecksumAndBirthDate', 0, () => {
      // Valid IDs computed via GB 11643-1999
      expect(isValidChineseIdCard('11010519491231002X')).assertTrue();
      expect(isValidChineseIdCard('11010519491231002x')).assertTrue();
      expect(isValidChineseIdCard('310101200002290015')).assertTrue();

      // Tampered checksum
      expect(isValidChineseIdCard('310101200002290016')).assertFalse();
      expect(isValidChineseIdCard('110105194912310021')).assertFalse();

      // Invalid dates & lengths
      expect(isValidChineseIdCard('310101199902290014')).assertFalse();
      expect(isValidChineseIdCard('110105199902300029')).assertFalse();
      expect(isValidChineseIdCard('110105199013010011')).assertFalse();
      expect(isValidChineseIdCard('12345678901234567')).assertFalse();
    });

    it('validatesLuhnBankCardNumbers', 0, () => {
      expect(isValidLuhnBankCard('6222021001122337')).assertTrue();
      expect(isValidLuhnBankCard('6228 4800 1892 3456 786')).assertTrue();
      expect(isValidLuhnBankCard('6222021001122338')).assertFalse();
      expect(isValidLuhnBankCard('1234567890')).assertFalse();
    });

    it('validatesUnifiedSocialCreditCodes', 0, () => {
      expect(isValidUnifiedSocialCreditCode('91320594MA1X2B3C4U')).assertTrue();
      expect(isValidUnifiedSocialCreditCode('91110000710923456T')).assertTrue();
      // Bad checksum
      expect(isValidUnifiedSocialCreditCode('91320594MA1X2B3C4A')).assertFalse();
      // Forbidden character I/O/Z/S/V
      expect(isValidUnifiedSocialCreditCode('91320594IO1X2B3C4U')).assertFalse();
    });

    it('detectsAllPiiKindsAndRejectsFalse18DigitOrderIds', 0, () => {
      const sample: string = [
        '姓名：张三 身份证号 11010519491231002X',
        '手机号：138-1234-5678 邮箱：zhang.san@example.com',
        '收款卡号：6222021001122337',
        '社会信用代码：91320594MA1X2B3C4U',
        '车牌号：粤BD12345 京A88888',
        '订单流水：202612180000123456'
      ].join('\n');

      const matches: PiiMatch[] = detectPiiInText(sample);
      const kinds: string[] = matches.map((m: PiiMatch) => m.kind);

      expect(kinds.includes('id_card')).assertTrue();
      expect(kinds.includes('phone')).assertTrue();
      expect(kinds.includes('email')).assertTrue();
      expect(kinds.includes('bank_card')).assertTrue();
      expect(kinds.includes('credit_code')).assertTrue();
      expect(kinds.includes('license_plate')).assertTrue();

      const idMatches: PiiMatch[] = matches.filter((m: PiiMatch) => m.kind === 'id_card');
      expect(idMatches.length).assertEqual(1);
      expect(idMatches[0].maskedPreview.includes('*')).assertTrue();
    });

    it('mapsOcrLineSubstringBoxesAndMergesOverlaps', 0, () => {
      const lines: TextOcrLine[] = [
        {
          text: '证件: 11010519491231002X',
          left: 100,
          top: 200,
          width: 440,
          height: 40
        },
        {
          text: '电话 13812345678 / 13812345678',
          left: 100,
          top: 260,
          width: 560,
          height: 40
        }
      ];

      const matches: PiiMatch[] = detectPiiInOcrLines(lines);
      expect(matches.length >= 2).assertTrue();

      const idHit: PiiMatch | undefined = matches.find((m: PiiMatch) => m.kind === 'id_card');
      expect(idHit !== undefined).assertTrue();
      if (idHit) {
        // ID starts after "证件: " (4 chars out of 22), so box.left > 100 and width < 440
        expect(idHit.box.left > 100).assertTrue();
        expect(idHit.box.width < 440).assertTrue();
        expect(idHit.box.top).assertEqual(200);
        expect(idHit.box.height).assertEqual(40);
      }
    });

    it('regression_detectsBankCardBeforeDateAndDoesNotMergePhoneAcrossNewline', 0, () => {
      const cardBeforeDate: PiiMatch[] = detectPiiInText('卡号 6222021001122337 20261218');
      expect(cardBeforeDate.some((m: PiiMatch) => m.kind === 'bank_card')).assertTrue();

      const crossLine: PiiMatch[] = detectPiiInText('20261214\n13812345678');
      expect(crossLine.some((m: PiiMatch) => m.kind === 'bank_card')).assertFalse();
      expect(crossLine.some((m: PiiMatch) => m.kind === 'phone')).assertTrue();
    });
  });
}
