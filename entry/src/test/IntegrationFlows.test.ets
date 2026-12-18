import { describe, it, expect } from '@ohos/hypium';
import {
  IAuthBackend,
  IIapBackend,
  IImageBackend,
  ImageComposeOutput,
  ImageRedactWorkflowResult,
  InvoiceImportWorkflowResult,
  IPdfBackend,
  IStorageBackend,
  IVisionBackend,
  OrchestratorBackends,
  PdfEraseOutput,
  PdfSanitizeWorkflowResult,
  VaultOrchestrator
} from '../main/ets/core/VaultOrchestrator';
import { CompressionPreset, RedactRect } from '../main/ets/core/PdfSanitizer';
import { TextOcrLine } from '../main/ets/core/PiiDetector';
import { DEFAULT_WATERMARK_PRESETS, LaunchIntent, WatermarkPreset } from '../main/ets/core/VaultModels';
import { InvoiceRecord } from '../main/ets/core/InvoiceParser';

class MockPdfBackend implements IPdfBackend {
  mergeCalls: number = 0;
  lastUris: string[] = [];
  lastPageOrder: number[] = [];
  nextRegionTexts: string[] = ['', ''];
  nextFallbackPages: number[] = [1];
  failNextMerge: boolean = false;

  async mergeAndErase(
    docUris: string[],
    rects: RedactRect[],
    preset: CompressionPreset,
    pageOrder?: number[]
  ): Promise<PdfEraseOutput> {
    this.mergeCalls++;
    this.lastUris = docUris.slice();
    this.lastPageOrder = pageOrder ? pageOrder.slice() : [];
    if (this.failNextMerge) {
      this.failNextMerge = false;
      return {
        pdfBytes: new Uint8Array(0),
        pageCount: 0,
        regionTexts: [],
        usedRasterFallbackPages: [],
        outputUri: ''
      };
    }
    const raw = '%PDF-1.4\n<< /Author (Alice) /Producer (Tool) >>\n';
    const bytes = new Uint8Array(raw.length);
    for (let i = 0; i < raw.length; i++) {
      bytes[i] = raw.charCodeAt(i) & 0xff;
    }
    return {
      pdfBytes: bytes,
      pageCount: docUris.length + (rects.length >= 0 && preset.length >= 0 ? 0 : 0),
      regionTexts: this.nextRegionTexts.slice(),
      usedRasterFallbackPages: this.nextFallbackPages.slice(),
      outputUri: 'file:///sandbox/sanitized.pdf'
    };
  }
}

class MockVisionBackend implements IVisionBackend {
  ocrCalls: number = 0;
  linesByUri: Map<string, TextOcrLine[]> = new Map();

  async recognizeTextLines(sourceUri: string, _bytes?: Uint8Array): Promise<TextOcrLine[]> {
    this.ocrCalls++;
    const hit = this.linesByUri.get(sourceUri);
    if (hit) {
      return hit;
    }
    return [
      { text: '身份证 11010519491231002X', left: 20, top: 40, width: 300, height: 30 },
      { text: '电话 13812345678', left: 20, top: 90, width: 220, height: 30 }
    ];
  }
}

class MockImageBackend implements IImageBackend {
  composeCalls: number = 0;
  lastWatermark: WatermarkPreset | null = null;
  failNextCompose: boolean = false;

  async composeRedactedImage(
    sourceBytes: Uint8Array,
    _rects: RedactRect[],
    watermark: WatermarkPreset | null
  ): Promise<ImageComposeOutput> {
    this.composeCalls++;
    this.lastWatermark = watermark;
    if (this.failNextCompose) {
      this.failNextCompose = false;
      return {
        outputBytes: new Uint8Array(0),
        outputUri: ''
      };
    }
    return {
      outputBytes: sourceBytes,
      outputUri: 'file:///sandbox/redacted_img.jpg'
    };
  }
}

class MockIapBackend implements IIapBackend {
  queryCalls: number = 0;
  supported: boolean = true;
  owned: string[] = [];

  async isSupported(): Promise<boolean> {
    return this.supported;
  }

  async queryOwnedSkus(): Promise<string[]> {
    this.queryCalls++;
    return this.owned.slice();
  }

  async purchaseSku(skuId: string): Promise<string[]> {
    if (!this.owned.includes(skuId)) {
      this.owned.push(skuId);
    }
    return this.owned.slice();
  }
}

class MockAuthBackend implements IAuthBackend {
  shouldPass: boolean = true;

  async authenticate(): Promise<boolean> {
    return this.shouldPass;
  }
}

class MockStorageBackend implements IStorageBackend {
  boolMap: Map<string, boolean> = new Map();
  strMap: Map<string, string> = new Map();

  async getBoolean(key: string, defaultValue: boolean): Promise<boolean> {
    const val = this.boolMap.get(key);
    return val === undefined ? defaultValue : val;
  }

  async setBoolean(key: string, value: boolean): Promise<void> {
    this.boolMap.set(key, value);
  }

  async getString(key: string, defaultValue: string): Promise<string> {
    const val = this.strMap.get(key);
    return val === undefined ? defaultValue : val;
  }

  async setString(key: string, value: string): Promise<void> {
    this.strMap.set(key, value);
  }

  async clearAll(): Promise<void> {
    this.boolMap.clear();
    this.strMap.clear();
  }
}

interface TestHarness {
  orchestrator: VaultOrchestrator;
  pdf: MockPdfBackend;
  vision: MockVisionBackend;
  image: MockImageBackend;
  iap: MockIapBackend;
  auth: MockAuthBackend;
  storage: MockStorageBackend;
}

function buildTestHarness(): TestHarness {
  const pdf = new MockPdfBackend();
  const vision = new MockVisionBackend();
  const image = new MockImageBackend();
  const iap = new MockIapBackend();
  const auth = new MockAuthBackend();
  const storage = new MockStorageBackend();
  const backends: OrchestratorBackends = {
    pdf: pdf,
    vision: vision,
    image: image,
    iap: iap,
    auth: auth,
    storage: storage
  };
  const harness: TestHarness = {
    orchestrator: new VaultOrchestrator(backends),
    pdf: pdf,
    vision: vision,
    image: image,
    iap: iap,
    auth: auth,
    storage: storage
  };
  return harness;
}

function buildJpegWithExif(): Uint8Array {
  const payload = [0x45, 0x78, 0x69, 0x66, 0x00, 0x00, 0x47, 0x50, 0x53];
  const len = payload.length + 2;
  const arr: number[] = [
    0xff, 0xd8,
    0xff, 0xe1, (len >> 8) & 0xff, len & 0xff
  ];
  for (let i = 0; i < payload.length; i++) {
    arr.push(payload[i]);
  }
  const tail: number[] = [
    0xff, 0xc0, 0x00, 0x08, 8, 0, 1, 0, 1, 1,
    0xff, 0xda, 0x00, 0x06, 1, 1, 0, 0, 0x11, 0xff, 0xd9
  ];
  for (let i = 0; i < tail.length; i++) {
    arr.push(tail[i]);
  }
  return new Uint8Array(arr);
}

export default function integrationFlowTests() {
  describe('IntegrationFlows', () => {
    it('flow1_privacyGateBlocksCapabilitiesAndReplaysDeferredWantAfterAccept', 0, async () => {
      const h = buildTestHarness();
      const now = new Date(2026, 11, 18, 10, 0, 0);

      await h.orchestrator.init(now);
      expect(h.orchestrator.privacyChecked).assertTrue();
      expect(h.orchestrator.privacyAccepted).assertFalse();
      expect(h.iap.queryCalls).assertEqual(0);
      expect(h.vision.ocrCalls).assertEqual(0);

      const intent: LaunchIntent = {
        route: 'redact_editor',
        uri: 'file:///shared/idcard.jpg',
        mimeType: 'image/jpeg'
      };
      h.orchestrator.handleIncomingWant(intent);
      expect(h.orchestrator.pendingLaunchIntent !== null).assertTrue();

      h.orchestrator.declinePrivacy();
      expect(h.orchestrator.privacyAccepted).assertFalse();
      expect(h.iap.queryCalls).assertEqual(0);

      const replayed: LaunchIntent | null = await h.orchestrator.acceptPrivacy(now);
      expect(h.orchestrator.privacyAccepted).assertTrue();
      expect(replayed !== null).assertTrue();
      if (replayed) {
        expect(replayed.route).assertEqual('redact_editor');
        expect(replayed.uri).assertEqual('file:///shared/idcard.jpg');
      }
      expect(h.iap.queryCalls).assertEqual(1);
    });

    it('flow2_imageScanAutoPiiWatermarkAndExifStrip', 0, async () => {
      const h = buildTestHarness();
      const now = new Date(2026, 11, 18, 11, 0, 0);
      await h.storage.setBoolean('privacyAccepted', true);
      await h.orchestrator.init(now);

      const res: ImageRedactWorkflowResult = await h.orchestrator.redactAndArchiveImage(
        buildJpegWithExif(),
        'idcard.jpg',
        'file:///tmp/idcard.jpg',
        [{ pageIndex: 0, x: 10, y: 10, width: 50, height: 20 }],
        DEFAULT_WATERMARK_PRESETS[0],
        true,
        now
      );

      expect(res.allowed).assertTrue();
      expect(res.detectedPii.length >= 2).assertTrue();
      expect(res.exifStripped).assertTrue();
      expect(res.record !== null).assertTrue();
      expect(h.orchestrator.recentItems.length).assertEqual(1);
    });

    it('flow3_multiDocPdfMergePhysicalErasePenetrationCheckAndQuota', 0, async () => {
      const h = buildTestHarness();
      const now = new Date(2026, 11, 18, 12, 0, 0);
      await h.storage.setBoolean('privacyAccepted', true);
      await h.orchestrator.init(now);

      const rects: RedactRect[] = [
        { pageIndex: 0, x: 40, y: 120, width: 180, height: 24 },
        { pageIndex: 1, x: 50, y: 200, width: 200, height: 24 }
      ];

      for (let i = 0; i < 3; i++) {
        const res: PdfSanitizeWorkflowResult = await h.orchestrator.sanitizeAndExportPdf(
          ['file:///a.pdf', 'file:///b.pdf'],
          'merged_' + i.toString(),
          rects,
          'balanced',
          now
        );
        expect(res.allowed).assertTrue();
        expect(res.penetration !== null).assertTrue();
        if (res.penetration) {
          expect(res.penetration.passed).assertTrue();
          expect(res.penetration.extractedChars).assertEqual(0);
        }
        expect(res.metadataReport !== null).assertTrue();
        if (res.metadataReport) {
          expect(res.metadataReport.hadAuthor).assertTrue();
        }
      }

      // 4th free attempt in same month must be blocked
      const blocked: PdfSanitizeWorkflowResult = await h.orchestrator.sanitizeAndExportPdf(
        ['file:///a.pdf'],
        'merged_4',
        rects,
        'balanced',
        now
      );
      expect(blocked.allowed).assertFalse();
    });

    it('flow4_batchInvoiceOcrReviewEditDeduplicateAndCsvExportGate', 0, async () => {
      const h = buildTestHarness();
      const now = new Date(2026, 11, 18, 14, 0, 0);
      await h.storage.setBoolean('privacyAccepted', true);
      await h.orchestrator.init(now);

      h.vision.linesByUri.set('file:///inv1.pdf', [
        {
          text: '发票号码：26322000000011112222 开票日期：2026-12-10 名称：测试科技 91320594MA1X2B3C4U 合计 ¥100.00 ¥6.00 价税合计 ¥106.00',
          left: 0,
          top: 0,
          width: 400,
          height: 40
        }
      ]);
      h.vision.linesByUri.set('file:///inv2.jpg', [
        {
          text: '发票号码：26322000000033334444 开票日期：2026-12-11 名称：云服务商 91110000710923456T 合计 ¥200.00 ¥12.00 价税合计 ¥212.00',
          left: 0,
          top: 0,
          width: 400,
          height: 40
        }
      ]);

      const imp: InvoiceImportWorkflowResult = await h.orchestrator.importInvoicesFromOcr(
        [
          { fileName: 'inv1.pdf', sourceType: 'pdf', sourceUri: 'file:///inv1.pdf' },
          { fileName: 'inv2.jpg', sourceType: 'image', sourceUri: 'file:///inv2.jpg' }
        ],
        now
      );
      expect(imp.imported.length).assertEqual(2);
      expect(imp.blockedCount).assertEqual(0);

      // Edit first invoice manually
      const edited: InvoiceRecord = h.orchestrator.invoices[0];
      edited.selected = true;
      edited.totalAmount = 150;
      h.orchestrator.updateInvoiceRecord(edited);
      h.orchestrator.deduplicateCurrentInvoices();

      // Free tier cannot export CSV
      const freeExport = h.orchestrator.exportSelectedInvoicesCsv();
      expect(freeExport.allowed).assertFalse();

      // Upgrade to workbench_pro -> CSV export allowed with UTF-8 BOM
      await h.orchestrator.purchaseProSku('workbench_pro_lifetime');
      expect(h.orchestrator.proTier).assertEqual('workbench_pro');
      const proExport = h.orchestrator.exportSelectedInvoicesCsv();
      expect(proExport.allowed).assertTrue();
      expect(proExport.csvText.charCodeAt(0)).assertEqual(0xfeff);
    });

    it('flow5_biometricLockBackupRoundtripAndShredAllData', 0, async () => {
      const h = buildTestHarness();
      const now = new Date(2026, 11, 18, 16, 0, 0);
      await h.storage.setBoolean('privacyAccepted', true);
      await h.orchestrator.init(now);

      await h.orchestrator.setBiometricLockEnabled(true);
      h.orchestrator.lockApp();
      expect(h.orchestrator.isAppLocked).assertTrue();

      h.auth.shouldPass = false;
      expect(await h.orchestrator.unlockWithBiometrics()).assertFalse();
      expect(h.orchestrator.isAppLocked).assertTrue();

      h.auth.shouldPass = true;
      expect(await h.orchestrator.unlockWithBiometrics()).assertTrue();
      expect(h.orchestrator.isAppLocked).assertFalse();

      h.orchestrator.autoShredHours = 48;
      const backupJson: string = h.orchestrator.exportConfigBackup(now);
      h.orchestrator.autoShredHours = 1;
      h.orchestrator.importConfigBackup(backupJson);
      expect(h.orchestrator.autoShredHours).assertEqual(48);

      await h.orchestrator.shredAllVaultData();
      expect(h.orchestrator.recentItems.length).assertEqual(0);
      expect(h.orchestrator.invoices.length).assertEqual(0);
    });

    it('regression_imageComposeFailureFailsClosed', 0, async () => {
      const h = buildTestHarness();
      const now = new Date(2026, 11, 18, 17, 0, 0);
      await h.storage.setBoolean('privacyAccepted', true);
      await h.orchestrator.init(now);

      h.image.failNextCompose = true;
      const res: ImageRedactWorkflowResult = await h.orchestrator.redactAndArchiveImage(
        buildJpegWithExif(),
        'failed.jpg',
        'file:///tmp/failed.jpg',
        [{ pageIndex: 0, x: 10, y: 10, width: 40, height: 20 }],
        null,
        false,
        now
      );

      expect(res.allowed).assertFalse();
      expect(res.blockedReason).assertEqual('IMAGE_COMPOSE_FAILED');
      expect(res.outputBytes.length).assertEqual(0);
      expect(res.record).assertNull();
      expect(h.orchestrator.recentItems.length).assertEqual(0);
    });

    it('regression_pdfMergeFailureFailsClosedWithoutConsumingQuota', 0, async () => {
      const h = buildTestHarness();
      const now = new Date(2026, 11, 18, 17, 5, 0);
      await h.storage.setBoolean('privacyAccepted', true);
      await h.orchestrator.init(now);

      h.pdf.failNextMerge = true;
      const res: PdfSanitizeWorkflowResult = await h.orchestrator.sanitizeAndExportPdf(
        ['file:///broken.pdf'],
        'broken_doc',
        [{ pageIndex: 0, x: 10, y: 10, width: 80, height: 20 }],
        'balanced',
        now
      );

      expect(res.allowed).assertFalse();
      expect(res.blockedReason).assertEqual('PDF_SANITIZE_FAILED');
      expect(res.penetration).assertNull();
      expect(res.record).assertNull();
      expect(h.orchestrator.quota.pdfRedactionsUsed).assertEqual(0);
      expect(h.orchestrator.recentItems.length).assertEqual(0);
    });

    it('regression_pdfSanitizeForwardsPageOrder', 0, async () => {
      const h = buildTestHarness();
      const now = new Date(2026, 11, 18, 17, 10, 0);
      await h.storage.setBoolean('privacyAccepted', true);
      await h.orchestrator.init(now);

      const res: PdfSanitizeWorkflowResult = await h.orchestrator.sanitizeAndExportPdf(
        ['file:///a.pdf', 'file:///b.pdf'],
        'reordered_doc',
        [{ pageIndex: 0, x: 10, y: 10, width: 80, height: 20 }],
        'balanced',
        now,
        [1, 0]
      );

      expect(res.allowed).assertTrue();
      expect(h.pdf.lastPageOrder.join(',')).assertEqual('1,0');
    });

    it('regression_returningUserColdStartWantReplaysAfterInit', 0, async () => {
      const h = buildTestHarness();
      const now = new Date(2026, 11, 18, 17, 15, 0);
      await h.storage.setBoolean('privacyAccepted', true);

      const intent: LaunchIntent = {
        route: 'redact_editor',
        uri: 'file:///shared/cold.jpg',
        mimeType: 'image/jpeg'
      };
      // Cold-start Want arrives before init() finishes reading preferences
      h.orchestrator.handleIncomingWant(intent);
      await h.orchestrator.init(now);

      expect(h.orchestrator.pendingLaunchIntent).assertNull();
      expect(h.orchestrator.replayedLaunchIntent !== null).assertTrue();
      if (h.orchestrator.replayedLaunchIntent) {
        expect(h.orchestrator.replayedLaunchIntent.route).assertEqual('redact_editor');
        expect(h.orchestrator.replayedLaunchIntent.uri).assertEqual('file:///shared/cold.jpg');
      }
    });

    it('regression_refreshEntitlementsDoesNotLockWhenBiometricEnabled', 0, async () => {
      const h = buildTestHarness();
      const now = new Date(2026, 11, 18, 17, 20, 0);
      await h.storage.setBoolean('privacyAccepted', true);
      await h.storage.setBoolean('biometricLockEnabled', true);
      await h.orchestrator.init(now);

      expect(h.orchestrator.isAppLocked).assertTrue();
      h.auth.shouldPass = true;
      expect(await h.orchestrator.unlockWithBiometrics()).assertTrue();
      expect(h.orchestrator.isAppLocked).assertFalse();

      await h.orchestrator.refreshEntitlements(['workbench_pro_lifetime']);
      expect(h.orchestrator.proTier).assertEqual('workbench_pro');
      expect(h.orchestrator.isAppLocked).assertFalse();
    });
  });
}
