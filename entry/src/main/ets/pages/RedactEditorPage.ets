import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { AppConstants, RouteNames } from '../common/Constants';
import { SysIcons } from '../common/SysIcons';
import { Radius, Space, Type } from '../common/Theme';
import {
  EditorToolTab,
  PdfExportRouteParams,
  RedactEditorRouteParams
} from '../common/Types';
import { formatFileSize, StatusPill } from '../components/CommonWidgets';
import { ExifInspectResult } from '../core/ExifStripper';
import { RedactRect } from '../core/PdfSanitizer';
import { BoundingBox, PiiMatch } from '../core/PiiDetector';
import { MaskMode, WatermarkPreset } from '../core/VaultModels';
import { ImageRedactWorkflowResult } from '../core/VaultOrchestrator';
import { LoadedImageData } from '../services/ImageRedactService';
import { MultiPdfSummary, PdfDocumentSummary } from '../services/PdfKitService';
import { VaultStore } from '../services/VaultStore';

interface QualityTierOption {
  label: string;
  quality: number;
}

const QUALITY_OPTIONS: QualityTierOption[] = [
  { label: '原图质量', quality: 95 },
  { label: '≤ 2 MB', quality: 82 },
  { label: '≤ 1 MB', quality: 68 },
  { label: '≤ 500 KB', quality: 52 }
];

@ComponentV2
export struct RedactEditorPage {
  @Local store: VaultStore = VaultStore.getInstance();
  @Require @Param routeParam: RedactEditorRouteParams;

  @Local previewPixelMap: image.PixelMap | null = null;
  @Local sourceBytes: Uint8Array = new Uint8Array(0);
  @Local imgWidth: number = 1000;
  @Local imgHeight: number = 1400;
  @Local fitWidth: number = 260;
  @Local fitHeight: number = 340;
  @Local stageMaxW: number = 320;
  @Local stageMaxH: number = 360;

  @Local exifInfo: ExifInspectResult = { hasExif: false, hasGps: false, tags: [] };
  @Local docUris: string[] = [];
  @Local pdfPageCounts: number[] = [];
  @Local totalOriginalBytes: number = 0;
  @Local totalPages: number = 1;
  @Local currentPage: number = 0;
  @Local searchKeyword: string = '';

  @Local rects: RedactRect[] = [];
  @Local undoStack: RedactRect[][] = [];
  @Local redoStack: RedactRect[][] = [];
  @Local piiMatches: PiiMatch[] = [];
  @Local faceBoxes: BoundingBox[] = [];

  @Local holdCompareOriginal: boolean = false;
  @Local activeTab: EditorToolTab = 'smart';
  @Local maskMode: MaskMode = 'solid';
  @Local watermarkEnabled: boolean = false;
  @Local watermarkText: string = '仅限本次办理使用 · 他用无效';
  @Local watermarkOpacity: number = 0.28;
  @Local watermarkAngle: number = -30;
  @Local qualityPercent: number = 95;
  @Local isLoadingStage: boolean = true;
  @Local isScanningPii: boolean = false;

  @Local isDrawing: boolean = false;
  @Local dragStartX: number = 0;
  @Local dragStartY: number = 0;
  @Local dragCurrX: number = 0;
  @Local dragCurrY: number = 0;

  aboutToAppear(): void {
    if (this.store.watermarkPresets.length > 0) {
      this.watermarkText = this.store.watermarkPresets[0].text;
      this.watermarkOpacity = this.store.watermarkPresets[0].opacity;
      this.watermarkAngle = this.store.watermarkPresets[0].angleDeg;
    }
    this.initEditorContent().catch((): void => {});
  }

  aboutToDisappear(): void {
    if (this.previewPixelMap) {
      this.previewPixelMap.release().catch((): void => {});
      this.previewPixelMap = null;
    }
  }

  private recomputeFitSize(): void {
    const sw: number = Math.max(120, this.stageMaxW);
    const sh: number = Math.max(120, this.stageMaxH);
    const iw: number = Math.max(1, this.imgWidth);
    const ih: number = Math.max(1, this.imgHeight);
    const scale: number = Math.min(sw / iw, sh / ih);
    this.fitWidth = Math.max(80, Math.floor(iw * scale));
    this.fitHeight = Math.max(80, Math.floor(ih * scale));
  }

  private async decodePreviewFromBytes(bytes: Uint8Array): Promise<void> {
    if (bytes.length === 0) {
      return;
    }
    let src: image.ImageSource | null = null;
    try {
      const copyBuf: ArrayBuffer = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
      src = image.createImageSource(copyBuf);
      const pm: image.PixelMap = await src.createPixelMap({
        editable: false,
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      });
      const info: image.ImageInfo = await pm.getImageInfo();
      if (this.previewPixelMap) {
        this.previewPixelMap.release().catch((): void => {});
      }
      this.previewPixelMap = pm;
      if (info.size.width > 0 && info.size.height > 0) {
        this.imgWidth = info.size.width;
        this.imgHeight = info.size.height;
      }
      this.recomputeFitSize();
    } catch (_e) {
      // Preview fallback
    } finally {
      if (src) {
        src.release().catch((): void => {});
      }
    }
  }

  private async initEditorContent(): Promise<void> {
    this.isLoadingStage = true;
    try {
      const uris: string[] = this.routeParam.sourceUris || [];
      if (this.routeParam.mode === 'pdf') {
        this.docUris = uris.slice();
        if (uris.length > 0) {
          const multi: MultiPdfSummary = await this.store.getMultiPdfInfo(this.docUris);
          const firstSummary: PdfDocumentSummary = await this.store.getPdfSummary(uris[0]);
          this.pdfPageCounts = multi.pageCounts.slice();
          this.totalPages = Math.max(1, multi.totalPages);
          this.totalOriginalBytes = multi.totalBytes;
          this.imgWidth = Math.max(100, firstSummary.widthPt);
          this.imgHeight = Math.max(100, firstSummary.heightPt);
          await this.loadPdfPage(0);
        }
      } else {
        if (this.routeParam.initialBytes && this.routeParam.initialBytes.length > 0) {
          this.sourceBytes = this.routeParam.initialBytes;
          await this.decodePreviewFromBytes(this.sourceBytes);
        } else if (uris.length > 0) {
          const loaded: LoadedImageData = await this.store.loadImageBytes(uris[0]);
          this.sourceBytes = loaded.bytes;
          this.exifInfo = loaded.exif;
          if (loaded.width > 0 && loaded.height > 0) {
            this.imgWidth = loaded.width;
            this.imgHeight = loaded.height;
          }
          await this.decodePreviewFromBytes(loaded.bytes);
        }
        await this.scanImagePiiAndFaces();
      }
    } finally {
      this.isLoadingStage = false;
    }
  }

  private async loadPdfPage(pageIdx: number): Promise<void> {
    if (this.docUris.length === 0) {
      return;
    }
    const clamped: number = Math.max(0, Math.min(this.totalPages - 1, pageIdx));
    this.currentPage = clamped;
    const pm: image.PixelMap | null = await this.store.renderMultiPdfPage(
      this.docUris,
      clamped,
      this.pdfPageCounts.length > 0 ? this.pdfPageCounts : undefined
    );
    if (pm) {
      const info: image.ImageInfo = await pm.getImageInfo();
      if (this.previewPixelMap) {
        this.previewPixelMap.release().catch((): void => {});
      }
      this.previewPixelMap = pm;
      if (info.size.width > 0 && info.size.height > 0) {
        this.imgWidth = info.size.width;
        this.imgHeight = info.size.height;
      }
      this.recomputeFitSize();
    }
  }

  private async scanImagePiiAndFaces(): Promise<void> {
    if (this.routeParam.mode !== 'image') {
      return;
    }
    this.isScanningPii = true;
    try {
      const uri: string = this.routeParam.sourceUris.length > 0 ? this.routeParam.sourceUris[0] : '';
      const hits: PiiMatch[] = await this.store.detectImagePii(uri, this.sourceBytes);
      const faces: BoundingBox[] = await this.store.detectImageFaces(uri, this.sourceBytes);
      this.piiMatches = hits;
      this.faceBoxes = faces;
    } finally {
      this.isScanningPii = false;
    }
  }

  private snapshotUndo(): void {
    const snap: RedactRect[] = this.rects.map((r: RedactRect): RedactRect => ({
      pageIndex: r.pageIndex,
      x: r.x,
      y: r.y,
      width: r.width,
      height: r.height
    }));
    const nextUndo: RedactRect[][] = this.undoStack.slice();
    nextUndo.push(snap);
    if (nextUndo.length > 30) {
      nextUndo.shift();
    }
    this.undoStack = nextUndo;
    this.redoStack = [];
  }

  private handleUndo(): void {
    if (this.undoStack.length === 0) {
      return;
    }
    const nextRedo: RedactRect[][] = this.redoStack.slice();
    nextRedo.push(this.rects.slice());
    this.redoStack = nextRedo;
    const nextUndo: RedactRect[][] = this.undoStack.slice();
    const prev: RedactRect[] | undefined = nextUndo.pop();
    this.undoStack = nextUndo;
    this.rects = prev ? prev : [];
  }

  private handleRedo(): void {
    if (this.redoStack.length === 0) {
      return;
    }
    const nextUndo: RedactRect[][] = this.undoStack.slice();
    nextUndo.push(this.rects.slice());
    this.undoStack = nextUndo;
    const nextRedo: RedactRect[][] = this.redoStack.slice();
    const next: RedactRect[] | undefined = nextRedo.pop();
    this.redoStack = nextRedo;
    this.rects = next ? next : [];
  }

  private normalizeBox(box: BoundingBox): RedactRect {
    const iw: number = Math.max(1, this.imgWidth);
    const ih: number = Math.max(1, this.imgHeight);
    return {
      pageIndex: this.currentPage,
      x: Math.max(0, Math.min(0.98, box.left / iw)),
      y: Math.max(0, Math.min(0.98, box.top / ih)),
      width: Math.max(0.03, Math.min(1, box.width / iw)),
      height: Math.max(0.02, Math.min(1, box.height / ih))
    };
  }

  private addRect(rect: RedactRect): void {
    this.snapshotUndo();
    const next: RedactRect[] = this.rects.slice();
    next.push(rect);
    this.rects = next;
  }

  private removeRectAt(globalIdx: number): void {
    if (globalIdx < 0 || globalIdx >= this.rects.length) {
      return;
    }
    this.snapshotUndo();
    const next: RedactRect[] = this.rects.slice();
    next.splice(globalIdx, 1);
    this.rects = next;
  }

  private maskAllCandidates(): void {
    const totalCandidates: number = this.piiMatches.length + this.faceBoxes.length;
    if (totalCandidates === 0) {
      this.store.showToast('当前未检出待遮罩敏感信息，可在画布手动拖拽框选');
      return;
    }
    if (!this.store.canUseAutoPiiBatch()) {
      this.store.openProGateModal({
        title: '一键全遮罩自动检出需隐私脱敏版',
        reason: '免费版支持无限次手动涂抹及单条轻点遮罩；解锁个人隐私脱敏版（¥28）即可一键批量遮罩全部证件号、手机号与人脸。',
        featureKey: 'auto_pii_batch',
        ctaLabel: '查看解锁方案',
        onUpgrade: (): void => {
          this.store.closeModal();
          this.store.pushPage(RouteNames.PRO_PAYWALL);
        }
      });
      return;
    }
    this.snapshotUndo();
    const next: RedactRect[] = this.rects.slice();
    for (let i = 0; i < this.piiMatches.length; i++) {
      next.push(this.normalizeBox(this.piiMatches[i].box));
    }
    for (let i = 0; i < this.faceBoxes.length; i++) {
      next.push(this.normalizeBox(this.faceBoxes[i]));
    }
    this.rects = next;
    this.store.showToast(`已一键遮罩 ${totalCandidates} 处敏感区域`);
  }

  private async runPdfKeywordSearch(): Promise<void> {
    const query: string = this.searchKeyword.trim();
    if (this.docUris.length === 0 || query.length === 0) {
      this.store.showToast('请输入要定位擦除的敏感关键词');
      return;
    }
    const hits: RedactRect[] = await this.store.searchMultiPdfKeyword(
      this.docUris,
      query,
      this.pdfPageCounts.length > 0 ? this.pdfPageCounts : undefined
    );
    if (hits.length === 0) {
      this.store.showToast(`未在文档中检索到「${query}」`);
      return;
    }
    this.snapshotUndo();
    const next: RedactRect[] = this.rects.slice();
    for (let i = 0; i < hits.length; i++) {
      next.push(hits[i]);
    }
    this.rects = next;
    await this.loadPdfPage(hits[0].pageIndex);
    this.store.showToast(`已定位并框选 ${hits.length} 处「${query}」`);
  }

  private currentWatermarkPreset(): WatermarkPreset | null {
    if (!this.watermarkEnabled || this.watermarkText.trim().length === 0) {
      return null;
    }
    return {
      id: 'active_wm',
      text: this.watermarkText.trim(),
      angleDeg: this.watermarkAngle,
      opacity: this.watermarkOpacity,
      isDefault: false
    };
  }

  private async composeAndShareImage(): Promise<void> {
    if (this.sourceBytes.length === 0) {
      this.store.showToast('未加载源图像');
      return;
    }
    const uri: string = this.routeParam.sourceUris.length > 0 ? this.routeParam.sourceUris[0] : '';
    const res: ImageRedactWorkflowResult = await this.store.startImageRedaction(
      this.sourceBytes,
      this.routeParam.title || '脱敏图片.jpg',
      uri,
      this.rects,
      this.currentWatermarkPreset(),
      false,
      this.maskMode,
      this.qualityPercent
    );
    if (res.allowed && res.record && res.record.outputUri.length > 0) {
      await this.store.shareFile(res.record.outputUri, res.record.title, 'image');
    } else if (res.allowed) {
      this.store.showToast('已完成本地脱敏处理');
    }
  }

  private async saveRedactedToAlbum(result: SaveButtonOnClickResult): Promise<void> {
    if (result !== SaveButtonOnClickResult.SUCCESS) {
      return;
    }
    if (this.sourceBytes.length === 0) {
      this.store.showToast('未加载源图像');
      return;
    }
    const uri: string = this.routeParam.sourceUris.length > 0 ? this.routeParam.sourceUris[0] : '';
    const res: ImageRedactWorkflowResult = await this.store.startImageRedaction(
      this.sourceBytes,
      this.routeParam.title || '脱敏图片.jpg',
      uri,
      this.rects,
      this.currentWatermarkPreset(),
      false,
      this.maskMode,
      this.qualityPercent
    );
    if (!res.allowed || res.outputBytes.length === 0) {
      this.store.showToast('脱敏合成失败，未保存原图');
      return;
    }
    try {
      const hostCtx: common.Context | undefined = this.getUIContext()?.getHostContext();
      if (!hostCtx) {
        return;
      }
      const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(hostCtx);
      const assetUri: string = await helper.createAsset(photoAccessHelper.PhotoType.IMAGE, 'jpg');
      const file: fs.File = fs.openSync(assetUri, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE);
      try {
        const buf: ArrayBuffer = res.outputBytes.buffer.slice(
          res.outputBytes.byteOffset,
          res.outputBytes.byteOffset + res.outputBytes.byteLength
        );
        fs.writeSync(file.fd, buf);
      } finally {
        fs.closeSync(file.fd);
      }
      this.store.showToast('已脱敏并无权限保存至系统相册');
    } catch (_e) {
      this.store.showToast('保存相册失败，可使用分享回传');
    }
  }

  private proceedToPdfExport(): void {
    const fallbackBytes: number = this.sourceBytes.length > 0 ? this.sourceBytes.length : 1800000;
    const params: PdfExportRouteParams = {
      docUris: this.docUris.length > 0 ? this.docUris.slice() : (this.routeParam.sourceUris || []),
      title: this.routeParam.title || '脱敏文档.pdf',
      rects: this.rects.slice(),
      pageCount: this.totalPages,
      originalBytes: this.totalOriginalBytes > 0 ? this.totalOriginalBytes : fallbackBytes
    };
    this.store.openPdfExportPage(params);
  }

  private currentPageRectIndices(): number[] {
    const out: number[] = [];
    for (let i = 0; i < this.rects.length; i++) {
      if (this.rects[i].pageIndex === this.currentPage) {
        out.push(i);
      }
    }
    return out;
  }

  @Builder
  EditorTopBar() {
    Row({ space: Space.xs }) {
      Row() {
        Image(SysIcons.BACK)
          .width(20)
          .height(20)
          .fillColor($r('app.color.ink_primary'))
      }
      .width(44)
      .height(44)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .accessibilityText('返回')
      .onClick((): void => {
        this.store.popPage();
      })

      Row({ space: Space.xxs }) {
        Row() {
          SymbolGlyph(SysIcons.UNDO)
            .fontSize(Type.subtitle)
            .fontColor([this.undoStack.length > 0 ? $r('app.color.ink_primary') : $r('app.color.ink_muted')])
        }
        .width(38)
        .height(38)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .accessibilityText('撤销')
        .onClick((): void => {
          this.handleUndo();
        })

        Row() {
          SymbolGlyph(SysIcons.REDO)
            .fontSize(Type.subtitle)
            .fontColor([this.redoStack.length > 0 ? $r('app.color.ink_primary') : $r('app.color.ink_muted')])
        }
        .width(38)
        .height(38)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .accessibilityText('重做')
        .onClick((): void => {
          this.handleRedo();
        })

        Row({ space: Space.xxs }) {
          SymbolGlyph(SysIcons.EYE_ON)
            .fontSize(Type.subtitle)
            .fontColor([this.holdCompareOriginal ? $r('app.color.accent_text') : $r('app.color.ink_primary')])
          Text('对比')
            .fontSize(Type.micro)
            .fontColor(this.holdCompareOriginal ? $r('app.color.accent_text') : $r('app.color.ink_secondary'))
        }
        .height(34)
        .padding({ left: Space.xs, right: Space.xs })
        .borderRadius(Radius.pill)
        .backgroundColor(this.holdCompareOriginal ? $r('app.color.accent_soft') : $r('app.color.bg_subtle'))
        .alignItems(VerticalAlign.Center)
        .onTouch((ev: TouchEvent): void => {
          if (ev.type === TouchType.Down) {
            this.holdCompareOriginal = true;
          } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
            this.holdCompareOriginal = false;
          }
        })
      }
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)

      Button(this.routeParam.mode === 'pdf' ? '下一步导出' : '完成回传')
        .type(ButtonType.Normal)
        .height(36)
        .padding({ left: Space.sm, right: Space.sm })
        .borderRadius(Radius.pill)
        .backgroundColor($r('app.color.accent_solid'))
        .fontColor($r('app.color.on_accent'))
        .fontSize(Type.micro)
        .fontWeight(FontWeight.Medium)
        .onClick((): void => {
          if (this.routeParam.mode === 'pdf') {
            this.proceedToPdfExport();
          } else {
            this.composeAndShareImage().catch((): void => {});
          }
        })
    }
    .width('100%')
    .padding({
      top: this.store.topSafeVp + Space.xs,
      bottom: Space.xs,
      left: Space.xs,
      right: Space.md
    })
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: { bottom: 1 }, color: $r('app.color.line_subtle') })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  SubHeaderBanner() {
    if (this.routeParam.mode === 'pdf') {
      Row({ space: Space.xs }) {
        TextInput({ text: this.searchKeyword, placeholder: '搜索敏感词并定位擦除...' })
          .layoutWeight(1)
          .height(36)
          .fontSize(Type.micro)
          .fontColor($r('app.color.ink_primary'))
          .placeholderColor($r('app.color.ink_muted'))
          .backgroundColor($r('app.color.bg_subtle'))
          .borderRadius(Radius.control)
          .padding({ left: Space.sm, right: Space.sm })
          .onChange((v: string): void => {
            this.searchKeyword = v;
          })

        Button('定位')
          .type(ButtonType.Normal)
          .height(34)
          .padding({ left: Space.sm, right: Space.sm })
          .borderRadius(Radius.control)
          .backgroundColor($r('app.color.redact_obsidian'))
          .fontColor($r('app.color.on_accent'))
          .fontSize(Type.micro)
          .onClick((): void => {
            this.runPdfKeywordSearch().catch((): void => {});
          })

        Row({ space: Space.xxs }) {
          Row() {
            Image(SysIcons.CHEVRON_LEFT)
              .width(14)
              .height(14)
              .fillColor($r('app.color.ink_primary'))
          }
          .width(28)
          .height(32)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .onClick((): void => {
            if (this.currentPage > 0) {
              this.loadPdfPage(this.currentPage - 1).catch((): void => {});
            }
          })

          Text(`${this.currentPage + 1}/${this.totalPages}`)
            .fontSize(Type.micro)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.ink_primary'))
            .fontFeature('"tnum" 1')

          Row() {
            Image(SysIcons.CHEVRON_RIGHT)
              .width(14)
              .height(14)
              .fillColor($r('app.color.ink_primary'))
          }
          .width(28)
          .height(32)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .onClick((): void => {
            if (this.currentPage + 1 < this.totalPages) {
              this.loadPdfPage(this.currentPage + 1).catch((): void => {});
            }
          })
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding({ left: Space.md, right: Space.md, top: Space.xs, bottom: Space.xs })
      .backgroundColor($r('app.color.bg_card'))
      .border({ width: { bottom: 1 }, color: $r('app.color.line_subtle') })
      .alignItems(VerticalAlign.Center)
    } else {
      Row({ space: Space.xs }) {
        SymbolGlyph(SysIcons.PRIVACY_SHIELD)
          .fontSize(Type.subtitle)
          .fontColor([$r('app.color.pii_amber')])

        Text(
          this.isScanningPii
            ? '正在本地规则与离线 OCR 检出敏感字段...'
            : `已离线检出 ${this.piiMatches.length + this.faceBoxes.length} 处敏感区域 · 已遮罩 ${this.rects.length} 处`
        )
          .fontSize(Type.micro)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.pii_amber'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Button('一键全遮罩')
          .type(ButtonType.Normal)
          .height(28)
          .padding({ left: Space.sm, right: Space.sm })
          .borderRadius(Radius.pill)
          .backgroundColor($r('app.color.redact_obsidian'))
          .fontColor($r('app.color.on_accent'))
          .fontSize(Type.micro)
          .fontWeight(FontWeight.Medium)
          .onClick((): void => {
            this.maskAllCandidates();
          })
      }
      .width('100%')
      .padding({ left: Space.md, right: Space.md, top: Space.xs, bottom: Space.xs })
      .backgroundColor($r('app.color.pii_amber_soft'))
      .alignItems(VerticalAlign.Center)
    }
  }

  @Builder
  CanvasStage() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Column() {
        if (this.isLoadingStage) {
          LoadingProgress()
            .width(36)
            .height(36)
            .color($r('app.color.accent_solid'))
        } else {
          Stack({ alignContent: Alignment.TopStart }) {
            if (this.previewPixelMap) {
              Image(this.previewPixelMap)
                .width('100%')
                .height('100%')
                .objectFit(ImageFit.Fill)
            } else {
              Column({ space: Space.xs }) {
                SymbolGlyph(this.routeParam.mode === 'pdf' ? SysIcons.DOC_TEXT : SysIcons.PICTURE)
                  .fontSize(Type.display)
                  .fontColor([$r('app.color.ink_muted')])
                Text(this.routeParam.title || '文档预览画布（可拖拽框选打码）')
                  .fontSize(Type.caption)
                  .fontColor($r('app.color.ink_secondary'))
              }
              .width('100%')
              .height('100%')
              .backgroundColor($r('app.color.bg_card'))
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)
            }

            if (!this.holdCompareOriginal) {
              // Unmasked PII candidates rendered underneath committed redaction blocks
              if (this.routeParam.mode === 'image') {
                ForEach(this.piiMatches, (hit: PiiMatch) => {
                  Column() {
                    Text(hit.label)
                      .fontSize(Type.micro)
                      .fontColor($r('app.color.on_accent'))
                      .padding({ left: Space.xxs, right: Space.xxs })
                      .backgroundColor($r('app.color.pii_amber_solid'))
                  }
                  .position({
                    x: (hit.box.left / Math.max(1, this.imgWidth)) * this.fitWidth,
                    y: (hit.box.top / Math.max(1, this.imgHeight)) * this.fitHeight
                  })
                  .width(Math.max(24, (hit.box.width / Math.max(1, this.imgWidth)) * this.fitWidth))
                  .height(Math.max(18, (hit.box.height / Math.max(1, this.imgHeight)) * this.fitHeight))
                  .backgroundColor($r('app.color.pii_amber_soft'))
                  .border({ width: 1, color: $r('app.color.pii_amber'), style: BorderStyle.Dashed })
                  .alignItems(HorizontalAlign.Start)
                  .onClick((): void => {
                    this.addRect(this.normalizeBox(hit.box));
                  })
                }, (hit: PiiMatch): string => hit.id)

                ForEach(this.faceBoxes, (face: BoundingBox, idx: number) => {
                  Column() {
                    Text('人脸')
                      .fontSize(Type.micro)
                      .fontColor($r('app.color.on_accent'))
                      .padding({ left: Space.xxs, right: Space.xxs })
                      .backgroundColor($r('app.color.pii_amber_solid'))
                  }
                  .position({
                    x: (face.left / Math.max(1, this.imgWidth)) * this.fitWidth,
                    y: (face.top / Math.max(1, this.imgHeight)) * this.fitHeight
                  })
                  .width(Math.max(24, (face.width / Math.max(1, this.imgWidth)) * this.fitWidth))
                  .height(Math.max(24, (face.height / Math.max(1, this.imgHeight)) * this.fitHeight))
                  .backgroundColor($r('app.color.pii_amber_soft'))
                  .border({ width: 1, color: $r('app.color.pii_amber'), style: BorderStyle.Dashed })
                  .alignItems(HorizontalAlign.Start)
                  .onClick((): void => {
                    this.addRect(this.normalizeBox(face));
                  })
                }, (face: BoundingBox, idx: number): string => `face_${idx}`)
              }

              // Committed redaction blocks on current page (rendered above candidates)
              ForEach(this.currentPageRectIndices(), (rectIdx: number) => {
                Column()
                  .position({
                    x: this.rects[rectIdx].x * this.fitWidth,
                    y: this.rects[rectIdx].y * this.fitHeight
                  })
                  .width(Math.max(8, this.rects[rectIdx].width * this.fitWidth))
                  .height(Math.max(8, this.rects[rectIdx].height * this.fitHeight))
                  .backgroundColor(this.maskMode === 'solid' ? $r('app.color.redact_obsidian') : $r('app.color.bg_subtle'))
                  .border({
                    width: this.maskMode === 'solid' ? 0 : 1,
                    color: $r('app.color.ink_secondary'),
                    style: BorderStyle.Dashed
                  })
                  .onClick((): void => {
                    this.removeRectAt(rectIdx);
                  })
              }, (rectIdx: number): string =>
                `rect_${rectIdx}_${this.rects[rectIdx].pageIndex}_${this.rects[rectIdx].x.toFixed(3)}_${this.rects[rectIdx].y.toFixed(3)}_${this.rects[rectIdx].width.toFixed(3)}_${this.rects[rectIdx].height.toFixed(3)}`
              )

              // Live PanGesture drawing preview
              if (this.isDrawing) {
                Column()
                  .position({
                    x: Math.min(this.dragStartX, this.dragCurrX),
                    y: Math.min(this.dragStartY, this.dragCurrY)
                  })
                  .width(Math.max(4, Math.abs(this.dragCurrX - this.dragStartX)))
                  .height(Math.max(4, Math.abs(this.dragCurrY - this.dragStartY)))
                  .backgroundColor($r('app.color.accent_soft'))
                  .border({ width: 2, color: $r('app.color.accent_solid') })
              }

              // Tiled anti-theft diagonal watermark preview
              if (this.watermarkEnabled && this.watermarkText.trim().length > 0) {
                Column({ space: Space.xl }) {
                  ForEach([0, 1, 2], (rowIdx: number) => {
                    Text(`${this.watermarkText}   ${this.watermarkText}`)
                      .fontSize(Type.caption)
                      .fontWeight(FontWeight.Bold)
                      .fontColor($r('app.color.redact_obsidian'))
                      .opacity(this.watermarkOpacity)
                      .rotate({ angle: this.watermarkAngle })
                      .maxLines(1)
                  }, (rowIdx: number): string => `wm_row_${rowIdx}`)
                }
                .width('100%')
                .height('100%')
                .justifyContent(FlexAlign.SpaceEvenly)
                .alignItems(HorizontalAlign.Center)
                .hitTestBehavior(HitTestMode.None)
              }
            }
          }
          .width(this.fitWidth)
          .height(this.fitHeight)
          .clip(true)
          .borderRadius(Radius.canvas)
          .border({ width: 1, color: $r('app.color.line_subtle') })
          .gesture(
            PanGesture({ fingers: 1, distance: 4 })
              .onActionStart((ev: GestureEvent): void => {
                if (ev.fingerList && ev.fingerList.length > 0) {
                  this.isDrawing = true;
                  this.dragStartX = Math.max(0, Math.min(this.fitWidth, ev.fingerList[0].localX));
                  this.dragStartY = Math.max(0, Math.min(this.fitHeight, ev.fingerList[0].localY));
                  this.dragCurrX = this.dragStartX;
                  this.dragCurrY = this.dragStartY;
                }
              })
              .onActionUpdate((ev: GestureEvent): void => {
                if (this.isDrawing && ev.fingerList && ev.fingerList.length > 0) {
                  this.dragCurrX = Math.max(0, Math.min(this.fitWidth, ev.fingerList[0].localX));
                  this.dragCurrY = Math.max(0, Math.min(this.fitHeight, ev.fingerList[0].localY));
                }
              })
              .onActionEnd((): void => {
                if (!this.isDrawing) {
                  return;
                }
                this.isDrawing = false;
                const x0: number = Math.min(this.dragStartX, this.dragCurrX);
                const y0: number = Math.min(this.dragStartY, this.dragCurrY);
                const w: number = Math.abs(this.dragCurrX - this.dragStartX);
                const h: number = Math.abs(this.dragCurrY - this.dragStartY);
                if (w >= 10 && h >= 8 && this.fitWidth > 0 && this.fitHeight > 0) {
                  this.addRect({
                    pageIndex: this.currentPage,
                    x: x0 / this.fitWidth,
                    y: y0 / this.fitHeight,
                    width: w / this.fitWidth,
                    height: h / this.fitHeight
                  });
                }
              })
          )
        }
      }
      .width('100%')
      .height('100%')
      .padding(Space.md)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .onAreaChange((_oldVal: Area, newVal: Area): void => {
        const w: number = Number(newVal.width) - Space.md * 2;
        const h: number = Number(newVal.height) - Space.md * 2;
        if (w > 40 && h > 40) {
          this.stageMaxW = w;
          this.stageMaxH = h;
          this.recomputeFitSize();
        }
      })

      if (this.routeParam.mode === 'image') {
        Row({ space: Space.xxs }) {
          SymbolGlyph(SysIcons.CHECK_CIRCLE)
            .fontSize(Type.micro)
            .fontColor([$r('app.color.vault_teal_text')])
          Text(this.store.defaultStripExif ? '导出将抹除 GPS/EXIF' : '未开启 EXIF 抹除')
            .fontSize(Type.micro)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.vault_teal_text'))
        }
        .padding({ left: Space.sm, right: Space.sm, top: Space.xxs, bottom: Space.xxs })
        .margin({ right: Space.sm, bottom: Space.sm })
        .borderRadius(Radius.pill)
        .backgroundColor($r('app.color.bg_card'))
        .border({ width: 1, color: $r('app.color.line_subtle') })
        .alignItems(VerticalAlign.Center)
        .onClick((): void => {
          this.activeTab = 'exif';
        })
      }
    }
    .layoutWeight(1)
    .width('100%')
    .backgroundColor($r('app.color.bg_canvas_stage'))
  }

  @Builder
  ToolTabButton(tab: EditorToolTab, label: string, showPro: boolean = false) {
    Column({ space: Space.xxs }) {
      Row({ space: Space.xxs }) {
        Text(label)
          .fontSize(Type.micro)
          .fontWeight(this.activeTab === tab ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.activeTab === tab ? $r('app.color.accent_text') : $r('app.color.ink_secondary'))
        if (showPro && !this.store.canUseAutoPiiBatch()) {
          Text('PRO')
            .fontSize(Type.micro)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.pro_gold_text'))
        }
      }
      .alignItems(VerticalAlign.Center)

      Column()
        .width(24)
        .height(2)
        .borderRadius(Radius.pill)
        .backgroundColor(this.activeTab === tab ? $r('app.color.accent_solid') : $r('app.color.transparent'))
    }
    .layoutWeight(1)
    .padding({ top: Space.xs, bottom: Space.xs })
    .alignItems(HorizontalAlign.Center)
    .onClick((): void => {
      this.activeTab = tab;
    })
  }

  @Builder
  BottomToolDock() {
    Column({ space: Space.xs }) {
      Row() {
        this.ToolTabButton('smart', '智能打码', true)
        this.ToolTabButton('manual', '手动涂抹')
        this.ToolTabButton('watermark', '防盗水印')
        this.ToolTabButton('exif', 'EXIF 压缩')
      }
      .width('100%')
      .border({ width: { bottom: 1 }, color: $r('app.color.line_subtle') })

      if (this.activeTab === 'smart') {
        Column({ space: Space.xs }) {
          if (this.routeParam.mode === 'pdf') {
            Text('请在上方搜索敏感词定位擦除，或直接在文档画布拖拽框选需要物理擦除的段落区域。')
              .fontSize(Type.caption)
              .fontColor($r('app.color.ink_secondary'))
              .lineHeight(20)
          } else if (this.piiMatches.length === 0 && this.faceBoxes.length === 0) {
            Row({ space: Space.xs }) {
              Text('未检出规则匹配的证件号/手机号，可在上方画布直接拖拽手动涂抹。')
                .fontSize(Type.caption)
                .fontColor($r('app.color.ink_secondary'))
                .layoutWeight(1)
              Button('重扫')
                .type(ButtonType.Normal)
                .height(34)
                .padding({ left: Space.sm, right: Space.sm })
                .borderRadius(Radius.control)
                .backgroundColor($r('app.color.bg_subtle'))
                .fontColor($r('app.color.ink_primary'))
                .fontSize(Type.micro)
                .onClick((): void => {
                  this.scanImagePiiAndFaces().catch((): void => {});
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          } else {
            Scroll() {
              Row({ space: Space.xs }) {
                ForEach(this.piiMatches, (hit: PiiMatch) => {
                  Row({ space: Space.xxs }) {
                    Text(`${hit.label} ${hit.maskedPreview}`)
                      .fontSize(Type.micro)
                      .fontColor($r('app.color.pii_amber'))
                  }
                  .padding({ left: Space.sm, right: Space.sm, top: Space.xs, bottom: Space.xs })
                  .borderRadius(Radius.pill)
                  .backgroundColor($r('app.color.pii_amber_soft'))
                  .onClick((): void => {
                    this.addRect(this.normalizeBox(hit.box));
                  })
                }, (hit: PiiMatch): string => hit.id)
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')
          }
        }
        .width('100%')
        .padding({ left: Space.md, right: Space.md, top: Space.xs, bottom: Space.xs })
      } else if (this.activeTab === 'manual') {
        Column({ space: Space.xs }) {
          Row({ space: Space.sm }) {
            Text('遮罩样式')
              .fontSize(Type.caption)
              .fontColor($r('app.color.ink_secondary'))

            Button('实心黑块（推荐）')
              .type(ButtonType.Normal)
              .height(34)
              .padding({ left: Space.sm, right: Space.sm })
              .borderRadius(Radius.pill)
              .backgroundColor(this.maskMode === 'solid' ? $r('app.color.redact_obsidian') : $r('app.color.bg_subtle'))
              .fontColor(this.maskMode === 'solid' ? $r('app.color.on_accent') : $r('app.color.ink_primary'))
              .fontSize(Type.micro)
              .onClick((): void => {
                this.maskMode = 'solid';
              })

            if (this.routeParam.mode === 'image') {
              Button('马赛克')
                .type(ButtonType.Normal)
                .height(34)
                .padding({ left: Space.sm, right: Space.sm })
                .borderRadius(Radius.pill)
                .backgroundColor(this.maskMode === 'mosaic' ? $r('app.color.accent_solid') : $r('app.color.bg_subtle'))
                .fontColor(this.maskMode === 'mosaic' ? $r('app.color.on_accent') : $r('app.color.ink_primary'))
                .fontSize(Type.micro)
                .onClick((): void => {
                  this.maskMode = 'mosaic';
                })
            }

            Blank()

            Text('清空本页')
              .fontSize(Type.micro)
              .fontColor($r('app.color.danger_text'))
              .onClick((): void => {
                this.snapshotUndo();
                this.rects = this.rects.filter((r: RedactRect): boolean => r.pageIndex !== this.currentPage);
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Text('提示：直接在上方画布拖拽框选即可添加遮罩；轻点已遮罩色块可移除。')
            .fontSize(Type.micro)
            .fontColor($r('app.color.ink_muted'))
            .width('100%')
        }
        .width('100%')
        .padding({ left: Space.md, right: Space.md, top: Space.xs, bottom: Space.xs })
      } else if (this.activeTab === 'watermark') {
        Column({ space: Space.xs }) {
          Row({ space: Space.xs }) {
            Text('防盗斜铺水印')
              .fontSize(Type.caption)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.ink_primary'))
            Toggle({ type: ToggleType.Switch, isOn: this.watermarkEnabled })
              .selectedColor($r('app.color.accent_solid'))
              .onChange((isOn: boolean): void => {
                this.watermarkEnabled = isOn;
              })

            TextInput({ text: this.watermarkText, placeholder: '输入防盗用途水印' })
              .layoutWeight(1)
              .height(36)
              .fontSize(Type.micro)
              .fontColor($r('app.color.ink_primary'))
              .backgroundColor($r('app.color.bg_subtle'))
              .borderRadius(Radius.control)
              .padding({ left: Space.sm, right: Space.sm })
              .onChange((v: string): void => {
                this.watermarkText = v;
                if (v.trim().length > 0) {
                  this.watermarkEnabled = true;
                }
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Scroll() {
            Row({ space: Space.xs }) {
              ForEach(this.store.watermarkPresets, (preset: WatermarkPreset) => {
                Text(preset.text)
                  .fontSize(Type.micro)
                  .fontColor(this.watermarkText === preset.text ? $r('app.color.accent_text') : $r('app.color.ink_secondary'))
                  .padding({ left: Space.sm, right: Space.sm, top: Space.xxs, bottom: Space.xxs })
                  .borderRadius(Radius.pill)
                  .backgroundColor(this.watermarkText === preset.text ? $r('app.color.accent_soft') : $r('app.color.bg_subtle'))
                  .onClick((): void => {
                    this.watermarkText = preset.text;
                    this.watermarkAngle = preset.angleDeg;
                    this.watermarkOpacity = preset.opacity;
                    this.watermarkEnabled = true;
                  })
              }, (preset: WatermarkPreset): string => preset.id)

              Text('+ 存为模板')
                .fontSize(Type.micro)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.pro_gold_text'))
                .padding({ left: Space.sm, right: Space.sm, top: Space.xxs, bottom: Space.xxs })
                .borderRadius(Radius.pill)
                .backgroundColor($r('app.color.pro_gold_soft'))
                .onClick((): void => {
                  this.store.addWatermarkPreset(this.watermarkText, this.watermarkAngle, this.watermarkOpacity).then((ok: boolean): void => {
                    if (ok) {
                      this.store.showToast('已保存至防盗水印模板库');
                    }
                  }).catch((): void => {});
                })
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')

          Row({ space: Space.sm }) {
            Text(`透明度 ${Math.round(this.watermarkOpacity * 100)}%`)
              .fontSize(Type.micro)
              .fontColor($r('app.color.ink_secondary'))
              .fontFeature('"tnum" 1')
            Slider({ value: Math.round(this.watermarkOpacity * 100), min: 10, max: 60, step: 2 })
              .layoutWeight(1)
              .selectedColor($r('app.color.accent_solid'))
              .onChange((val: number): void => {
                this.watermarkOpacity = val / 100;
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .padding({ left: Space.md, right: Space.md, top: Space.xs, bottom: Space.xs })
      } else {
        Column({ space: Space.xs }) {
          Row({ space: Space.xs }) {
            Text('导出抹除 GPS 经纬度与机型 EXIF')
              .fontSize(Type.caption)
              .fontColor($r('app.color.ink_primary'))
              .layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.store.defaultStripExif })
              .selectedColor($r('app.color.vault_teal'))
              .onChange((isOn: boolean): void => {
                if (isOn !== this.store.defaultStripExif) {
                  this.store.setDefaultStripExif(isOn).catch((): void => {});
                }
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.routeParam.mode === 'image') {
            Text(
              this.exifInfo.hasExif
                ? `原图含元数据：${this.exifInfo.tags.join(' · ')}（原大小 ${formatFileSize(this.sourceBytes.length)}）`
                : `未检测到敏感 EXIF/GPS 段（原大小 ${formatFileSize(this.sourceBytes.length)}）`
            )
              .fontSize(Type.micro)
              .fontColor(this.exifInfo.hasGps ? $r('app.color.pii_amber') : $r('app.color.ink_muted'))
              .width('100%')

            Row({ space: Space.xs }) {
              ForEach(QUALITY_OPTIONS, (opt: QualityTierOption) => {
                Text(opt.label)
                  .fontSize(Type.micro)
                  .fontColor(this.qualityPercent === opt.quality ? $r('app.color.accent_text') : $r('app.color.ink_secondary'))
                  .padding({ left: Space.xs, right: Space.xs, top: Space.xxs, bottom: Space.xxs })
                  .borderRadius(Radius.pill)
                  .backgroundColor(this.qualityPercent === opt.quality ? $r('app.color.accent_soft') : $r('app.color.bg_subtle'))
                  .onClick((): void => {
                    this.qualityPercent = opt.quality;
                  })
              }, (opt: QualityTierOption): string => opt.label)
            }
            .width('100%')
          }
        }
        .width('100%')
        .padding({ left: Space.md, right: Space.md, top: Space.xs, bottom: Space.xs })
      }

      if (this.routeParam.mode === 'image') {
        Row({ space: Space.sm }) {
          Column() {
            SaveButton({
              icon: SaveIconStyle.FULL_FILLED,
              text: SaveDescription.SAVE_IMAGE,
              buttonType: ButtonType.Normal
            })
              .width('100%')
              .height(42)
              .borderRadius(Radius.control)
              .backgroundColor($r('app.color.bg_subtle'))
              .fontColor($r('app.color.ink_primary'))
              .onClick((_event: ClickEvent, result: SaveButtonOnClickResult): void => {
                this.saveRedactedToAlbum(result).catch((): void => {});
              })
          }
          .layoutWeight(1)

          Button() {
            Row({ space: Space.xs }) {
              SymbolGlyph(SysIcons.SHARE)
                .fontSize(Type.subtitle)
                .fontColor([$r('app.color.on_accent')])
              Text('一键回传分享')
                .fontSize(Type.body)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.on_accent'))
            }
            .alignItems(VerticalAlign.Center)
          }
          .type(ButtonType.Normal)
          .height(42)
          .layoutWeight(1)
          .borderRadius(Radius.control)
          .backgroundColor($r('app.color.accent_solid'))
          .onClick((): void => {
            this.composeAndShareImage().catch((): void => {});
          })
        }
        .width('100%')
        .padding({ left: Space.md, right: Space.md, top: Space.xs })
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
    .padding({ top: Space.xs, bottom: this.store.bottomSafeVp + Space.xs })
    .backgroundColor($r('app.color.bg_card'))
    .borderRadius({ topLeft: Radius.modal, topRight: Radius.modal })
    .border({ width: { top: 1 }, color: $r('app.color.line_subtle') })
  }

  build() {
    NavDestination() {
      Column() {
        this.EditorTopBar()
        this.SubHeaderBanner()
        this.CanvasStage()
        this.BottomToolDock()
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.bg_primary'))
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    }
    .hideTitleBar(true)
    .onBackPressed((): boolean => {
      this.store.popPage();
      return true;
    })
  }
}
