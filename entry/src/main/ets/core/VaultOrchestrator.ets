import { detectPiiInOcrLines, PiiMatch, TextOcrLine } from './PiiDetector';
import {
  CompressionPreset,
  evaluatePenetrationCheck,
  PdfMetadataReport,
  PenetrationCheckResult,
  RedactRect,
  stripPdfBytesMetadata
} from './PdfSanitizer';
import {
  deduplicateInvoices,
  exportInvoicesToCsv,
  InvoiceRecord,
  parseInvoiceFromOcrText
} from './InvoiceParser';
import {
  canExportInvoiceCsv,
  canRunInvoiceOcr,
  canRunPdfDestructiveRedaction,
  formatDayKey,
  formatMonthKey,
  ProTier,
  QuotaCheckResult,
  QuotaState,
  resolveProTier
} from './EntitlementModel';
import {
  DEFAULT_WATERMARK_PRESETS,
  LaunchIntent,
  LocalConfigBackup,
  parseLocalConfigBackup,
  RecentRedactItem,
  serializeLocalConfigBackup,
  WatermarkPreset
} from './VaultModels';
import { inspectImageMetadata, stripImageMetadata } from './ExifStripper';

export interface PdfEraseOutput {
  pdfBytes: Uint8Array;
  pageCount: number;
  regionTexts: string[];
  usedRasterFallbackPages: number[];
  outputUri: string;
}

export interface ImageComposeOutput {
  outputBytes: Uint8Array;
  outputUri: string;
}

export interface IPdfBackend {
  mergeAndErase(
    docUris: string[],
    rects: RedactRect[],
    preset: CompressionPreset,
    pageOrder?: number[]
  ): Promise<PdfEraseOutput>;
}

export interface IVisionBackend {
  recognizeTextLines(sourceUri: string, bytes?: Uint8Array): Promise<TextOcrLine[]>;
}

export interface IImageBackend {
  composeRedactedImage(
    sourceBytes: Uint8Array,
    rects: RedactRect[],
    watermark: WatermarkPreset | null
  ): Promise<ImageComposeOutput>;
}

export interface IIapBackend {
  isSupported(): Promise<boolean>;
  queryOwnedSkus(): Promise<string[]>;
  purchaseSku(skuId: string): Promise<string[]>;
}

export interface IAuthBackend {
  authenticate(): Promise<boolean>;
}

export interface IStorageBackend {
  getBoolean(key: string, defaultValue: boolean): Promise<boolean>;
  setBoolean(key: string, value: boolean): Promise<void>;
  getString(key: string, defaultValue: string): Promise<string>;
  setString(key: string, value: string): Promise<void>;
  clearAll(): Promise<void>;
}

export interface OrchestratorBackends {
  pdf: IPdfBackend;
  vision: IVisionBackend;
  image: IImageBackend;
  iap: IIapBackend;
  auth: IAuthBackend;
  storage: IStorageBackend;
}

export interface ImageRedactWorkflowResult {
  allowed: boolean;
  blockedReason: string;
  detectedPii: PiiMatch[];
  outputBytes: Uint8Array;
  exifStripped: boolean;
  record: RecentRedactItem | null;
}

export interface PdfSanitizeWorkflowResult {
  allowed: boolean;
  blockedReason: string;
  outputBytes: Uint8Array;
  metadataReport: PdfMetadataReport | null;
  penetration: PenetrationCheckResult | null;
  record: RecentRedactItem | null;
}

export interface InvoiceImportInput {
  fileName: string;
  sourceType: 'pdf' | 'image';
  sourceUri: string;
}

export interface InvoiceImportWorkflowResult {
  imported: InvoiceRecord[];
  blockedCount: number;
  blockedReason: string;
}

export interface CsvExportWorkflowResult {
  allowed: boolean;
  blockedReason: string;
  csvText: string;
}

const KEY_PRIVACY_ACCEPTED = 'privacyAccepted';
const KEY_OWNED_SKUS = 'ownedSkus';
const KEY_QUOTA_STATE = 'quotaState';
const KEY_RECENT_ITEMS = 'recentItems';
const KEY_INVOICES = 'invoices';
const KEY_WATERMARK_PRESETS = 'watermarkPresets';
const KEY_BIOMETRIC_LOCK = 'biometricLockEnabled';
const KEY_AUTO_SHRED_HOURS = 'autoShredHours';
const KEY_DEFAULT_STRIP_EXIF = 'defaultStripExif';

export class VaultOrchestrator {
  privacyAccepted: boolean = false;
  privacyChecked: boolean = false;
  pendingLaunchIntent: LaunchIntent | null = null;
  replayedLaunchIntent: LaunchIntent | null = null;
  iapSupported: boolean = false;
  proTier: ProTier = 'free';
  quota: QuotaState = {
    monthKey: '',
    pdfRedactionsUsed: 0,
    dayKey: '',
    invoiceOcrUsed: 0
  };
  recentItems: RecentRedactItem[] = [];
  invoices: InvoiceRecord[] = [];
  watermarkPresets: WatermarkPreset[] = [];
  biometricLockEnabled: boolean = false;
  isAppLocked: boolean = false;
  autoShredHours: number = 24;
  defaultStripExif: boolean = true;

  private backends: OrchestratorBackends;

  constructor(backends: OrchestratorBackends) {
    this.backends = backends;
  }

  private ensureQuotaRollover(now: Date): void {
    const monthKey: string = formatMonthKey(now);
    const dayKey: string = formatDayKey(now);
    if (this.quota.monthKey !== monthKey) {
      this.quota.monthKey = monthKey;
      this.quota.pdfRedactionsUsed = 0;
    }
    if (this.quota.dayKey !== dayKey) {
      this.quota.dayKey = dayKey;
      this.quota.invoiceOcrUsed = 0;
    }
  }

  private async persistQuota(): Promise<void> {
    await this.backends.storage.setString(KEY_QUOTA_STATE, JSON.stringify(this.quota));
  }

  private async persistRecentItems(): Promise<void> {
    await this.backends.storage.setString(KEY_RECENT_ITEMS, JSON.stringify(this.recentItems));
  }

  private async persistInvoices(): Promise<void> {
    await this.backends.storage.setString(KEY_INVOICES, JSON.stringify(this.invoices));
  }

  async refreshEntitlements(ownedSkus?: string[]): Promise<void> {
    if (ownedSkus !== undefined) {
      await this.backends.storage.setString(KEY_OWNED_SKUS, JSON.stringify(ownedSkus));
      this.proTier = resolveProTier(ownedSkus);
      return;
    }
    this.iapSupported = await this.backends.iap.isSupported();
    const ownedFromIap: string[] = await this.backends.iap.queryOwnedSkus();
    let mergedSkus: string[] = ownedFromIap.slice();
    const storedSkusRaw: string = await this.backends.storage.getString(KEY_OWNED_SKUS, '');
    if (storedSkusRaw.length > 0) {
      try {
        const storedList: string[] = JSON.parse(storedSkusRaw) as string[];
        if (Array.isArray(storedList)) {
          for (let i = 0; i < storedList.length; i++) {
            if (!mergedSkus.includes(storedList[i])) {
              mergedSkus.push(storedList[i]);
            }
          }
        }
      } catch (_err) {
        // Ignore malformed local cache
      }
    }
    this.proTier = resolveProTier(mergedSkus);
  }

  async init(now: Date): Promise<void> {
    try {
      this.privacyAccepted = await this.backends.storage.getBoolean(KEY_PRIVACY_ACCEPTED, false);
      this.biometricLockEnabled = await this.backends.storage.getBoolean(KEY_BIOMETRIC_LOCK, false);
      this.defaultStripExif = await this.backends.storage.getBoolean(KEY_DEFAULT_STRIP_EXIF, true);

      const shredStr: string = await this.backends.storage.getString(KEY_AUTO_SHRED_HOURS, '24');
      const parsedShred: number = parseInt(shredStr, 10);
      this.autoShredHours = isNaN(parsedShred) ? 24 : parsedShred;

      const presetsRaw: string = await this.backends.storage.getString(KEY_WATERMARK_PRESETS, '');
      if (presetsRaw.length > 0) {
        try {
          const parsedPresets: WatermarkPreset[] = JSON.parse(presetsRaw) as WatermarkPreset[];
          this.watermarkPresets = Array.isArray(parsedPresets) && parsedPresets.length > 0
            ? parsedPresets
            : DEFAULT_WATERMARK_PRESETS.slice();
        } catch (_err) {
          this.watermarkPresets = DEFAULT_WATERMARK_PRESETS.slice();
        }
      } else {
        this.watermarkPresets = DEFAULT_WATERMARK_PRESETS.slice();
      }

      const quotaRaw: string = await this.backends.storage.getString(KEY_QUOTA_STATE, '');
      if (quotaRaw.length > 0) {
        try {
          const parsedQuota: QuotaState = JSON.parse(quotaRaw) as QuotaState;
          if (parsedQuota && typeof parsedQuota.monthKey === 'string') {
            this.quota = parsedQuota;
          }
        } catch (_err) {
          // Keep default quota state
        }
      }
      this.ensureQuotaRollover(now);

      const recentRaw: string = await this.backends.storage.getString(KEY_RECENT_ITEMS, '');
      if (recentRaw.length > 0) {
        try {
          const parsedRecent: RecentRedactItem[] = JSON.parse(recentRaw) as RecentRedactItem[];
          if (Array.isArray(parsedRecent)) {
            this.recentItems = parsedRecent;
          }
        } catch (_err) {
          this.recentItems = [];
        }
      }

      const invRaw: string = await this.backends.storage.getString(KEY_INVOICES, '');
      if (invRaw.length > 0) {
        try {
          const parsedInv: InvoiceRecord[] = JSON.parse(invRaw) as InvoiceRecord[];
          if (Array.isArray(parsedInv)) {
            this.invoices = parsedInv;
          }
        } catch (_err) {
          this.invoices = [];
        }
      }

      if (this.privacyAccepted) {
        await this.refreshEntitlements();
        if (this.biometricLockEnabled) {
          this.isAppLocked = true;
        }
        if (this.pendingLaunchIntent !== null) {
          this.replayedLaunchIntent = this.pendingLaunchIntent;
          this.pendingLaunchIntent = null;
        }
      }
    } finally {
      this.privacyChecked = true;
    }
  }

  handleIncomingWant(intent: LaunchIntent): void {
    if (!this.privacyAccepted) {
      this.pendingLaunchIntent = intent;
      return;
    }
    this.replayedLaunchIntent = intent;
  }

  declinePrivacy(): void {
    this.privacyAccepted = false;
  }

  async acceptPrivacy(now: Date): Promise<LaunchIntent | null> {
    this.privacyAccepted = true;
    await this.backends.storage.setBoolean(KEY_PRIVACY_ACCEPTED, true);
    this.ensureQuotaRollover(now);
    await this.refreshEntitlements();
    const pending: LaunchIntent | null = this.pendingLaunchIntent;
    this.pendingLaunchIntent = null;
    this.replayedLaunchIntent = pending;
    return pending;
  }

  async redactAndArchiveImage(
    imageBytes: Uint8Array,
    fileName: string,
    sourceUri: string,
    manualRects: RedactRect[],
    watermark: WatermarkPreset | null,
    applyAutoPii: boolean,
    now: Date
  ): Promise<ImageRedactWorkflowResult> {
    if (!this.privacyAccepted) {
      return {
        allowed: false,
        blockedReason: 'PRIVACY_NOT_ACCEPTED',
        detectedPii: [],
        outputBytes: new Uint8Array(0),
        exifStripped: false,
        record: null
      };
    }

    let detectedPii: PiiMatch[] = [];
    const allRects: RedactRect[] = manualRects.slice();
    if (applyAutoPii) {
      const lines: TextOcrLine[] = await this.backends.vision.recognizeTextLines(sourceUri, imageBytes);
      detectedPii = detectPiiInOcrLines(lines);
      for (let i = 0; i < detectedPii.length; i++) {
        const hit: PiiMatch = detectedPii[i];
        allRects.push({
          pageIndex: 0,
          x: hit.box.left,
          y: hit.box.top,
          width: hit.box.width,
          height: hit.box.height
        });
      }
    }

    const composed: ImageComposeOutput = await this.backends.image.composeRedactedImage(
      imageBytes,
      allRects,
      watermark
    );

    if (composed.outputUri.length === 0 || composed.outputBytes.length === 0) {
      return {
        allowed: false,
        blockedReason: 'IMAGE_COMPOSE_FAILED',
        detectedPii: detectedPii,
        outputBytes: new Uint8Array(0),
        exifStripped: false,
        record: null
      };
    }

    let finalBytes: Uint8Array = composed.outputBytes;
    let exifStripped: boolean = false;
    if (this.defaultStripExif) {
      finalBytes = stripImageMetadata(composed.outputBytes);
      exifStripped = !inspectImageMetadata(finalBytes).hasExif;
    }

    const record: RecentRedactItem = {
      id: 'rec_img_' + now.getTime().toString() + '_' + this.recentItems.length.toString(),
      title: fileName,
      sourceType: 'image',
      createdAt: now.getTime(),
      exifStripped: exifStripped,
      redactedCount: allRects.length,
      outputUri: composed.outputUri
    };

    this.recentItems.unshift(record);
    await this.persistRecentItems();

    return {
      allowed: true,
      blockedReason: '',
      detectedPii: detectedPii,
      outputBytes: finalBytes,
      exifStripped: exifStripped,
      record: record
    };
  }

  async sanitizeAndExportPdf(
    docUris: string[],
    title: string,
    rects: RedactRect[],
    preset: CompressionPreset,
    now: Date,
    pageOrder?: number[]
  ): Promise<PdfSanitizeWorkflowResult> {
    if (!this.privacyAccepted) {
      return {
        allowed: false,
        blockedReason: 'PRIVACY_NOT_ACCEPTED',
        outputBytes: new Uint8Array(0),
        metadataReport: null,
        penetration: null,
        record: null
      };
    }

    this.ensureQuotaRollover(now);
    const check: QuotaCheckResult = canRunPdfDestructiveRedaction(this.proTier, this.quota, now);
    if (!check.allowed) {
      return {
        allowed: false,
        blockedReason: 'PDF_QUOTA_EXCEEDED',
        outputBytes: new Uint8Array(0),
        metadataReport: null,
        penetration: null,
        record: null
      };
    }

    const erased: PdfEraseOutput = await this.backends.pdf.mergeAndErase(
      docUris,
      rects,
      preset,
      pageOrder
    );
    if (erased.pdfBytes.length === 0 || erased.pageCount === 0 || erased.outputUri.length === 0) {
      return {
        allowed: false,
        blockedReason: 'PDF_SANITIZE_FAILED',
        outputBytes: new Uint8Array(0),
        metadataReport: null,
        penetration: null,
        record: null
      };
    }
    const stripped = stripPdfBytesMetadata(erased.pdfBytes);
    const penetration: PenetrationCheckResult = evaluatePenetrationCheck(
      erased.regionTexts,
      erased.usedRasterFallbackPages
    );

    this.quota.pdfRedactionsUsed += 1;
    await this.persistQuota();

    const record: RecentRedactItem = {
      id: 'rec_pdf_' + now.getTime().toString() + '_' + this.recentItems.length.toString(),
      title: title,
      sourceType: 'pdf',
      createdAt: now.getTime(),
      exifStripped: true,
      redactedCount: rects.length,
      outputUri: erased.outputUri
    };
    this.recentItems.unshift(record);
    await this.persistRecentItems();

    return {
      allowed: true,
      blockedReason: '',
      outputBytes: stripped.bytes,
      metadataReport: stripped.report,
      penetration: penetration,
      record: record
    };
  }

  async importInvoicesFromOcr(
    inputs: InvoiceImportInput[],
    now: Date
  ): Promise<InvoiceImportWorkflowResult> {
    if (!this.privacyAccepted) {
      return {
        imported: [],
        blockedCount: inputs.length,
        blockedReason: 'PRIVACY_NOT_ACCEPTED'
      };
    }

    this.ensureQuotaRollover(now);
    const imported: InvoiceRecord[] = [];
    let blockedCount: number = 0;
    let blockedReason: string = '';

    for (let i = 0; i < inputs.length; i++) {
      const check: QuotaCheckResult = canRunInvoiceOcr(this.proTier, this.quota, now);
      if (!check.allowed) {
        blockedCount++;
        blockedReason = 'INVOICE_QUOTA_EXCEEDED';
        continue;
      }
      const item: InvoiceImportInput = inputs[i];
      const lines: TextOcrLine[] = await this.backends.vision.recognizeTextLines(item.sourceUri);
      const rawText: string = lines.map((l: TextOcrLine) => l.text).join('\n');
      const rec: InvoiceRecord = parseInvoiceFromOcrText(
        rawText,
        item.fileName,
        item.sourceType,
        lines,
        item.sourceUri
      );
      imported.push(rec);
      this.invoices.push(rec);
      this.quota.invoiceOcrUsed += 1;
    }

    await this.persistQuota();
    await this.persistInvoices();

    return {
      imported: imported,
      blockedCount: blockedCount,
      blockedReason: blockedReason
    };
  }

  updateInvoiceRecord(updated: InvoiceRecord): void {
    for (let i = 0; i < this.invoices.length; i++) {
      if (this.invoices[i].id === updated.id) {
        this.invoices[i] = updated;
        return;
      }
    }
    this.invoices.push(updated);
  }

  deduplicateCurrentInvoices(): void {
    this.invoices = deduplicateInvoices(this.invoices);
  }

  exportSelectedInvoicesCsv(): CsvExportWorkflowResult {
    if (!canExportInvoiceCsv(this.proTier)) {
      return {
        allowed: false,
        blockedReason: 'PRO_WORKBENCH_REQUIRED',
        csvText: ''
      };
    }
    const selected: InvoiceRecord[] = this.invoices.filter((inv: InvoiceRecord) => inv.selected);
    const target: InvoiceRecord[] = selected.length > 0 ? selected : this.invoices;
    return {
      allowed: true,
      blockedReason: '',
      csvText: exportInvoicesToCsv(target)
    };
  }

  async purchaseProSku(skuId: string): Promise<ProTier> {
    const owned: string[] = await this.backends.iap.purchaseSku(skuId);
    this.proTier = resolveProTier(owned);
    await this.backends.storage.setString(KEY_OWNED_SKUS, JSON.stringify(owned));
    return this.proTier;
  }

  async setBiometricLockEnabled(enabled: boolean): Promise<void> {
    this.biometricLockEnabled = enabled;
    if (!enabled) {
      this.isAppLocked = false;
    }
    await this.backends.storage.setBoolean(KEY_BIOMETRIC_LOCK, enabled);
  }

  lockApp(): void {
    this.isAppLocked = true;
  }

  async unlockWithBiometrics(): Promise<boolean> {
    const ok: boolean = await this.backends.auth.authenticate();
    if (ok) {
      this.isAppLocked = false;
    }
    return ok;
  }

  exportConfigBackup(now: Date): string {
    const backup: LocalConfigBackup = {
      version: 1,
      exportedAt: now.getTime(),
      watermarkPresets: this.watermarkPresets.slice(),
      autoShredHours: this.autoShredHours,
      defaultStripExif: this.defaultStripExif,
      biometricLockEnabled: this.biometricLockEnabled
    };
    return serializeLocalConfigBackup(backup);
  }

  importConfigBackup(jsonText: string): void {
    const parsed: LocalConfigBackup = parseLocalConfigBackup(jsonText);
    this.watermarkPresets = parsed.watermarkPresets.slice();
    this.autoShredHours = parsed.autoShredHours;
    this.defaultStripExif = parsed.defaultStripExif;
    this.biometricLockEnabled = parsed.biometricLockEnabled;
  }

  async shredAllVaultData(): Promise<void> {
    this.recentItems = [];
    this.invoices = [];
    this.quota = {
      monthKey: this.quota.monthKey,
      pdfRedactionsUsed: 0,
      dayKey: this.quota.dayKey,
      invoiceOcrUsed: 0
    };
    await this.backends.storage.clearAll();
    if (this.privacyAccepted) {
      await this.backends.storage.setBoolean(KEY_PRIVACY_ACCEPTED, true);
    }
  }
}
