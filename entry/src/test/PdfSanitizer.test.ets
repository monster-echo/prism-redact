import { describe, it, expect } from '@ohos/hypium';
import {
  deletePageAt,
  estimateCompressedPdfSize,
  evaluatePenetrationCheck,
  PdfStripResult,
  PenetrationCheckResult,
  reorderPages,
  stripPdfBytesMetadata
} from '../main/ets/core/PdfSanitizer';

function strToBytes(text: string): Uint8Array {
  const arr = new Uint8Array(text.length);
  for (let i = 0; i < text.length; i++) {
    arr[i] = text.charCodeAt(i) & 0xff;
  }
  return arr;
}

function bytesToStr(bytes: Uint8Array): string {
  let out = '';
  for (let i = 0; i < bytes.length; i++) {
    out += String.fromCharCode(bytes[i]);
  }
  return out;
}

export default function pdfSanitizerTests() {
  describe('PdfSanitizer', () => {
    it('stripsUncompressedInfoAndXmpWhilePreservingByteLength', 0, () => {
      const samplePdf: string = [
        '%PDF-1.4\n',
        '1 0 obj\n<< /Type /Catalog /Pages 2 0 R /Metadata 4 0 R >>\nendobj\n',
        '3 0 obj\n<< /Author (Zhang San) /Creator (WPS Office) /Producer (macOS Quartz) /Title (Secret Contract) /CreationDate (D:20261218100000) /ModDate (D:20261218120000) >>\nendobj\n',
        '4 0 obj\n<< /Type /Metadata /Subtype /XML /Length 82 >>\nstream\n',
        '<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF>Zhang San</rdf:RDF></x:xmpmeta>\n',
        'endstream\nendobj\n%%EOF\n'
      ].join('');

      const rawBytes: Uint8Array = strToBytes(samplePdf);
      const result: PdfStripResult = stripPdfBytesMetadata(rawBytes);
      const strippedText: string = bytesToStr(result.bytes);

      expect(result.bytes.length).assertEqual(rawBytes.length);
      expect(strippedText.includes('Zhang San')).assertFalse();
      expect(strippedText.includes('WPS Office')).assertFalse();
      expect(strippedText.includes('macOS Quartz')).assertFalse();
      expect(strippedText.includes('Secret Contract')).assertFalse();
      expect(strippedText.includes('D:20261218100000')).assertFalse();
      expect(strippedText.includes('<x:xmpmeta')).assertFalse();

      expect(result.report.hadAuthor).assertTrue();
      expect(result.report.hadCreator).assertTrue();
      expect(result.report.hadProducer).assertTrue();
      expect(result.report.hadDates).assertTrue();
      expect(result.report.hadXmp).assertTrue();
      expect(result.report.hasCompressedStreams).assertFalse();
      expect(result.report.requiresPdfRebuild).assertFalse();
      expect(result.report.strippedFields.length >= 5).assertTrue();
    });

    it('flagsCompressedStreamsForNativePdfRebuild', 0, () => {
      const compressedPdf: string = '%PDF-1.7\n1 0 obj\n<< /Type /ObjStm /Filter /FlateDecode /Length 20 >>\nstream\nxxxx\nendstream\nendobj\n';
      const result: PdfStripResult = stripPdfBytesMetadata(strToBytes(compressedPdf));
      expect(result.report.hasCompressedStreams).assertTrue();
      expect(result.report.requiresPdfRebuild).assertTrue();
    });

    it('evaluatesPenetrationCheckZeroCharPassAndNonEmptyFail', 0, () => {
      const passRes: PenetrationCheckResult = evaluatePenetrationCheck(['', '  \n\t '], [1]);
      expect(passRes.passed).assertTrue();
      expect(passRes.regionCount).assertEqual(2);
      expect(passRes.extractedChars).assertEqual(0);
      expect(passRes.extractedBytes).assertEqual(0);
      expect(passRes.usedRasterFallbackPages.length).assertEqual(1);
      expect(passRes.usedRasterFallbackPages[0]).assertEqual(1);

      const failRes: PenetrationCheckResult = evaluatePenetrationCheck(['', '11010519491231002X'], []);
      expect(failRes.passed).assertFalse();
      expect(failRes.extractedChars).assertEqual(18);
      expect(failRes.extractedBytes >= 18).assertTrue();
    });

    it('reordersDeletesPagesAndEstimatesCompressedSize', 0, () => {
      const pages: string[] = ['p0', 'p1', 'p2', 'p3'];
      const moved: string[] = reorderPages(pages, 0, 2);
      expect(moved.join(',')).assertEqual('p1,p2,p0,p3');
      expect(pages.join(',')).assertEqual('p0,p1,p2,p3');

      const deleted: string[] = deletePageAt(pages, 1);
      expect(deleted.join(',')).assertEqual('p0,p2,p3');
      expect(pages.join(',')).assertEqual('p0,p1,p2,p3');

      const orig: number = 1000000;
      const hi: number = estimateCompressedPdfSize(orig, 'high_archive');
      const bal: number = estimateCompressedPdfSize(orig, 'balanced');
      const ext: number = estimateCompressedPdfSize(orig, 'extreme');
      expect(ext > 0 && ext < bal && bal < hi && hi <= orig).assertTrue();
    });

    it('regression_stripsRdfXmpInsideXpacketEvenWithoutXmpmetaWrapper', 0, () => {
      const rdfOnlyPdf: string = [
        '%PDF-1.4\n',
        '1 0 obj\n<< /Type /Metadata /Subtype /XML /Length 160 >>\nstream\n',
        '<?xpacket begin="" id="W5M0MpCehiHzreSzNTczkc9d"?>\n',
        '<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"><dc:creator>SecretUser</dc:creator></rdf:RDF>\n',
        '<?xpacket end="w"?>\n',
        'endstream\nendobj\n%%EOF\n'
      ].join('');
      const rawBytes: Uint8Array = strToBytes(rdfOnlyPdf);
      const res: PdfStripResult = stripPdfBytesMetadata(rawBytes);
      const outText: string = bytesToStr(res.bytes);
      expect(res.bytes.length).assertEqual(rawBytes.length);
      expect(outText.includes('SecretUser')).assertFalse();
      expect(outText.includes('<rdf:RDF')).assertFalse();
    });
  });
}
