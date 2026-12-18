import { common, Want } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { window } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants, PrivacyKeys, RouteNames } from '../common/Constants';
import { StatusBarChrome, Theme } from '../common/Theme';
import {
  ActiveModalState,
  ConfirmModalConfig,
  InputModalConfig,
  PdfExportRouteParams,
  ProGateConfig,
  RedactEditorRouteParams
} from '../common/Types';
import {
  availablePurchaseSkus,
  canExportInvoiceCsv,
  canRunInvoiceOcr,
  canRunPdfDestructiveRedaction,
  canUseAutoPiiBatch,
  ProTier,
  QuotaCheckResult,
  QuotaState,
  SkuId
} from '../core/EntitlementModel';
import {
  InvoiceRecord,
  InvoiceSummary,
  summarizeInvoices
} from '../core/InvoiceParser';
import { CompressionPreset, RedactRect } from '../core/PdfSanitizer';
import { BoundingBox, detectPiiInOcrLines, PiiMatch, TextOcrLine } from '../core/PiiDetector';
import { LaunchIntent, MaskMode, RecentRedactItem, WatermarkPreset } from '../core/VaultModels';
import {
  CsvExportWorkflowResult,
  ImageRedactWorkflowResult,
  InvoiceImportInput,
  InvoiceImportWorkflowResult,
  IStorageBackend,
  PdfSanitizeWorkflowResult,
  VaultOrchestrator
} from '../core/VaultOrchestrator';
import { AuthAndShareService, UserAuthBackend } from './AuthAndShareService';
import { IapOrchestratorBackend, IapProductDisplay, IapPurchaseResult, IapService } from './IapService';
import { CropRegion, ImageRedactBackend, ImageRedactService, LoadedImageData } from './ImageRedactService';
import { MultiPdfSummary, PdfDocumentSummary, PdfKitBackend, PdfKitService } from './PdfKitService';
import { VisionOcrBackend, VisionOcrService } from './VisionOcrService';

const TAG: string = 'VaultStore';

class PreferencesStorageBackend implements IStorageBackend {
  private getContextFn: () => common.Context | null;
  private prefs: preferences.Preferences | null = null;

  constructor(getContextFn: () => common.Context | null) {
    this.getContextFn = getContextFn;
  }

  private async ensurePrefs(): Promise<preferences.Preferences | null> {
    if (this.prefs) {
      return this.prefs;
    }
    const ctx: common.Context | null = this.getContextFn();
    if (!ctx) {
      return null;
    }
    try {
      this.prefs = await preferences.getPreferences(ctx, AppConstants.PREFS_NAME);
      return this.prefs;
    } catch (_e) {
      return null;
    }
  }

  async getBoolean(key: string, defaultValue: boolean): Promise<boolean> {
    const p: preferences.Preferences | null = await this.ensurePrefs();
    if (!p) {
      return defaultValue;
    }
    try {
      return (await p.get(key, defaultValue)) as boolean;
    } catch (_e) {
      return defaultValue;
    }
  }

  async setBoolean(key: string, value: boolean): Promise<void> {
    const p: preferences.Preferences | null = await this.ensurePrefs();
    if (!p) {
      return;
    }
    await p.put(key, value);
    await p.flush();
  }

  async getString(key: string, defaultValue: string): Promise<string> {
    const p: preferences.Preferences | null = await this.ensurePrefs();
    if (!p) {
      return defaultValue;
    }
    try {
      return (await p.get(key, defaultValue)) as string;
    } catch (_e) {
      return defaultValue;
    }
  }

  async setString(key: string, value: string): Promise<void> {
    const p: preferences.Preferences | null = await this.ensurePrefs();
    if (!p) {
      return;
    }
    await p.put(key, value);
    await p.flush();
  }

  async clearAll(): Promise<void> {
    const p: preferences.Preferences | null = await this.ensurePrefs();
    if (!p) {
      return;
    }
    await p.clear();
    await p.flush();
  }
}

@ObservedV2
export class VaultStore {
  private static instance: VaultStore | null = null;

  static getInstance(): VaultStore {
    if (!VaultStore.instance) {
      VaultStore.instance = new VaultStore();
    }
    return VaultStore.instance;
  }

  static get(): VaultStore {
    return VaultStore.getInstance();
  }

  @Trace privacyAccepted: boolean = false;
  @Trace privacyChecked: boolean = false;
  @Trace activeTab: number = 0;
  @Trace navStack: NavPathStack = new NavPathStack();
  @Trace isDarkMode: boolean = false;
  @Trace topSafeVp: number = 0;
  @Trace bottomSafeVp: number = 0;
  @Trace windowWidthVp: number = 360;
  @Trace windowHeightVp: number = 780;
  @Trace iapSupported: boolean = false;
  @Trace proTier: ProTier = 'free';
  @Trace quota: QuotaState = {
    monthKey: '',
    pdfRedactionsUsed: 0,
    dayKey: '',
    invoiceOcrUsed: 0
  };
  @Trace recentItems: RecentRedactItem[] = [];
  @Trace invoices: InvoiceRecord[] = [];
  @Trace watermarkPresets: WatermarkPreset[] = [];
  @Trace biometricLockEnabled: boolean = false;
  @Trace isAppLocked: boolean = false;
  @Trace autoShredHours: number = AppConstants.DEFAULT_AUTO_SHRED_HOURS;
  @Trace defaultStripExif: boolean = true;
  @Trace activeModal: ActiveModalState = { kind: 'none' };
  @Trace toastMessage: string = '';
  @Trace currentRoute: string = '';

  @Trace appVersion: string = AppConstants.APP_VERSION;
  @Trace products: IapProductDisplay[] = IapService.defaultCatalog();
  @Trace isBusy: boolean = false;
  @Trace pendingLaunchIntent: LaunchIntent | null = null;
  @Trace lastPdfExportResult: PdfSanitizeWorkflowResult | null = null;
  @Trace lastImageRedactResult: ImageRedactWorkflowResult | null = null;
  @Trace sandboxCacheBytes: number = 0;
  @Trace cleanupLogs: string[] = [];
  @Trace pdfKitReady: boolean = false;
  @Trace visionReady: boolean = false;
  @Trace userAuthReady: boolean = false;

  private context: common.UIAbilityContext | null = null;
  private mainWindow: window.Window | null = null;
  private toastTimer: number = -1;
  private initStarted: boolean = false;
  private storageBackend: PreferencesStorageBackend;
  private pdfBackend: PdfKitBackend;
  private visionBackend: VisionOcrBackend;
  private imageBackend: ImageRedactBackend;
  private iapBackend: IapOrchestratorBackend;
  private authBackend: UserAuthBackend;
  private orchestrator: VaultOrchestrator;

  private constructor() {
    this.storageBackend = new PreferencesStorageBackend((): common.Context | null => this.context);
    this.pdfBackend = new PdfKitBackend((): common.Context | null => this.context);
    this.visionBackend = new VisionOcrBackend(
      (): common.Context | null => this.context,
      (): boolean => this.privacyAccepted
    );
    this.imageBackend = new ImageRedactBackend((): common.Context | null => this.context);
    this.iapBackend = new IapOrchestratorBackend(
      (): common.UIAbilityContext | null => this.context,
      (): boolean => this.privacyAccepted
    );
    this.authBackend = new UserAuthBackend((): common.UIAbilityContext | null => this.context);

    this.orchestrator = new VaultOrchestrator({
      pdf: this.pdfBackend,
      vision: this.visionBackend,
      image: this.imageBackend,
      iap: this.iapBackend,
      auth: this.authBackend,
      storage: this.storageBackend
    });
  }

  private syncFromOrchestrator(): void {
    this.privacyAccepted = this.orchestrator.privacyAccepted;
    this.privacyChecked = this.orchestrator.privacyChecked;
    this.pendingLaunchIntent = this.orchestrator.pendingLaunchIntent;
    this.iapSupported = this.orchestrator.iapSupported;
    this.proTier = this.orchestrator.proTier;
    this.quota = {
      monthKey: this.orchestrator.quota.monthKey,
      pdfRedactionsUsed: this.orchestrator.quota.pdfRedactionsUsed,
      dayKey: this.orchestrator.quota.dayKey,
      invoiceOcrUsed: this.orchestrator.quota.invoiceOcrUsed
    };
    this.recentItems = this.orchestrator.recentItems.slice(0, AppConstants.MAX_RECENT_ITEMS);
    this.invoices = this.orchestrator.invoices.slice();
    this.watermarkPresets = this.orchestrator.watermarkPresets.slice();
    this.biometricLockEnabled = this.orchestrator.biometricLockEnabled;
    this.isAppLocked = this.orchestrator.isAppLocked;
    this.autoShredHours = this.orchestrator.autoShredHours;
    this.defaultStripExif = this.orchestrator.defaultStripExif;
  }

  private tierBadgeLabel(): string {
    if (this.proTier === 'workbench_pro') return '全能版 Pro';
    if (this.proTier === 'redact_pro') return '隐私版 Pro';
    return '纯离线';
  }

  private publishWidgetSummary(): void {
    if (!this.context || !this.privacyAccepted) {
      return;
    }
    AuthAndShareService.publishFormSummary(
      this.context,
      this.recentItems.length,
      this.invoices.length,
      this.tierBadgeLabel()
    );
  }

  private async postConsentSetup(): Promise<void> {
    if (!this.context || !this.privacyAccepted) {
      return;
    }
    this.appVersion = AuthAndShareService.getAppVersionName();
    this.pdfKitReady = PdfKitService.isPdfKitAvailable();
    this.visionReady = VisionOcrService.isTextRecognitionAvailable();
    this.userAuthReady = AuthAndShareService.isUserAuthSupported();

    const purged: number = AuthAndShareService.purgeExpiredVaultFiles(this.context, this.autoShredHours);
    if (purged > 0) {
      this.appendCleanupLog(`自动清理过期缓存 ${purged} 个`);
    }
    this.sandboxCacheBytes = AuthAndShareService.computeSandboxVaultBytes(this.context);

    if (this.iapSupported) {
      this.products = await IapService.queryProducts(this.context);
    }
    this.publishWidgetSummary();

    const replayed: LaunchIntent | null = this.orchestrator.replayedLaunchIntent;
    if (replayed) {
      this.orchestrator.replayedLaunchIntent = null;
      await this.executeLaunchIntent(replayed);
    }
  }

  async init(context: common.UIAbilityContext): Promise<void> {
    this.context = context;
    if (this.initStarted) {
      return;
    }
    this.initStarted = true;
    try {
      await this.orchestrator.init(new Date());
      this.syncFromOrchestrator();
      if (this.privacyAccepted) {
        await this.postConsentSetup();
      }
    } catch (e) {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'init error: %{public}s',
        e instanceof Error ? e.message : 'unknown');
    } finally {
      this.privacyChecked = true;
    }
  }

  async acceptPrivacy(): Promise<void> {
    try {
      const replayed: LaunchIntent | null = await this.orchestrator.acceptPrivacy(new Date());
      this.syncFromOrchestrator();
      await this.postConsentSetup();
      if (replayed) {
        this.orchestrator.replayedLaunchIntent = null;
        await this.executeLaunchIntent(replayed);
      }
    } catch (e) {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'acceptPrivacy error: %{public}s',
        e instanceof Error ? e.message : 'unknown');
      this.privacyAccepted = true;
    }
  }

  declinePrivacy(): void {
    this.orchestrator.declinePrivacy();
    this.privacyAccepted = false;
    if (this.context) {
      this.context.terminateSelf().catch((): void => {});
    }
  }

  setMainWindow(win: window.Window | null): void {
    this.mainWindow = win;
    this.syncStatusBar();
  }

  updateWindowLayout(
    widthVp: number,
    heightVp: number,
    topSafeVp: number,
    bottomSafeVp: number
  ): void {
    this.windowWidthVp = widthVp > 0 ? widthVp : 360;
    this.windowHeightVp = heightVp > 0 ? heightVp : 780;
    this.topSafeVp = Math.max(0, topSafeVp);
    this.bottomSafeVp = Math.max(0, bottomSafeVp);
  }

  updateDarkMode(isDark: boolean): void {
    if (this.isDarkMode !== isDark) {
      this.isDarkMode = isDark;
      this.syncStatusBar();
    }
  }

  syncStatusBar(windowStage?: window.WindowStage): void {
    if (!this.context) {
      return;
    }
    const isDarkSurface: boolean = this.isDarkMode;
    try {
      const chrome: StatusBarChrome = Theme.resolveStatusBarChrome(this.context, isDarkSurface);
      const applyToWin = (win: window.Window): void => {
        win.setWindowSystemBarProperties({
          statusBarColor: chrome.statusBarColor,
          statusBarContentColor: chrome.statusBarContentColor,
          navigationBarColor: chrome.navigationBarColor,
          navigationBarContentColor: chrome.navigationBarContentColor
        }).catch((): void => {});
      };
      if (this.mainWindow) {
        applyToWin(this.mainWindow);
      } else if (windowStage) {
        windowStage.getMainWindow().then((win: window.Window): void => {
          this.mainWindow = win;
          applyToWin(win);
        }).catch((): void => {});
      }
    } catch (_e) {
      // Ignore if context resources not yet ready
    }
  }

  onAppForeground(): void {
    if (this.privacyAccepted && this.context) {
      this.sandboxCacheBytes = AuthAndShareService.computeSandboxVaultBytes(this.context);
    }
  }

  onAppBackground(): void {
    if (this.privacyAccepted && this.biometricLockEnabled) {
      this.orchestrator.lockApp();
      this.isAppLocked = true;
    }
  }

  // ---- Navigation & Tabs ----
  switchTab(index: number): void {
    this.activeTab = index === 1 ? 1 : 0;
  }

  pushPage(name: string, param?: Object): void {
    this.currentRoute = name;
    this.navStack.pushPathByName(name, param ?? null);
    this.syncStatusBar();
  }

  popPage(): void {
    this.navStack.pop();
    this.onNavStackChanged();
  }

  replacePage(name: string, param?: Object): void {
    if (this.navStack.size() > 0) {
      this.navStack.pop();
    }
    this.pushPage(name, param);
  }

  onNavStackChanged(): void {
    const names: Array<string> = this.navStack.getAllPathName();
    this.currentRoute = names.length > 0 ? names[names.length - 1] : '';
    this.syncStatusBar();
  }

  isOnLegalRoute(): boolean {
    return (
      this.currentRoute === RouteNames.LEGAL_PRIVACY ||
      this.currentRoute === RouteNames.LEGAL_TERMS ||
      this.currentRoute === RouteNames.LEGAL_PERMISSIONS
    );
  }

  // ---- Unified Modals & Toast ----
  openConfirmModal(config: ConfirmModalConfig): void {
    this.activeModal = { kind: 'confirm', confirm: config };
  }

  openInputModal(config: InputModalConfig): void {
    this.activeModal = { kind: 'input', input: config };
  }

  openProGateModal(config: ProGateConfig): void {
    this.activeModal = { kind: 'pro_gate', proGate: config };
  }

  closeModal(): void {
    this.activeModal = { kind: 'none' };
  }

  showToast(msg: string, durationMs: number = 2200): void {
    if (this.toastTimer >= 0) {
      clearTimeout(this.toastTimer);
      this.toastTimer = -1;
    }
    this.toastMessage = msg;
    if (msg.length > 0) {
      this.toastTimer = setTimeout((): void => {
        this.toastMessage = '';
        this.toastTimer = -1;
      }, durationMs);
    }
  }

  // ---- External Want & Widget Shortcut Intake ----
  handleIncomingWant(want: Want): void {
    if (!want) {
      return;
    }
    const shortcut: string =
      want.parameters && typeof want.parameters['shortcut'] === 'string'
        ? (want.parameters['shortcut'] as string)
        : '';
    const uri: string = want.uri || '';
    const mimeType: string = want.type || '';

    let intent: LaunchIntent | null = null;
    if (shortcut.length > 0) {
      intent = { route: shortcut, uri: uri, mimeType: mimeType };
    } else if (uri.length > 0) {
      const lower: string = uri.toLowerCase();
      const isPdf: boolean = mimeType.includes('pdf') || lower.endsWith('.pdf');
      intent = {
        route: RouteNames.REDACT_EDITOR,
        uri: uri,
        mimeType: isPdf ? 'application/pdf' : 'image/*'
      };
    }

    if (!intent) {
      return;
    }
    this.orchestrator.handleIncomingWant(intent);
    this.pendingLaunchIntent = this.orchestrator.pendingLaunchIntent;
    if (this.privacyAccepted && this.orchestrator.replayedLaunchIntent) {
      const toRun: LaunchIntent = this.orchestrator.replayedLaunchIntent;
      this.orchestrator.replayedLaunchIntent = null;
      this.executeLaunchIntent(toRun).catch((): void => {});
    }
  }

  private async executeLaunchIntent(intent: LaunchIntent): Promise<void> {
    if (!this.privacyAccepted) {
      return;
    }
    if (intent.route === 'redact_image') {
      this.activeTab = 0;
      if (intent.uri.length > 0) {
        const params: RedactEditorRouteParams = {
          mode: 'image',
          sourceUris: [intent.uri],
          title: this.fileNameFromUri(intent.uri, '图片脱敏')
        };
        this.pushPage(RouteNames.REDACT_EDITOR, params);
      } else {
        await this.pickAndOpenImageEditor();
      }
      return;
    }
    if (intent.route === 'redact_pdf') {
      this.activeTab = 0;
      if (intent.uri.length > 0) {
        const params: RedactEditorRouteParams = {
          mode: 'pdf',
          sourceUris: [intent.uri],
          title: this.fileNameFromUri(intent.uri, 'PDF 物理脱敏')
        };
        this.pushPage(RouteNames.REDACT_EDITOR, params);
      } else {
        await this.pickAndOpenPdfEditor();
      }
      return;
    }
    if (intent.route === 'scan_invoice') {
      this.activeTab = 1;
      await this.pickAndImportInvoices('image');
      return;
    }
    if (intent.route === RouteNames.REDACT_EDITOR && intent.uri.length > 0) {
      const isPdf: boolean =
        intent.mimeType.includes('pdf') || intent.uri.toLowerCase().endsWith('.pdf');
      const params: RedactEditorRouteParams = {
        mode: isPdf ? 'pdf' : 'image',
        sourceUris: [intent.uri],
        title: this.fileNameFromUri(intent.uri, isPdf ? '外部 PDF' : '外部图片')
      };
      this.pushPage(RouteNames.REDACT_EDITOR, params);
    }
  }

  private fileNameFromUri(uri: string, fallback: string): string {
    if (!uri) return fallback;
    let decoded: string = uri;
    try {
      decoded = decodeURIComponent(uri);
    } catch (_e) {
      decoded = uri;
    }
    const qIdx: number = decoded.indexOf('?');
    if (qIdx >= 0) decoded = decoded.substring(0, qIdx);
    const slashIdx: number = decoded.lastIndexOf('/');
    const name: string = slashIdx >= 0 ? decoded.substring(slashIdx + 1) : decoded;
    return name.length > 0 ? name : fallback;
  }

  // ---- Image Scanning & Redaction ----
  async pickAndOpenImageEditor(): Promise<void> {
    if (!this.privacyAccepted) return;
    const uris: string[] = await AuthAndShareService.pickImages(1);
    if (uris.length === 0) return;
    const params: RedactEditorRouteParams = {
      mode: 'image',
      sourceUris: uris,
      title: this.fileNameFromUri(uris[0], '证件与截图脱敏')
    };
    this.pushPage(RouteNames.REDACT_EDITOR, params);
  }

  async captureAndOpenImageEditor(): Promise<void> {
    if (!this.privacyAccepted || !this.context) return;
    const uri: string = await AuthAndShareService.capturePhoto(this.context);
    if (!uri) {
      this.showToast('未拍摄照片或未授予相机权限');
      return;
    }
    const params: RedactEditorRouteParams = {
      mode: 'image',
      sourceUris: [uri],
      title: '拍照扫描件'
    };
    this.pushPage(RouteNames.REDACT_EDITOR, params);
  }

  async loadImageBytes(uri: string): Promise<LoadedImageData> {
    return await ImageRedactService.loadImageData(uri);
  }

  async detectImagePii(sourceUri: string, bytes?: Uint8Array): Promise<PiiMatch[]> {
    if (!this.privacyAccepted) return [];
    const lines: TextOcrLine[] = await VisionOcrService.recognizeTextLines(
      this.context,
      sourceUri,
      bytes,
      this.privacyAccepted
    );
    return detectPiiInOcrLines(lines);
  }

  async detectImageFaces(sourceUri: string, bytes?: Uint8Array): Promise<BoundingBox[]> {
    if (!this.privacyAccepted) return [];
    return await VisionOcrService.detectFaces(
      this.context,
      sourceUri,
      bytes,
      this.privacyAccepted
    );
  }

  async cropImage(bytes: Uint8Array, region: CropRegion): Promise<Uint8Array> {
    return await ImageRedactService.cropImageBytes(bytes, region);
  }

  async startImageRedaction(
    imageBytes: Uint8Array,
    fileName: string,
    sourceUri: string,
    rects: RedactRect[],
    watermark: WatermarkPreset | null,
    applyAutoPii: boolean,
    maskMode: MaskMode = 'solid',
    qualityPercent: number = 90
  ): Promise<ImageRedactWorkflowResult> {
    this.isBusy = true;
    try {
      this.imageBackend.configure(maskMode, qualityPercent, this.defaultStripExif);
      const res: ImageRedactWorkflowResult = await this.orchestrator.redactAndArchiveImage(
        imageBytes,
        fileName,
        sourceUri,
        rects,
        watermark,
        applyAutoPii,
        new Date()
      );
      this.lastImageRedactResult = res;
      this.syncFromOrchestrator();
      if (this.context) {
        this.sandboxCacheBytes = AuthAndShareService.computeSandboxVaultBytes(this.context);
      }
      this.publishWidgetSummary();
      return res;
    } finally {
      this.isBusy = false;
    }
  }

  async shareFile(
    uri: string,
    title: string,
    kind: 'image' | 'pdf' | 'csv' | 'json'
  ): Promise<boolean> {
    if (!this.context || !uri) return false;
    return await AuthAndShareService.shareFile(this.context, uri, title, kind);
  }

  // ---- PDF Sanitization & Export ----
  async pickAndOpenPdfEditor(): Promise<void> {
    if (!this.privacyAccepted || !this.context) return;
    const uris: string[] = await AuthAndShareService.pickPdfDocuments(this.context, 9);
    if (uris.length === 0) return;
    const params: RedactEditorRouteParams = {
      mode: 'pdf',
      sourceUris: uris,
      title: this.fileNameFromUri(uris[0], 'PDF 物理脱敏')
    };
    this.pushPage(RouteNames.REDACT_EDITOR, params);
  }

  async pickAdditionalPdfUris(): Promise<string[]> {
    if (!this.privacyAccepted || !this.context) return [];
    return await AuthAndShareService.pickPdfDocuments(this.context, 9);
  }

  async getPdfSummary(docUri: string): Promise<PdfDocumentSummary> {
    if (!this.context) {
      return { pageCount: 0, widthPt: 595, heightPt: 842, title: '' };
    }
    return await PdfKitService.loadPdfSummary(this.context, docUri);
  }

  async getMultiPdfInfo(docUris: string[]): Promise<MultiPdfSummary> {
    if (!this.context) {
      return { totalPages: 0, pageCounts: [], totalBytes: 0, title: '' };
    }
    return await PdfKitService.loadMultiPdfPageCounts(this.context, docUris);
  }

  async renderPdfPage(docUri: string, pageIndex: number): Promise<image.PixelMap | null> {
    if (!this.context) return null;
    return await PdfKitService.renderPagePreview(this.context, docUri, pageIndex);
  }

  async renderMultiPdfPage(
    docUris: string[],
    globalPageIndex: number,
    cachedCounts?: number[]
  ): Promise<image.PixelMap | null> {
    if (!this.context) return null;
    return await PdfKitService.renderMultiPdfPage(this.context, docUris, globalPageIndex, cachedCounts);
  }

  async searchPdfKeyword(docUri: string, keyword: string): Promise<RedactRect[]> {
    if (!this.context) return [];
    return await PdfKitService.searchKeywordInPdf(this.context, docUri, keyword);
  }

  async searchMultiPdfKeyword(
    docUris: string[],
    keyword: string,
    cachedCounts?: number[]
  ): Promise<RedactRect[]> {
    if (!this.context) return [];
    return await PdfKitService.searchKeywordInMultiPdf(this.context, docUris, keyword, cachedCounts);
  }

  openPdfExportPage(params: PdfExportRouteParams): void {
    this.pushPage(RouteNames.PDF_EXPORT, params);
  }

  async startPdfRedaction(
    docUris: string[],
    title: string,
    rects: RedactRect[],
    preset: CompressionPreset,
    pageOrder?: number[]
  ): Promise<PdfSanitizeWorkflowResult> {
    this.isBusy = true;
    try {
      const res: PdfSanitizeWorkflowResult = await this.orchestrator.sanitizeAndExportPdf(
        docUris,
        title,
        rects,
        preset,
        new Date(),
        pageOrder
      );
      this.lastPdfExportResult = res;
      this.syncFromOrchestrator();
      if (this.context) {
        this.sandboxCacheBytes = AuthAndShareService.computeSandboxVaultBytes(this.context);
      }
      this.publishWidgetSummary();
      if (!res.allowed && res.blockedReason === 'PDF_QUOTA_EXCEEDED') {
        this.openProGateModal({
          title: '本月免费 PDF 真脱敏额度已用完',
          reason: `免费版每月包含 ${AppConstants.FREE_PDF_MONTHLY_LIMIT} 次 PDF 底层物理真脱敏。解锁个人版或全能版即可永久无限次离线处理。`,
          featureKey: 'pdf_redaction',
          ctaLabel: '查看解锁方案',
          onUpgrade: (): void => {
            this.closeModal();
            this.pushPage(RouteNames.PRO_PAYWALL);
          }
        });
      }
      return res;
    } finally {
      this.isBusy = false;
    }
  }

  async savePdfToPickedFile(fileName: string, bytes: Uint8Array): Promise<string> {
    if (!this.context || bytes.length === 0) return '';
    const safeName: string = fileName.toLowerCase().endsWith('.pdf') ? fileName : `${fileName}.pdf`;
    return await AuthAndShareService.saveBytesToPickedDocument(this.context, safeName, bytes);
  }

  async copyTextToClipboard(text: string): Promise<boolean> {
    return await AuthAndShareService.copyPlainText(text);
  }

  async verifyPasteboardEmpty(): Promise<boolean> {
    const cur: string = await AuthAndShareService.readPasteboardPlainText();
    return cur.trim().length === 0;
  }

  // ---- Invoice Vault ----
  getInvoiceSummary(): InvoiceSummary {
    return summarizeInvoices(this.invoices);
  }

  async importInvoices(inputs: InvoiceImportInput[]): Promise<InvoiceImportWorkflowResult> {
    this.isBusy = true;
    try {
      const res: InvoiceImportWorkflowResult = await this.orchestrator.importInvoicesFromOcr(
        inputs,
        new Date()
      );
      this.syncFromOrchestrator();
      this.publishWidgetSummary();
      if (res.blockedCount > 0 && res.blockedReason === 'INVOICE_QUOTA_EXCEEDED') {
        this.openProGateModal({
          title: '今日免费发票识别额度已用完',
          reason: `免费版每日支持 ${AppConstants.FREE_INVOICE_DAILY_LIMIT} 张电子发票离线 OCR 识别。解锁全能工作台版即可无限识别与批量导出 CSV。`,
          featureKey: 'invoice_ocr',
          ctaLabel: '查看解锁方案',
          onUpgrade: (): void => {
            this.closeModal();
            this.pushPage(RouteNames.PRO_PAYWALL);
          }
        });
      }
      return res;
    } finally {
      this.isBusy = false;
    }
  }

  async pickAndImportInvoices(sourceType: 'image' | 'pdf'): Promise<InvoiceImportWorkflowResult> {
    if (!this.privacyAccepted || !this.context) {
      return { imported: [], blockedCount: 0, blockedReason: 'PRIVACY_NOT_ACCEPTED' };
    }
    const uris: string[] = sourceType === 'pdf'
      ? await AuthAndShareService.pickPdfDocuments(this.context, 9)
      : await AuthAndShareService.pickImages(9);
    if (uris.length === 0) {
      return { imported: [], blockedCount: 0, blockedReason: '' };
    }

    if (sourceType === 'pdf') {
      return await this.importPdfInvoicesInternal(uris);
    }

    const inputs: InvoiceImportInput[] = uris.map((u: string, idx: number): InvoiceImportInput => ({
      fileName: this.fileNameFromUri(u, `invoice_${idx + 1}.jpg`),
      sourceType: 'image',
      sourceUri: u
    }));
    return await this.importInvoices(inputs);
  }

  private async importPdfInvoicesInternal(pdfUris: string[]): Promise<InvoiceImportWorkflowResult> {
    if (!this.context) {
      return { imported: [], blockedCount: 0, blockedReason: '' };
    }
    const now: Date = new Date();
    const quotaCheck: QuotaCheckResult = canRunInvoiceOcr(this.proTier, this.orchestrator.quota, now);
    if (!quotaCheck.allowed) {
      this.openProGateModal({
        title: '今日免费发票识别额度已用完',
        reason: `免费版每日支持 ${AppConstants.FREE_INVOICE_DAILY_LIMIT} 张电子发票离线 OCR 识别。解锁全能工作台版即可无限识别与批量导出 CSV。`,
        featureKey: 'invoice_ocr',
        ctaLabel: '查看解锁方案',
        onUpgrade: (): void => {
          this.closeModal();
          this.pushPage(RouteNames.PRO_PAYWALL);
        }
      });
      return {
        imported: [],
        blockedCount: pdfUris.length,
        blockedReason: 'INVOICE_QUOTA_EXCEEDED'
      };
    }

    const inputs: InvoiceImportInput[] = [];
    const tempCachePaths: string[] = [];
    try {
      const allowedBudget: number =
        this.proTier === 'workbench_pro' ? pdfUris.length : quotaCheck.remaining;
      for (let i = 0; i < pdfUris.length; i++) {
        const pdfUri: string = pdfUris[i];
        const name: string = this.fileNameFromUri(pdfUri, `invoice_${i + 1}.pdf`);
        if (i >= allowedBudget) {
          inputs.push({ fileName: name, sourceType: 'pdf', sourceUri: pdfUri });
          continue;
        }
        const extractedLines: TextOcrLine[] = await PdfKitService.extractAllPdfOcrLines(
          this.context,
          pdfUri,
          this.privacyAccepted
        );
        if (extractedLines.length > 0) {
          this.visionBackend.setPreExtractedLines(pdfUri, extractedLines);
          inputs.push({ fileName: name, sourceType: 'pdf', sourceUri: pdfUri });
          continue;
        }
        // Scanned PDF fallback: render page 0 to cacheDir, run OCR, and clean up temp file
        const pm: image.PixelMap | null = await PdfKitService.renderPagePreview(this.context, pdfUri, 0);
        if (pm) {
          const packer: image.ImagePacker = image.createImagePacker();
          const tmpPath: string = `${this.context.cacheDir}/inv_scan_${Date.now()}_${i}.jpg`;
          tempCachePaths.push(tmpPath);
          try {
            const jpg: ArrayBuffer = await packer.packToData(pm, { format: 'image/jpeg', quality: 92 });
            const bytes: Uint8Array = new Uint8Array(jpg);
            const tmpFile: fs.File = fs.openSync(
              tmpPath,
              fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC
            );
            try {
              fs.writeSync(tmpFile.fd, bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength));
            } finally {
              fs.closeSync(tmpFile.fd);
            }
            const tmpUri: string = fileUri.getUriFromPath(tmpPath);
            const ocrLines: TextOcrLine[] = await VisionOcrService.recognizeTextLines(
              this.context,
              tmpUri,
              bytes,
              this.privacyAccepted
            );
            this.visionBackend.setPreExtractedLines(pdfUri, ocrLines);
          } finally {
            packer.release().catch((): void => {});
            pm.release().catch((): void => {});
          }
        } else {
          this.visionBackend.setPreExtractedLines(pdfUri, []);
        }
        inputs.push({ fileName: name, sourceType: 'pdf', sourceUri: pdfUri });
      }
      return await this.importInvoices(inputs);
    } finally {
      this.visionBackend.clearPreExtractedLines();
      for (let i = 0; i < tempCachePaths.length; i++) {
        try {
          if (fs.accessSync(tempCachePaths[i])) {
            fs.unlinkSync(tempCachePaths[i]);
          }
        } catch (_e) {}
      }
    }
  }

  async captureAndImportInvoice(): Promise<InvoiceImportWorkflowResult> {
    if (!this.privacyAccepted || !this.context) {
      return { imported: [], blockedCount: 0, blockedReason: 'PRIVACY_NOT_ACCEPTED' };
    }
    const uri: string = await AuthAndShareService.capturePhoto(this.context);
    if (!uri) {
      this.showToast('未拍摄发票或未授予相机权限');
      return { imported: [], blockedCount: 0, blockedReason: '' };
    }
    return await this.importInvoices([
      { fileName: `拍照发票_${Date.now()}.jpg`, sourceType: 'image', sourceUri: uri }
    ]);
  }

  async updateInvoice(updated: InvoiceRecord): Promise<void> {
    const existing: InvoiceRecord | undefined = this.orchestrator.invoices.find(
      (inv: InvoiceRecord): boolean => inv.id === updated.id
    );
    const merged: InvoiceRecord = {
      id: updated.id,
      sourceType: updated.sourceType,
      fileName: updated.fileName,
      sourceUri: updated.sourceUri || (existing ? existing.sourceUri : ''),
      sellerName: updated.sellerName,
      sellerTaxId: updated.sellerTaxId,
      invoiceNumber: updated.invoiceNumber,
      issueDate: updated.issueDate,
      amountExclTax: updated.amountExclTax,
      taxAmount: updated.taxAmount,
      totalAmount: updated.totalAmount,
      confidence: updated.confidence,
      needsReview: updated.needsReview,
      reviewReasons: updated.reviewReasons,
      selected: updated.selected,
      rawLines: updated.rawLines
    };
    this.orchestrator.updateInvoiceRecord(merged);
    await this.storageBackend.setString(PrivacyKeys.INVOICES, JSON.stringify(this.orchestrator.invoices));
    this.syncFromOrchestrator();
    this.publishWidgetSummary();
  }

  toggleInvoiceSelected(id: string): void {
    const next: InvoiceRecord[] = this.orchestrator.invoices.map((inv: InvoiceRecord): InvoiceRecord => {
      if (inv.id === id) {
        return {
          id: inv.id,
          sourceType: inv.sourceType,
          fileName: inv.fileName,
          sourceUri: inv.sourceUri,
          sellerName: inv.sellerName,
          sellerTaxId: inv.sellerTaxId,
          invoiceNumber: inv.invoiceNumber,
          issueDate: inv.issueDate,
          amountExclTax: inv.amountExclTax,
          taxAmount: inv.taxAmount,
          totalAmount: inv.totalAmount,
          confidence: inv.confidence,
          needsReview: inv.needsReview,
          reviewReasons: inv.reviewReasons,
          selected: !inv.selected,
          rawLines: inv.rawLines
        };
      }
      return inv;
    });
    this.orchestrator.invoices = next;
    this.invoices = next;
  }

  selectAllInvoices(selected: boolean): void {
    const next: InvoiceRecord[] = this.orchestrator.invoices.map((inv: InvoiceRecord): InvoiceRecord => ({
      id: inv.id,
      sourceType: inv.sourceType,
      fileName: inv.fileName,
      sourceUri: inv.sourceUri,
      sellerName: inv.sellerName,
      sellerTaxId: inv.sellerTaxId,
      invoiceNumber: inv.invoiceNumber,
      issueDate: inv.issueDate,
      amountExclTax: inv.amountExclTax,
      taxAmount: inv.taxAmount,
      totalAmount: inv.totalAmount,
      confidence: inv.confidence,
      needsReview: inv.needsReview,
      reviewReasons: inv.reviewReasons,
      selected: selected,
      rawLines: inv.rawLines
    }));
    this.orchestrator.invoices = next;
    this.invoices = next;
  }

  async deduplicateInvoices(): Promise<number> {
    const before: number = this.orchestrator.invoices.length;
    this.orchestrator.deduplicateCurrentInvoices();
    await this.storageBackend.setString(PrivacyKeys.INVOICES, JSON.stringify(this.orchestrator.invoices));
    this.syncFromOrchestrator();
    const removed: number = Math.max(0, before - this.invoices.length);
    this.showToast(removed > 0 ? `已按发票号码去重 ${removed} 张` : '当前无重复发票');
    return removed;
  }

  async exportInvoicesCsv(): Promise<CsvExportWorkflowResult> {
    const res: CsvExportWorkflowResult = this.orchestrator.exportSelectedInvoicesCsv();
    if (!res.allowed) {
      this.openProGateModal({
        title: '批量导出 CSV 报销表需全能版',
        reason: '解锁全能工作台版 Pro（或个人版补差 ¥10 升级）即可一键导出标准 UTF-8 BOM Excel 报销表格。',
        featureKey: 'csv_export',
        ctaLabel: '查看解锁方案',
        onUpgrade: (): void => {
          this.closeModal();
          this.pushPage(RouteNames.PRO_PAYWALL);
        }
      });
      return res;
    }
    if (this.context && res.csvText.length > 0) {
      const savedUri: string = await AuthAndShareService.saveTextToPickedDocument(
        this.context,
        `棱镜发票报销台账_${Date.now()}.csv`,
        res.csvText
      );
      if (savedUri) {
        this.showToast('CSV 报销表已保存');
      }
    }
    return res;
  }

  async copyInvoicesSummary(): Promise<boolean> {
    const sum: InvoiceSummary = this.getInvoiceSummary();
    const selectedItems: InvoiceRecord[] = this.invoices.filter((i: InvoiceRecord): boolean => i.selected);
    const list: InvoiceRecord[] = selectedItems.length > 0 ? selectedItems : this.invoices;
    const lines: string[] = [
      `棱镜密扫报销汇总（共 ${list.length} 张，价税合计 ¥${sum.totalAmount.toFixed(2)}，税额 ¥${sum.totalTax.toFixed(2)}）`
    ];
    for (let i = 0; i < list.length; i++) {
      const inv: InvoiceRecord = list[i];
      lines.push(
        `${i + 1}. ${inv.issueDate || '未知日期'} | ${inv.sellerName || inv.fileName} | 发票号 ${inv.invoiceNumber || '-'} | ¥${inv.totalAmount.toFixed(2)}`
      );
    }
    const ok: boolean = await AuthAndShareService.copyPlainText(lines.join('\n'));
    this.showToast(ok ? '已复制报销汇总到剪贴板' : '复制失败');
    return ok;
  }

  // ---- Pro / IAP & Quota ----
  getAvailableSkus(): SkuId[] {
    return availablePurchaseSkus(this.proTier);
  }

  getProductDisplay(skuId: SkuId): IapProductDisplay {
    const found: IapProductDisplay | undefined = this.products.find(
      (p: IapProductDisplay): boolean => p.productId === skuId
    );
    if (found) {
      return found;
    }
    const defaults: IapProductDisplay[] = IapService.defaultCatalog();
    const defaultMatch: IapProductDisplay | undefined = defaults.find(
      (p: IapProductDisplay): boolean => p.productId === skuId
    );
    return defaultMatch || defaults[0];
  }

  getPdfQuotaCheck(): QuotaCheckResult {
    return canRunPdfDestructiveRedaction(this.proTier, this.quota, new Date());
  }

  getInvoiceQuotaCheck(): QuotaCheckResult {
    return canRunInvoiceOcr(this.proTier, this.quota, new Date());
  }

  canExportCsv(): boolean {
    return canExportInvoiceCsv(this.proTier);
  }

  canUseAutoPiiBatch(): boolean {
    return canUseAutoPiiBatch(this.proTier);
  }

  async purchaseSku(skuId: SkuId): Promise<IapPurchaseResult> {
    if (!this.privacyAccepted || !this.iapSupported) {
      return {
        success: false,
        ownedSkus: [],
        message: '当前设备暂不支持应用内购买',
        alreadyOwned: false
      };
    }
    this.isBusy = true;
    try {
      await this.orchestrator.purchaseProSku(skuId);
      this.syncFromOrchestrator();
      this.publishWidgetSummary();
      const res: IapPurchaseResult = this.iapBackend.lastPurchaseResult || {
        success: this.proTier !== 'free',
        ownedSkus: [],
        message: this.proTier !== 'free' ? '权益已解锁' : '购买未完成',
        alreadyOwned: false
      };
      if (res.message) {
        this.showToast(res.message);
      }
      return res;
    } finally {
      this.isBusy = false;
    }
  }

  async restorePurchases(): Promise<boolean> {
    if (!this.privacyAccepted || !this.context || !this.iapSupported) {
      return false;
    }
    this.isBusy = true;
    try {
      const owned: string[] = await IapService.restorePurchases(this.context);
      if (owned.length > 0) {
        await this.orchestrator.refreshEntitlements(owned);
        this.syncFromOrchestrator();
        this.publishWidgetSummary();
        this.showToast('已恢复 Pro 永久权益');
        return true;
      }
      this.showToast('当前账号暂无可恢复的已购记录');
      return false;
    } finally {
      this.isBusy = false;
    }
  }

  // ---- Security, Settings & Watermark Presets ----
  async unlockBiometric(): Promise<boolean> {
    const ok: boolean = await this.orchestrator.unlockWithBiometrics();
    this.isAppLocked = this.orchestrator.isAppLocked;
    if (!ok) {
      this.showToast('身份验证未通过，请重试');
    }
    return ok;
  }

  async toggleBiometricLock(): Promise<void> {
    const next: boolean = !this.biometricLockEnabled;
    if (next && !AuthAndShareService.isUserAuthSupported()) {
      this.showToast('当前设备尚未录入锁屏密码或生物特征');
      return;
    }
    await this.orchestrator.setBiometricLockEnabled(next);
    this.syncFromOrchestrator();
    this.showToast(next ? '已开启应用隐私锁' : '已关闭应用隐私锁');
  }

  async setAutoShredHours(hours: number): Promise<void> {
    this.orchestrator.autoShredHours = hours;
    this.autoShredHours = hours;
    await this.storageBackend.setString(PrivacyKeys.AUTO_SHRED_HOURS, hours.toString());
  }

  async setDefaultStripExif(enabled: boolean): Promise<void> {
    this.orchestrator.defaultStripExif = enabled;
    this.defaultStripExif = enabled;
    await this.storageBackend.setBoolean(PrivacyKeys.DEFAULT_STRIP_EXIF, enabled);
  }

  async shredAllData(): Promise<void> {
    await this.orchestrator.shredAllVaultData();
    if (this.context) {
      const removedFiles: number = AuthAndShareService.clearSandboxVaultFiles(this.context);
      this.appendCleanupLog(`彻底粉碎沙盒临时文件 ${removedFiles} 个`);
      this.sandboxCacheBytes = AuthAndShareService.computeSandboxVaultBytes(this.context);
    }
    this.lastImageRedactResult = null;
    this.lastPdfExportResult = null;
    this.syncFromOrchestrator();
    this.publishWidgetSummary();
    this.showToast('已彻底粉碎本机缓存与记录');
  }

  async clearRecentItems(): Promise<void> {
    this.orchestrator.recentItems = [];
    await this.storageBackend.setString(PrivacyKeys.RECENT_ITEMS, '[]');
    if (this.context) {
      const removed: number = AuthAndShareService.clearSandboxVaultFiles(this.context);
      this.appendCleanupLog(`手动清空暂存记录与 ${removed} 个缓存文件`);
      this.sandboxCacheBytes = AuthAndShareService.computeSandboxVaultBytes(this.context);
    }
    this.syncFromOrchestrator();
    this.publishWidgetSummary();
    this.showToast('已清空最近本地处理记录');
  }

  async exportBackupJson(): Promise<string> {
    const json: string = this.orchestrator.exportConfigBackup(new Date());
    if (this.context) {
      const saved: string = await AuthAndShareService.saveTextToPickedDocument(
        this.context,
        `prism_redact_backup_${Date.now()}.json`,
        json
      );
      if (saved) {
        this.showToast('配置备份已导出');
      }
    }
    return json;
  }

  async importBackupJson(jsonText: string): Promise<boolean> {
    try {
      this.orchestrator.importConfigBackup(jsonText);
      let downgradedBiometric: boolean = false;
      if (this.orchestrator.biometricLockEnabled && !AuthAndShareService.isUserAuthSupported()) {
        this.orchestrator.biometricLockEnabled = false;
        this.orchestrator.isAppLocked = false;
        downgradedBiometric = true;
      }
      await this.storageBackend.setString(
        PrivacyKeys.WATERMARK_PRESETS,
        JSON.stringify(this.orchestrator.watermarkPresets)
      );
      await this.storageBackend.setString(
        PrivacyKeys.AUTO_SHRED_HOURS,
        this.orchestrator.autoShredHours.toString()
      );
      await this.storageBackend.setBoolean(
        PrivacyKeys.DEFAULT_STRIP_EXIF,
        this.orchestrator.defaultStripExif
      );
      await this.storageBackend.setBoolean(
        PrivacyKeys.BIOMETRIC_LOCK,
        this.orchestrator.biometricLockEnabled
      );
      this.syncFromOrchestrator();
      this.showToast(
        downgradedBiometric
          ? '配置备份已恢复（当前设备不支持生物识别，已自动关闭隐私锁）'
          : '配置备份已恢复'
      );
      return true;
    } catch (_e) {
      this.showToast('备份文件格式无效');
      return false;
    }
  }

  async pickAndImportBackupJson(): Promise<boolean> {
    if (!this.context) return false;
    const raw: string = await AuthAndShareService.pickJsonFileText(this.context);
    if (!raw) return false;
    return await this.importBackupJson(raw);
  }

  async addWatermarkPreset(
    text: string,
    angleDeg: number = -30,
    opacity: number = 0.28
  ): Promise<boolean> {
    const trimmed: string = text.trim();
    if (trimmed.length === 0) {
      this.showToast('水印文字不能为空');
      return false;
    }
    const customCount: number = this.watermarkPresets.filter(
      (p: WatermarkPreset): boolean => !p.isDefault
    ).length;
    if (this.proTier === 'free' && customCount >= AppConstants.FREE_CUSTOM_WATERMARK_LIMIT) {
      this.openProGateModal({
        title: '自定义水印模板已达免费上限',
        reason: '免费版包含 4 套内置防盗模板与 1 个自定义模板。解锁 Pro 即可创建无限个常用模板。',
        featureKey: 'watermark_presets',
        ctaLabel: '查看解锁方案',
        onUpgrade: (): void => {
          this.closeModal();
          this.pushPage(RouteNames.PRO_PAYWALL);
        }
      });
      return false;
    }
    const created: WatermarkPreset = {
      id: `wm_custom_${Date.now()}`,
      text: trimmed,
      angleDeg: angleDeg,
      opacity: opacity,
      isDefault: false
    };
    this.orchestrator.watermarkPresets.push(created);
    await this.storageBackend.setString(
      PrivacyKeys.WATERMARK_PRESETS,
      JSON.stringify(this.orchestrator.watermarkPresets)
    );
    this.syncFromOrchestrator();
    return true;
  }

  async updateWatermarkPreset(id: string, text: string): Promise<void> {
    const trimmed: string = text.trim();
    if (trimmed.length === 0) return;
    this.orchestrator.watermarkPresets = this.orchestrator.watermarkPresets.map(
      (p: WatermarkPreset): WatermarkPreset => {
        if (p.id === id) {
          return {
            id: p.id,
            text: trimmed,
            angleDeg: p.angleDeg,
            opacity: p.opacity,
            isDefault: p.isDefault
          };
        }
        return p;
      }
    );
    await this.storageBackend.setString(
      PrivacyKeys.WATERMARK_PRESETS,
      JSON.stringify(this.orchestrator.watermarkPresets)
    );
    this.syncFromOrchestrator();
  }

  async deleteWatermarkPreset(id: string): Promise<void> {
    this.orchestrator.watermarkPresets = this.orchestrator.watermarkPresets.filter(
      (p: WatermarkPreset): boolean => p.id !== id || p.isDefault
    );
    await this.storageBackend.setString(
      PrivacyKeys.WATERMARK_PRESETS,
      JSON.stringify(this.orchestrator.watermarkPresets)
    );
    this.syncFromOrchestrator();
  }

  refreshDiagnostics(): void {
    if (!this.privacyAccepted || !this.context) return;
    this.pdfKitReady = PdfKitService.isPdfKitAvailable();
    this.visionReady = VisionOcrService.isTextRecognitionAvailable();
    this.userAuthReady = AuthAndShareService.isUserAuthSupported();
    this.sandboxCacheBytes = AuthAndShareService.computeSandboxVaultBytes(this.context);
  }

  private appendCleanupLog(entry: string): void {
    const next: string[] = this.cleanupLogs.slice();
    const now: Date = new Date();
    const hh: string = now.getHours().toString().padStart(2, '0');
    const mm: string = now.getMinutes().toString().padStart(2, '0');
    next.unshift(`[${hh}:${mm}] ${entry}`);
    if (next.length > 20) {
      next.length = 20;
    }
    this.cleanupLogs = next;
  }
}
