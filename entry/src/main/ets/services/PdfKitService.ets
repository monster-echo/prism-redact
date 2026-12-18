import { common } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { pdfService } from '@kit.PDFKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import {
  CompressionPreset,
  PdfStripResult,
  RedactRect,
  stripPdfBytesMetadata
} from '../core/PdfSanitizer';
import { TextOcrLine } from '../core/PiiDetector';
import { IPdfBackend, PdfEraseOutput } from '../core/VaultOrchestrator';
import { ImageRedactService, RgbaChannels } from './ImageRedactService';
import { VisionOcrService } from './VisionOcrService';

export interface PdfDocumentSummary {
  pageCount: number;
  widthPt: number;
  heightPt: number;
  title: string;
}

export interface MultiPdfSummary {
  totalPages: number;
  pageCounts: number[];
  totalBytes: number;
  title: string;
}

interface NormalizedRectPt {
  x: number;
  y: number;
  width: number;
  height: number;
}

interface PageReorderResult {
  pageCount: number;
  remappedRects: RedactRect[];
}

const TAG: string = 'PdfKitService';

function emptyEraseOutput(): PdfEraseOutput {
  return {
    pdfBytes: new Uint8Array(0),
    pageCount: 0,
    regionTexts: [],
    usedRasterFallbackPages: [],
    outputUri: ''
  };
}

export class PdfKitService {
  static isPdfKitAvailable(): boolean {
    try {
      return canIUse('SystemCapability.OfficeService.PDFService.Core');
    } catch (_e) {
      return false;
    }
  }

  private static ensureDir(dir: string): void {
    try {
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir, true);
      }
    } catch (_e) {
      // Ignore if exists
    }
  }

  private static async copyUriToSandbox(uriOrPath: string, destPath: string): Promise<number> {
    const parent: string = destPath.substring(0, destPath.lastIndexOf('/'));
    PdfKitService.ensureDir(parent);
    const inFile: fs.File = fs.openSync(uriOrPath, fs.OpenMode.READ_ONLY);
    const outFile: fs.File = fs.openSync(
      destPath,
      fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC
    );
    let totalBytes: number = 0;
    try {
      const buf: ArrayBuffer = new ArrayBuffer(262144);
      while (true) {
        const n: number = fs.readSync(inFile.fd, buf);
        if (n <= 0) {
          break;
        }
        fs.writeSync(outFile.fd, buf, { length: n });
        totalBytes += n;
      }
      return totalBytes;
    } finally {
      try {
        fs.closeSync(inFile.fd);
      } catch (_e) {}
      try {
        fs.closeSync(outFile.fd);
      } catch (_e) {}
    }
  }

  private static readSandboxBytes(filePath: string): Uint8Array {
    const file: fs.File = fs.openSync(filePath, fs.OpenMode.READ_ONLY);
    try {
      const stat: fs.Stat = fs.statSync(file.fd);
      const size: number = Math.max(0, stat.size);
      const buf: ArrayBuffer = new ArrayBuffer(size);
      let offset: number = 0;
      while (offset < size) {
        const n: number = fs.readSync(file.fd, buf, { offset: offset, length: size - offset });
        if (n <= 0) {
          break;
        }
        offset += n;
      }
      return new Uint8Array(buf, 0, offset);
    } finally {
      try {
        fs.closeSync(file.fd);
      } catch (_e) {}
    }
  }

  private static writeSandboxBytes(filePath: string, bytes: Uint8Array): void {
    const parent: string = filePath.substring(0, filePath.lastIndexOf('/'));
    PdfKitService.ensureDir(parent);
    const file: fs.File = fs.openSync(
      filePath,
      fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC
    );
    try {
      const buf: ArrayBuffer = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
      fs.writeSync(file.fd, buf);
    } finally {
      try {
        fs.closeSync(file.fd);
      } catch (_e) {}
    }
  }

  private static removeFileQuiet(filePath: string): void {
    try {
      if (filePath.length > 0 && fs.accessSync(filePath)) {
        fs.unlinkSync(filePath);
      }
    } catch (_e) {
      // Ignore cleanup error
    }
  }

  private static toPtRect(r: RedactRect, pageW: number, pageH: number): NormalizedRectPt {
    const isNorm: boolean = r.width <= 1.0 && r.height <= 1.0 && r.x <= 1.0 && r.y <= 1.0;
    return {
      x: isNorm ? r.x * pageW : r.x,
      y: isNorm ? r.y * pageH : r.y,
      width: isNorm ? r.width * pageW : r.width,
      height: isNorm ? r.height * pageH : r.height
    };
  }

  private static toNormalizedRect(r: RedactRect, pageW: number, pageH: number): RedactRect {
    const isNorm: boolean = r.width <= 1.0 && r.height <= 1.0 && r.x <= 1.0 && r.y <= 1.0;
    if (isNorm) {
      return r;
    }
    return {
      pageIndex: r.pageIndex,
      x: pageW > 0 ? r.x / pageW : 0,
      y: pageH > 0 ? r.y / pageH : 0,
      width: pageW > 0 ? r.width / pageW : 0,
      height: pageH > 0 ? r.height / pageH : 0
    };
  }

  private static rectsOverlap(
    ax: number,
    ay: number,
    aw: number,
    ah: number,
    bx: number,
    by: number,
    bw: number,
    bh: number
  ): boolean {
    return ax < bx + bw && bx < ax + aw && ay < by + bh && by < ay + ah;
  }

  private static pdfRectOverlapsRectPt(
    pr: pdfService.PdfRect,
    rectPt: NormalizedRectPt,
    pageH: number
  ): boolean {
    const cx: number = Math.min(pr.left, pr.right);
    const cw: number = Math.max(2, Math.abs(pr.right - pr.left));
    const cyRaw: number = Math.min(pr.top, pr.bottom);
    const ch: number = Math.max(2, Math.abs(pr.top - pr.bottom));
    const cyFlipped: number = Math.max(0, pageH - Math.max(pr.top, pr.bottom));
    return (
      PdfKitService.rectsOverlap(cx, cyRaw, cw, ch, rectPt.x, rectPt.y, rectPt.width, rectPt.height) ||
      PdfKitService.rectsOverlap(cx, cyFlipped, cw, ch, rectPt.x, rectPt.y, rectPt.width, rectPt.height)
    );
  }

  private static graphicsObjectOverlapsRect(
    obj: pdfService.GraphicsObject,
    rectPt: NormalizedRectPt,
    pageH: number
  ): boolean {
    // 1. Check per-character bounding boxes on TextObject so runs starting left of rectPt.x are caught
    if (obj.type === pdfService.GraphicsObjectType.OBJECT_TEXT) {
      const textObj: pdfService.TextObject = obj as pdfService.TextObject;
      const charRects: Array<pdfService.PdfRect> | undefined = textObj.charRects;
      if (charRects && charRects.length > 0) {
        for (let i = 0; i < charRects.length; i++) {
          if (PdfKitService.pdfRectOverlapsRectPt(charRects[i], rectPt, pageH)) {
            return true;
          }
        }
      }
    }

    // 2. Check clipRect if available
    const clip: pdfService.PdfRect = obj.clipRect;
    if (clip && (clip.right > clip.left || clip.top !== clip.bottom)) {
      if (PdfKitService.pdfRectOverlapsRectPt(clip, rectPt, pageH)) {
        return true;
      }
    }

    // 3. Fallback anchor check in both top-down and PDF bottom-up coordinates
    const ox: number = obj.x;
    const oyTopDown: number = obj.y;
    const oyBottomUp: number = Math.max(0, pageH - obj.y);
    const hitTopDown: boolean =
      ox >= rectPt.x - 12 &&
      ox <= rectPt.x + rectPt.width + 12 &&
      oyTopDown >= rectPt.y - 12 &&
      oyTopDown <= rectPt.y + rectPt.height + 12;
    const hitBottomUp: boolean =
      ox >= rectPt.x - 12 &&
      ox <= rectPt.x + rectPt.width + 12 &&
      oyBottomUp >= rectPt.y - 12 &&
      oyBottomUp <= rectPt.y + rectPt.height + 12;
    return hitTopDown || hitBottomUp;
  }

  /**
   * API 20-26 guarded text extraction:
   * `PdfPage.getTextContent()` is only available starting at API 23.
   * For API 20-22, falls back to GraphicsObject TextObject inspection + optional Vision OCR.
   */
  static async extractPageTextGuarded(
    page: pdfService.PdfPage,
    privacyAccepted: boolean
  ): Promise<string> {
    if (deviceInfo.sdkApiVersion >= 23) {
      try {
        return page.getTextContent() || '';
      } catch (e) {
        hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'getTextContent fallback: %{public}s',
          e instanceof Error ? e.message : 'unknown');
      }
    }

    // API 20-22 fallback: read TextObject entries via getGraphicsObjects()
    const chunks: string[] = [];
    try {
      const objs: Array<pdfService.GraphicsObject> = page.getGraphicsObjects();
      for (let i = 0; i < objs.length; i++) {
        const obj: pdfService.GraphicsObject = objs[i];
        if (obj.type === pdfService.GraphicsObjectType.OBJECT_TEXT) {
          const textObj: pdfService.TextObject = obj as pdfService.TextObject;
          if (textObj.text && textObj.text.trim().length > 0) {
            chunks.push(textObj.text.trim());
          }
        }
      }
    } catch (_e) {
      // Ignore graphics inspection error
    }

    if (chunks.length > 0) {
      return chunks.join('\n');
    }

    if (privacyAccepted) {
      let pm: image.PixelMap | null = null;
      try {
        pm = page.getPagePixelMap();
        const ocrLines: TextOcrLine[] = await VisionOcrService.recognizePixelMapLines(pm, true);
        return ocrLines.map((l: TextOcrLine): string => l.text).join('\n');
      } catch (_e) {
        return '';
      } finally {
        if (pm) {
          pm.release().catch((): void => {});
        }
      }
    }

    return '';
  }

  private static async extractRemainingTextInRects(
    doc: pdfService.PdfDocument,
    page: pdfService.PdfPage,
    pageIndex: number,
    rectsPt: NormalizedRectPt[],
    pageH: number,
    deletedTokens: string[]
  ): Promise<string[]> {
    const remaining: string[] = [];
    let objs: Array<pdfService.GraphicsObject> = [];
    try {
      objs = page.getGraphicsObjects();
    } catch (_e) {
      objs = [];
    }

    let fullPageText: string = '';
    if (deviceInfo.sdkApiVersion >= 23) {
      try {
        fullPageText = page.getTextContent() || '';
      } catch (_e) {
        fullPageText = '';
      }
    }

    for (let r = 0; r < rectsPt.length; r++) {
      const rect: NormalizedRectPt = rectsPt[r];
      let hitText: string = '';
      for (let i = 0; i < objs.length; i++) {
        const obj: pdfService.GraphicsObject = objs[i];
        if (
          obj.type === pdfService.GraphicsObjectType.OBJECT_TEXT &&
          PdfKitService.graphicsObjectOverlapsRect(obj, rect, pageH)
        ) {
          const textObj: pdfService.TextObject = obj as pdfService.TextObject;
          if (textObj.text) {
            hitText += textObj.text;
          }
        }
      }

      // Cross-check deleted tokens against API 23+ getTextContent() or searchKey()
      if (hitText.length === 0 && deletedTokens.length > 0) {
        for (let t = 0; t < deletedTokens.length; t++) {
          const tok: string = deletedTokens[t].trim();
          if (tok.length < 2) {
            continue;
          }
          if (deviceInfo.sdkApiVersion >= 23 && fullPageText.includes(tok)) {
            hitText += tok;
            break;
          }
          if (deviceInfo.sdkApiVersion < 23) {
            let foundOnPage: boolean = false;
            try {
              await doc.searchKey(
                tok,
                (results: pdfService.SearchResultData[]): boolean => {
                  if (results && results.length > 0) {
                    foundOnPage = true;
                  }
                  return true;
                },
                { startIndex: pageIndex, endIndex: pageIndex }
              );
            } catch (_e) {}
            if (foundOnPage) {
              hitText += tok;
              break;
            }
          }
        }
      }

      remaining.push(hitText);
    }
    return remaining;
  }

  private static resolveSolidColorChannels(context: common.Context): RgbaChannels {
    const argb: number = context.resourceManager.getColorSync($r('app.color.redact_obsidian').id);
    return {
      a: (argb >>> 24) & 0xff,
      r: (argb >> 16) & 0xff,
      g: (argb >> 8) & 0xff,
      b: argb & 0xff
    };
  }

  private static async createSolidMaskImageFile(
    context: common.Context,
    filePath: string
  ): Promise<boolean> {
    const rgba: RgbaChannels = PdfKitService.resolveSolidColorChannels(context);
    const width: number = 8;
    const height: number = 8;
    const buf: ArrayBuffer = new ArrayBuffer(width * height * 4);
    const view: Uint8Array = new Uint8Array(buf);
    for (let i = 0; i < width * height; i++) {
      const idx: number = i * 4;
      view[idx] = rgba.r;
      view[idx + 1] = rgba.g;
      view[idx + 2] = rgba.b;
      view[idx + 3] = 255;
    }
    let pm: image.PixelMap | null = null;
    let packer: image.ImagePacker | null = null;
    try {
      pm = await image.createPixelMap(buf, {
        editable: true,
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        size: { width: width, height: height }
      });
      packer = image.createImagePacker();
      const pngData: ArrayBuffer = await packer.packToData(pm, { format: 'image/png', quality: 100 });
      PdfKitService.writeSandboxBytes(filePath, new Uint8Array(pngData));
      return true;
    } catch (e) {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'createSolidMaskImageFile failed: %{public}s',
        e instanceof Error ? e.message : 'unknown');
      return false;
    } finally {
      if (packer) packer.release().catch((): void => {});
      if (pm) pm.release().catch((): void => {});
    }
  }

  private static compressionQuality(preset: CompressionPreset): number {
    if (preset === 'high_archive') {
      return 92;
    }
    if (preset === 'extreme') {
      return 52;
    }
    return 76;
  }

  private static async rasterizeAndBurnPage(
    context: common.Context,
    doc: pdfService.PdfDocument,
    pageIndex: number,
    pageW: number,
    pageH: number,
    rectsNorm: RedactRect[],
    preset: CompressionPreset,
    tempImgPath: string
  ): Promise<boolean> {
    let page: pdfService.PdfPage | null = null;
    let rawPm: image.PixelMap | null = null;
    let editablePm: image.PixelMap | null = null;
    let packer: image.ImagePacker | null = null;
    let imgSrc: image.ImageSource | null = null;
    let tmpPngPacker: image.ImagePacker | null = null;

    try {
      page = doc.getPage(pageIndex);
      rawPm = page.getPagePixelMap();
      const info: image.ImageInfo = await rawPm.getImageInfo();
      const w: number = info.size.width;
      const h: number = info.size.height;
      if (w <= 0 || h <= 0) {
        return false;
      }

      tmpPngPacker = image.createImagePacker();
      const pngBuf: ArrayBuffer = await tmpPngPacker.packToData(rawPm, { format: 'image/png', quality: 100 });
      imgSrc = image.createImageSource(pngBuf);
      editablePm = await imgSrc.createPixelMap({
        editable: true,
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      });

      const pixelBuf: ArrayBuffer = new ArrayBuffer(w * h * 4);
      await editablePm.readPixelsToBuffer(pixelBuf);
      const view: Uint8Array = new Uint8Array(pixelBuf);
      const solidColor: RgbaChannels = PdfKitService.resolveSolidColorChannels(context);
      const pageRects: RedactRect[] = rectsNorm.map((r: RedactRect): RedactRect => ({
        pageIndex: 0,
        x: r.x,
        y: r.y,
        width: r.width,
        height: r.height
      }));
      ImageRedactService.burnRectsIntoRgbaBuffer(view, w, h, pageRects, 'solid', solidColor);
      await editablePm.writeBufferToPixels(pixelBuf);

      packer = image.createImagePacker();
      const jpgBuf: ArrayBuffer = await packer.packToData(editablePm, {
        format: 'image/jpeg',
        quality: PdfKitService.compressionQuality(preset)
      });
      PdfKitService.writeSandboxBytes(tempImgPath, new Uint8Array(jpgBuf));

      const newPage: pdfService.PdfPage = doc.insertBlankPage(pageIndex, pageW, pageH);
      newPage.addImageObject(tempImgPath, 0, 0, pageW, pageH);
      newPage.release();
      page.release();
      page = null;
      doc.deletePage(pageIndex + 1, 1);
      return true;
    } catch (e) {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'rasterizeAndBurnPage failed: %{public}s',
        e instanceof Error ? e.message : 'unknown');
      return false;
    } finally {
      if (tmpPngPacker) tmpPngPacker.release().catch((): void => {});
      if (packer) packer.release().catch((): void => {});
      if (imgSrc) imgSrc.release().catch((): void => {});
      if (editablePm) editablePm.release().catch((): void => {});
      if (rawPm) rawPm.release().catch((): void => {});
      if (page) {
        try {
          page.release();
        } catch (_e) {}
      }
    }
  }

  static async loadPdfSummary(context: common.Context, docUri: string): Promise<PdfDocumentSummary> {
    if (!PdfKitService.isPdfKitAvailable() || docUri.length === 0) {
      return { pageCount: 0, widthPt: 595, heightPt: 842, title: '' };
    }
    const workPath: string = `${context.cacheDir}/pdf_info_${Date.now()}.pdf`;
    const doc: pdfService.PdfDocument = new pdfService.PdfDocument();
    try {
      await PdfKitService.copyUriToSandbox(docUri, workPath);
      const parseRes: pdfService.ParseResult = doc.loadDocument(workPath);
      if (parseRes !== pdfService.ParseResult.PARSE_SUCCESS) {
        return { pageCount: 0, widthPt: 595, heightPt: 842, title: '' };
      }
      const pageCount: number = doc.getPageCount();
      let widthPt: number = 595;
      let heightPt: number = 842;
      if (pageCount > 0) {
        const page: pdfService.PdfPage = doc.getPage(0);
        widthPt = page.getWidth();
        heightPt = page.getHeight();
        page.release();
      }
      const meta: pdfService.Metadata = doc.getMetadata();
      return {
        pageCount: pageCount,
        widthPt: widthPt,
        heightPt: heightPt,
        title: meta && meta.title ? meta.title : ''
      };
    } catch (e) {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'loadPdfSummary failed: %{public}s',
        e instanceof Error ? e.message : 'unknown');
      return { pageCount: 0, widthPt: 595, heightPt: 842, title: '' };
    } finally {
      try {
        doc.releaseDocument();
      } catch (_e) {}
      PdfKitService.removeFileQuiet(workPath);
    }
  }

  static async loadMultiPdfPageCounts(
    context: common.Context,
    docUris: string[]
  ): Promise<MultiPdfSummary> {
    if (!PdfKitService.isPdfKitAvailable() || docUris.length === 0) {
      return { totalPages: 0, pageCounts: [], totalBytes: 0, title: '' };
    }
    const pageCounts: number[] = [];
    let totalPages: number = 0;
    let totalBytes: number = 0;
    let firstTitle: string = '';

    for (let i = 0; i < docUris.length; i++) {
      const uri: string = docUris[i];
      const workPath: string = `${context.cacheDir}/pdf_multi_${Date.now()}_${i}.pdf`;
      const doc: pdfService.PdfDocument = new pdfService.PdfDocument();
      try {
        const copiedBytes: number = await PdfKitService.copyUriToSandbox(uri, workPath);
        totalBytes += copiedBytes;
        if (doc.loadDocument(workPath) === pdfService.ParseResult.PARSE_SUCCESS) {
          const cnt: number = Math.max(0, doc.getPageCount());
          pageCounts.push(cnt);
          totalPages += cnt;
          if (i === 0) {
            const meta: pdfService.Metadata = doc.getMetadata();
            if (meta && meta.title) {
              firstTitle = meta.title;
            }
          }
        } else {
          pageCounts.push(0);
        }
      } catch (_e) {
        pageCounts.push(0);
      } finally {
        try {
          doc.releaseDocument();
        } catch (_e) {}
        PdfKitService.removeFileQuiet(workPath);
      }
    }

    return {
      totalPages: totalPages,
      pageCounts: pageCounts,
      totalBytes: totalBytes,
      title: firstTitle
    };
  }

  static async renderPagePreview(
    context: common.Context,
    docUri: string,
    pageIndex: number
  ): Promise<image.PixelMap | null> {
    if (!PdfKitService.isPdfKitAvailable() || docUri.length === 0) {
      return null;
    }
    const workPath: string = `${context.cacheDir}/pdf_preview_${Date.now()}.pdf`;
    const doc: pdfService.PdfDocument = new pdfService.PdfDocument();
    try {
      await PdfKitService.copyUriToSandbox(docUri, workPath);
      const parseRes: pdfService.ParseResult = doc.loadDocument(workPath);
      if (parseRes !== pdfService.ParseResult.PARSE_SUCCESS) {
        return null;
      }
      const count: number = doc.getPageCount();
      if (pageIndex < 0 || pageIndex >= count) {
        return null;
      }
      const page: pdfService.PdfPage = doc.getPage(pageIndex);
      const pm: image.PixelMap = page.getPagePixelMap();
      page.release();
      return pm;
    } catch (e) {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'renderPagePreview failed: %{public}s',
        e instanceof Error ? e.message : 'unknown');
      return null;
    } finally {
      try {
        doc.releaseDocument();
      } catch (_e) {}
      PdfKitService.removeFileQuiet(workPath);
    }
  }

  static async renderMultiPdfPage(
    context: common.Context,
    docUris: string[],
    globalPageIndex: number,
    cachedCounts?: number[]
  ): Promise<image.PixelMap | null> {
    if (docUris.length === 0 || globalPageIndex < 0) {
      return null;
    }
    if (docUris.length === 1) {
      return await PdfKitService.renderPagePreview(context, docUris[0], globalPageIndex);
    }
    const counts: number[] =
      cachedCounts && cachedCounts.length === docUris.length
        ? cachedCounts
        : (await PdfKitService.loadMultiPdfPageCounts(context, docUris)).pageCounts;

    let offset: number = 0;
    for (let i = 0; i < docUris.length; i++) {
      const cnt: number = counts[i] || 0;
      if (globalPageIndex < offset + cnt) {
        return await PdfKitService.renderPagePreview(context, docUris[i], globalPageIndex - offset);
      }
      offset += cnt;
    }
    return null;
  }

  static async searchKeywordInPdf(
    context: common.Context,
    docUri: string,
    keyword: string
  ): Promise<RedactRect[]> {
    const query: string = keyword.trim();
    if (!PdfKitService.isPdfKitAvailable() || docUri.length === 0 || query.length === 0) {
      return [];
    }
    const workPath: string = `${context.cacheDir}/pdf_search_${Date.now()}.pdf`;
    const doc: pdfService.PdfDocument = new pdfService.PdfDocument();
    const hits: RedactRect[] = [];
    try {
      await PdfKitService.copyUriToSandbox(docUri, workPath);
      const parseRes: pdfService.ParseResult = doc.loadDocument(workPath);
      if (parseRes !== pdfService.ParseResult.PARSE_SUCCESS) {
        return [];
      }
      const pageCount: number = doc.getPageCount();
      const pageDims: Map<number, [number, number]> = new Map();
      for (let i = 0; i < pageCount; i++) {
        const page: pdfService.PdfPage = doc.getPage(i);
        pageDims.set(i, [page.getWidth(), page.getHeight()]);
        page.release();
      }
      await doc.searchKey(query, (results: pdfService.SearchResultData[]): boolean => {
        for (let i = 0; i < results.length; i++) {
          const res: pdfService.SearchResultData = results[i];
          const dims: [number, number] = pageDims.get(res.pageIndex) || [595, 842];
          const pw: number = Math.max(1, dims[0]);
          const ph: number = Math.max(1, dims[1]);
          const rects: pdfService.PdfRect[] = res.rects || [];
          for (let r = 0; r < rects.length; r++) {
            const pr: pdfService.PdfRect = rects[r];
            const left: number = Math.min(pr.left, pr.right);
            const right: number = Math.max(pr.left, pr.right);
            // Handle PDF bottom-up Y coordinates (pr.top > pr.bottom) -> top-down [0..1]
            const topFromPageTop: number = pr.top > pr.bottom ? ph - pr.top : pr.top;
            const bottomFromPageTop: number = pr.top > pr.bottom ? ph - pr.bottom : pr.bottom;
            const yTop: number = Math.min(topFromPageTop, bottomFromPageTop);
            const boxHeightPt: number = Math.abs(bottomFromPageTop - topFromPageTop);
            hits.push({
              pageIndex: res.pageIndex,
              x: Math.max(0, Math.min(1, left / pw)),
              y: Math.max(0, Math.min(1, yTop / ph)),
              width: Math.max(0.02, Math.min(1, (right - left) / pw)),
              height: Math.max(0.015, Math.min(1, boxHeightPt / ph))
            });
          }
        }
        return false;
      });
      return hits;
    } catch (e) {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'searchKeywordInPdf failed: %{public}s',
        e instanceof Error ? e.message : 'unknown');
      return [];
    } finally {
      try {
        doc.releaseDocument();
      } catch (_e) {}
      PdfKitService.removeFileQuiet(workPath);
    }
  }

  static async searchKeywordInMultiPdf(
    context: common.Context,
    docUris: string[],
    keyword: string,
    cachedCounts?: number[]
  ): Promise<RedactRect[]> {
    if (docUris.length === 0 || keyword.trim().length === 0) {
      return [];
    }
    if (docUris.length === 1) {
      return await PdfKitService.searchKeywordInPdf(context, docUris[0], keyword);
    }
    const counts: number[] =
      cachedCounts && cachedCounts.length === docUris.length
        ? cachedCounts
        : (await PdfKitService.loadMultiPdfPageCounts(context, docUris)).pageCounts;

    const allHits: RedactRect[] = [];
    let offset: number = 0;
    for (let i = 0; i < docUris.length; i++) {
      const docHits: RedactRect[] = await PdfKitService.searchKeywordInPdf(context, docUris[i], keyword);
      for (let j = 0; j < docHits.length; j++) {
        const h: RedactRect = docHits[j];
        allHits.push({
          pageIndex: h.pageIndex + offset,
          x: h.x,
          y: h.y,
          width: h.width,
          height: h.height
        });
      }
      offset += counts[i] || 0;
    }
    return allHits;
  }

  static async extractAllPdfOcrLines(
    context: common.Context,
    docUri: string,
    privacyAccepted: boolean
  ): Promise<TextOcrLine[]> {
    if (!PdfKitService.isPdfKitAvailable() || docUri.length === 0) {
      return [];
    }
    const workPath: string = `${context.cacheDir}/pdf_ocr_${Date.now()}.pdf`;
    const doc: pdfService.PdfDocument = new pdfService.PdfDocument();
    const collected: TextOcrLine[] = [];
    try {
      await PdfKitService.copyUriToSandbox(docUri, workPath);
      const parseRes: pdfService.ParseResult = doc.loadDocument(workPath);
      if (parseRes !== pdfService.ParseResult.PARSE_SUCCESS) {
        return [];
      }
      const pageCount: number = doc.getPageCount();
      for (let i = 0; i < pageCount; i++) {
        const page: pdfService.PdfPage = doc.getPage(i);
        const text: string = await PdfKitService.extractPageTextGuarded(page, privacyAccepted);
        if (text.trim().length > 0) {
          const splitLines: string[] = text.split(/\r?\n/);
          for (let l = 0; l < splitLines.length; l++) {
            const lineTxt: string = splitLines[l].trim();
            if (lineTxt.length > 0) {
              collected.push({
                text: lineTxt,
                left: 0,
                top: l * 28,
                width: 500,
                height: 24
              });
            }
          }
        } else if (privacyAccepted) {
          let pm: image.PixelMap | null = null;
          try {
            pm = page.getPagePixelMap();
            const ocrLines: TextOcrLine[] = await VisionOcrService.recognizePixelMapLines(pm, true);
            for (let l = 0; l < ocrLines.length; l++) {
              collected.push(ocrLines[l]);
            }
          } finally {
            if (pm) {
              pm.release().catch((): void => {});
            }
          }
        }
        page.release();
      }
      return collected;
    } catch (e) {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'extractAllPdfOcrLines failed: %{public}s',
        e instanceof Error ? e.message : 'unknown');
      return [];
    } finally {
      try {
        doc.releaseDocument();
      } catch (_e) {}
      PdfKitService.removeFileQuiet(workPath);
    }
  }

  private static applyPageOrderAndRemapRects(
    doc: pdfService.PdfDocument,
    originalTotalPages: number,
    rects: RedactRect[],
    pageOrder?: number[]
  ): PageReorderResult {
    if (!pageOrder || pageOrder.length === 0) {
      return { pageCount: originalTotalPages, remappedRects: rects.slice() };
    }

    const effectiveOrder: number[] = [];
    for (let i = 0; i < pageOrder.length; i++) {
      const idx: number = pageOrder[i];
      if (idx >= 0 && idx < originalTotalPages && !effectiveOrder.includes(idx)) {
        effectiveOrder.push(idx);
      }
    }
    if (effectiveOrder.length === 0) {
      return { pageCount: 0, remappedRects: [] };
    }

    // Track original indices remaining in doc
    const currentIndices: number[] = [];
    for (let i = 0; i < originalTotalPages; i++) {
      currentIndices.push(i);
    }

    // 1. Delete pages excluded from effectiveOrder in descending order
    for (let i = originalTotalPages - 1; i >= 0; i--) {
      if (!effectiveOrder.includes(i)) {
        doc.deletePage(i, 1);
        currentIndices.splice(i, 1);
      }
    }

    // 2. Reorder remaining pages to match effectiveOrder
    for (let targetPos = 0; targetPos < effectiveOrder.length; targetPos++) {
      const wantedOrigIdx: number = effectiveOrder[targetPos];
      const curPos: number = currentIndices.indexOf(wantedOrigIdx);
      if (curPos >= 0 && curPos !== targetPos) {
        const moved: boolean = doc.movePage(curPos, targetPos);
        if (moved) {
          currentIndices.splice(curPos, 1);
          currentIndices.splice(targetPos, 0, wantedOrigIdx);
        }
      }
    }

    // 3. Remap RedactRect.pageIndex from original index -> new index in currentIndices
    const origToNew: Map<number, number> = new Map();
    for (let newIdx = 0; newIdx < currentIndices.length; newIdx++) {
      origToNew.set(currentIndices[newIdx], newIdx);
    }

    const remappedRects: RedactRect[] = [];
    for (let i = 0; i < rects.length; i++) {
      const r: RedactRect = rects[i];
      const mappedPage: number | undefined = origToNew.get(r.pageIndex);
      if (mappedPage !== undefined) {
        remappedRects.push({
          pageIndex: mappedPage,
          x: r.x,
          y: r.y,
          width: r.width,
          height: r.height
        });
      }
    }

    return { pageCount: currentIndices.length, remappedRects: remappedRects };
  }

  static async mergeAndErase(
    context: common.Context,
    docUris: string[],
    rects: RedactRect[],
    preset: CompressionPreset,
    pageOrder?: number[]
  ): Promise<PdfEraseOutput> {
    if (!PdfKitService.isPdfKitAvailable() || docUris.length === 0) {
      return emptyEraseOutput();
    }

    const tempPaths: string[] = [];
    const stamp: number = Date.now();
    const outDir: string = `${context.filesDir}/vault`;
    PdfKitService.ensureDir(outDir);
    const workOutPath: string = `${context.cacheDir}/pdf_work_${stamp}.pdf`;
    const maskPngPath: string = `${context.cacheDir}/pdf_mask_${stamp}.png`;
    const finalPath: string = `${outDir}/sanitized_${stamp}.pdf`;

    const primaryDoc: pdfService.PdfDocument = new pdfService.PdfDocument();
    const usedRasterFallbackPages: number[] = [];
    const regionTexts: string[] = [];

    try {
      for (let i = 0; i < docUris.length; i++) {
        const tmpIn: string = `${context.cacheDir}/pdf_in_${stamp}_${i}.pdf`;
        await PdfKitService.copyUriToSandbox(docUris[i], tmpIn);
        tempPaths.push(tmpIn);
      }

      const loadRes: pdfService.ParseResult = primaryDoc.loadDocument(tempPaths[0]);
      if (loadRes !== pdfService.ParseResult.PARSE_SUCCESS) {
        return emptyEraseOutput();
      }

      // Merge remaining PDF documents
      for (let i = 1; i < tempPaths.length; i++) {
        const extraDoc: pdfService.PdfDocument = new pdfService.PdfDocument();
        try {
          const extraRes: pdfService.ParseResult = extraDoc.loadDocument(tempPaths[i]);
          if (extraRes === pdfService.ParseResult.PARSE_SUCCESS) {
            const extraCount: number = extraDoc.getPageCount();
            if (extraCount > 0) {
              primaryDoc.insertPageFromDocument(
                extraDoc,
                0,
                extraCount,
                primaryDoc.getPageCount()
              );
            }
          }
        } finally {
          try {
            extraDoc.releaseDocument();
          } catch (_e) {}
        }
      }

      const rawTotalPages: number = primaryDoc.getPageCount();
      if (rawTotalPages <= 0) {
        return emptyEraseOutput();
      }

      const ordered: PageReorderResult = PdfKitService.applyPageOrderAndRemapRects(
        primaryDoc,
        rawTotalPages,
        rects,
        pageOrder
      );
      const totalPages: number = ordered.pageCount;
      const effectiveRects: RedactRect[] = ordered.remappedRects;
      if (totalPages <= 0) {
        return emptyEraseOutput();
      }

      const maskReady: boolean = await PdfKitService.createSolidMaskImageFile(context, maskPngPath);

      for (let p = 0; p < totalPages; p++) {
        const pageRects: RedactRect[] = effectiveRects.filter(
          (r: RedactRect): boolean => r.pageIndex === p
        );
        if (pageRects.length === 0) {
          continue;
        }
        const page: pdfService.PdfPage = primaryDoc.getPage(p);
        const pageW: number = page.getWidth();
        const pageH: number = page.getHeight();
        const rectsPt: NormalizedRectPt[] = pageRects.map((r: RedactRect): NormalizedRectPt =>
          PdfKitService.toPtRect(r, pageW, pageH)
        );
        const rectsNorm: RedactRect[] = pageRects.map((r: RedactRect): RedactRect =>
          PdfKitService.toNormalizedRect(r, pageW, pageH)
        );

        let hadNonTextOverlap: boolean = false;
        const deletedTokens: string[] = [];
        try {
          const objs: Array<pdfService.GraphicsObject> = page.getGraphicsObjects();
          for (let oi = 0; oi < objs.length; oi++) {
            const obj: pdfService.GraphicsObject = objs[oi];
            for (let ri = 0; ri < rectsPt.length; ri++) {
              if (PdfKitService.graphicsObjectOverlapsRect(obj, rectsPt[ri], pageH)) {
                if (obj.type === pdfService.GraphicsObjectType.OBJECT_TEXT) {
                  const textObj: pdfService.TextObject = obj as pdfService.TextObject;
                  if (textObj.text) {
                    deletedTokens.push(textObj.text);
                  }
                  page.deleteGraphicsObject(obj);
                } else {
                  hadNonTextOverlap = true;
                }
                break;
              }
            }
          }
        } catch (e) {
          hadNonTextOverlap = true;
          hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'deleteGraphicsObject fallback: %{public}s',
            e instanceof Error ? e.message : 'unknown');
        }

        const remainingAfterDelete: string[] = await PdfKitService.extractRemainingTextInRects(
          primaryDoc,
          page,
          p,
          rectsPt,
          pageH,
          deletedTokens
        );
        const hasResidualText: boolean = remainingAfterDelete.some(
          (s: string): boolean => s.trim().length > 0
        );
        page.release();

        if (hasResidualText || hadNonTextOverlap) {
          const tempImgPath: string = `${context.cacheDir}/pdf_raster_${stamp}_${p}.jpg`;
          tempPaths.push(tempImgPath);
          const replaced: boolean = await PdfKitService.rasterizeAndBurnPage(
            context,
            primaryDoc,
            p,
            pageW,
            pageH,
            rectsNorm,
            preset,
            tempImgPath
          );
          if (replaced) {
            usedRasterFallbackPages.push(p);
            for (let ri = 0; ri < pageRects.length; ri++) {
              regionTexts.push('');
            }
            continue;
          }
          // Raster fallback failed while residual text or non-text object remained -> fail closed
          return emptyEraseOutput();
        }

        // Vector deletion succeeded cleanly: stamp opaque redact_obsidian visual mask over empty area
        if (maskReady) {
          const cleanPage: pdfService.PdfPage = primaryDoc.getPage(p);
          for (let ri = 0; ri < rectsPt.length; ri++) {
            const rp: NormalizedRectPt = rectsPt[ri];
            const pdfY: number = Math.max(0, pageH - rp.y - rp.height);
            cleanPage.addImageObject(maskPngPath, rp.x, pdfY, rp.width, rp.height);
          }
          cleanPage.release();
        }
        for (let ri = 0; ri < remainingAfterDelete.length; ri++) {
          regionTexts.push(remainingAfterDelete[ri]);
        }
      }

      const savedPrimary: boolean = primaryDoc.saveDocument(workOutPath);
      primaryDoc.releaseDocument();
      if (!savedPrimary) {
        hilog.error(AppConstants.HILOG_DOMAIN, TAG, 'primaryDoc.saveDocument returned false');
        return emptyEraseOutput();
      }

      let rawBytes: Uint8Array = PdfKitService.readSandboxBytes(workOutPath);
      if (rawBytes.length === 0) {
        return emptyEraseOutput();
      }
      let stripRes: PdfStripResult = stripPdfBytesMetadata(rawBytes);

      // Rebuild document cleanly if compressed streams (/ObjStm /XRef /FlateDecode) still exist
      if (stripRes.report.requiresPdfRebuild) {
        const rebuildDoc: pdfService.PdfDocument = new pdfService.PdfDocument();
        const checkDoc: pdfService.PdfDocument = new pdfService.PdfDocument();
        const rebuiltPath: string = `${context.cacheDir}/pdf_rebuilt_${stamp}.pdf`;
        tempPaths.push(rebuiltPath);
        let rebuildSucceeded: boolean = false;
        try {
          if (checkDoc.loadDocument(workOutPath) === pdfService.ParseResult.PARSE_SUCCESS) {
            const count: number = checkDoc.getPageCount();
            if (count > 0) {
              const firstPage: pdfService.PdfPage = checkDoc.getPage(0);
              const fw: number = firstPage.getWidth();
              const fh: number = firstPage.getHeight();
              firstPage.release();
              if (rebuildDoc.createDocument(fw, fh)) {
                for (let pi = 0; pi < count; pi++) {
                  const srcPage: pdfService.PdfPage = checkDoc.getPage(pi);
                  const pw: number = srcPage.getWidth();
                  const ph: number = srcPage.getHeight();
                  const pm: image.PixelMap = srcPage.getPagePixelMap();
                  srcPage.release();
                  const pageJpg: string = `${context.cacheDir}/pdf_rb_${stamp}_${pi}.jpg`;
                  tempPaths.push(pageJpg);
                  const packer: image.ImagePacker = image.createImagePacker();
                  try {
                    const jpgArr: ArrayBuffer = await packer.packToData(pm, {
                      format: 'image/jpeg',
                      quality: PdfKitService.compressionQuality(preset)
                    });
                    PdfKitService.writeSandboxBytes(pageJpg, new Uint8Array(jpgArr));
                    const targetPage: pdfService.PdfPage =
                      pi === 0 ? rebuildDoc.getPage(0) : rebuildDoc.insertBlankPage(pi, pw, ph);
                    targetPage.addImageObject(pageJpg, 0, 0, pw, ph);
                    targetPage.release();
                  } finally {
                    packer.release().catch((): void => {});
                    pm.release().catch((): void => {});
                  }
                }
                if (rebuildDoc.saveDocument(rebuiltPath)) {
                  rawBytes = PdfKitService.readSandboxBytes(rebuiltPath);
                  if (rawBytes.length > 0) {
                    stripRes = stripPdfBytesMetadata(rawBytes);
                    rebuildSucceeded = true;
                  }
                }
              }
            }
          }
        } catch (rbErr) {
          hilog.error(AppConstants.HILOG_DOMAIN, TAG, 'PDF rebuild failed: %{public}s',
            rbErr instanceof Error ? rbErr.message : 'unknown');
        } finally {
          try {
            checkDoc.releaseDocument();
          } catch (_e) {}
          try {
            rebuildDoc.releaseDocument();
          } catch (_e) {}
        }
        if (!rebuildSucceeded) {
          return emptyEraseOutput();
        }
      }

      if (stripRes.bytes.length === 0) {
        return emptyEraseOutput();
      }
      PdfKitService.writeSandboxBytes(finalPath, stripRes.bytes);

      return {
        pdfBytes: stripRes.bytes,
        pageCount: totalPages,
        regionTexts: regionTexts,
        usedRasterFallbackPages: usedRasterFallbackPages,
        outputUri: fileUri.getUriFromPath(finalPath)
      };
    } catch (e) {
      hilog.error(AppConstants.HILOG_DOMAIN, TAG, 'mergeAndErase failed: %{public}s',
        e instanceof Error ? e.message : 'unknown');
      return emptyEraseOutput();
    } finally {
      try {
        primaryDoc.releaseDocument();
      } catch (_e) {}
      PdfKitService.removeFileQuiet(workOutPath);
      PdfKitService.removeFileQuiet(maskPngPath);
      for (let i = 0; i < tempPaths.length; i++) {
        PdfKitService.removeFileQuiet(tempPaths[i]);
      }
    }
  }
}

export class PdfKitBackend implements IPdfBackend {
  private getContextFn: () => common.Context | null;

  constructor(getContextFn: () => common.Context | null) {
    this.getContextFn = getContextFn;
  }

  async mergeAndErase(
    docUris: string[],
    rects: RedactRect[],
    preset: CompressionPreset,
    pageOrder?: number[]
  ): Promise<PdfEraseOutput> {
    const ctx: common.Context | null = this.getContextFn();
    if (!ctx) {
      return emptyEraseOutput();
    }
    return await PdfKitService.mergeAndErase(ctx, docUris, rects, preset, pageOrder);
  }
}
