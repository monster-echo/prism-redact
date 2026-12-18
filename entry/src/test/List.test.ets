import piiDetectorTests from './PiiDetector.test';
import pdfSanitizerTests from './PdfSanitizer.test';
import exifStripperTests from './ExifStripper.test';
import invoiceParserTests from './InvoiceParser.test';
import entitlementTests from './EntitlementAndQuota.test';
import integrationFlowTests from './IntegrationFlows.test';

export default function testsuite() {
  piiDetectorTests();
  pdfSanitizerTests();
  exifStripperTests();
  invoiceParserTests();
  entitlementTests();
  integrationFlowTests();
}
