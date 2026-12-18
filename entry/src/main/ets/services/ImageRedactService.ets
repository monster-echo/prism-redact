import { common } from '@kit.AbilityKit';
import { LengthMetricsUnit } from '@kit.ArkUI';
import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { Theme } from '../common/Theme';
import { ExifInspectResult, inspectImageMetadata, stripImageMetadata } from '../core/ExifStripper';
import { RedactRect } from '../core/PdfSanitizer';
import { MaskMode, WatermarkPreset } from '../core/VaultModels';
import { IImageBackend, ImageComposeOutput } from '../core/VaultOrchestrator';

export interface LoadedImageData {
  bytes: Uint8Array;
  width: number;
  height: number;
  exif: ExifInspectResult;
}

export interface CropRegion {
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface RgbaChannels {
  r: number;
  g: number;
  b: number;
  a: number;
}

const TAG: string = 'ImageRedactService';

export class ImageRedactService {
  private static ensureVaultDir(context: common.Context): string {
    const dir: string = `${context.filesDir}/vault`;
    try {
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir, true);
      }
    } catch (_e) {
      // Ignore if already exists
    }
    return dir;
  }

  static async readUriBytes(uriOrPath: string): Promise<Uint8Array> {
    const file: fs.File = fs.openSync(uriOrPath, fs.OpenMode.READ_ONLY);
    try {
      const stat: fs.Stat = fs.statSync(file.fd);
      const size: number = Math.max(0, stat.size);
      const buf: ArrayBuffer = new ArrayBuffer(size);
      let offset: number = 0;
      while (offset < size) {
        const readLen: number = fs.readSync(file.fd, buf, { offset: offset, length: size - offset });
        if (readLen <= 0) {
          break;
        }
        offset += readLen;
      }
      return new Uint8Array(buf, 0, offset);
    } finally {
      try {
        fs.closeSync(file.fd);
      } catch (_e) {
        // Ignore close error
      }
    }
  }

  static async loadImageData(uriOrPath: string): Promise<LoadedImageData> {
    const bytes: Uint8Array = await ImageRedactService.readUriBytes(uriOrPath);
    const exif: ExifInspectResult = inspectImageMetadata(bytes);
    let width: number = 0;
    let height: number = 0;
    let source: image.ImageSource | null = null;
    try {
      const copyBuf: ArrayBuffer = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
      source = image.createImageSource(copyBuf);
      const info: image.ImageInfo = await source.getImageInfo();
      width = info.size.width;
      height = info.size.height;
    } catch (e) {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'loadImageData metadata fallback: %{public}s',
        e instanceof Error ? e.message : 'unknown');
    } finally {
      if (source) {
        source.release().catch((): void => {});
      }
    }
    return {
      bytes: bytes,
      width: width,
      height: height,
      exif: exif
    };
  }

  static resolveSolidRgba(context: common.Context, res: Resource): RgbaChannels {
    const argb: number = context.resourceManager.getColorSync(res.id);
    return {
      a: (argb >>> 24) & 0xff,
      r: (argb >> 16) & 0xff,
      g: (argb >> 8) & 0xff,
      b: argb & 0xff
    };
  }

  static burnRectsIntoRgbaBuffer(
    pixels: Uint8Array,
    imgWidth: number,
    imgHeight: number,
    rects: RedactRect[],
    maskMode: MaskMode,
    solidColor: RgbaChannels
  ): void {
    if (imgWidth <= 0 || imgHeight <= 0 || rects.length === 0) {
      return;
    }
    const blockSize: number = Math.max(8, Math.round(Math.min(imgWidth, imgHeight) / 48));

    for (let i = 0; i < rects.length; i++) {
      const r: RedactRect = rects[i];
      if (r.pageIndex !== 0 && r.pageIndex !== -1) {
        continue;
      }
      // Support either normalized [0..1] rects or pixel-space rects
      const isNormalized: boolean = r.width <= 1.0 && r.height <= 1.0 && r.x <= 1.0 && r.y <= 1.0;
      const x0: number = Math.max(0, Math.floor(isNormalized ? r.x * imgWidth : r.x));
      const y0: number = Math.max(0, Math.floor(isNormalized ? r.y * imgHeight : r.y));
      const x1: number = Math.min(imgWidth, Math.ceil(isNormalized ? (r.x + r.width) * imgWidth : r.x + r.width));
      const y1: number = Math.min(imgHeight, Math.ceil(isNormalized ? (r.y + r.height) * imgHeight : r.y + r.height));

      if (x1 <= x0 || y1 <= y0) {
        continue;
      }

      if (maskMode === 'solid') {
        for (let py = y0; py < y1; py++) {
          const rowBase: number = py * imgWidth * 4;
          for (let px = x0; px < x1; px++) {
            const idx: number = rowBase + px * 4;
            pixels[idx] = solidColor.r;
            pixels[idx + 1] = solidColor.g;
            pixels[idx + 2] = solidColor.b;
            pixels[idx + 3] = 255;
          }
        }
      } else {
        for (let by = y0; by < y1; by += blockSize) {
          const byEnd: number = Math.min(y1, by + blockSize);
          for (let bx = x0; bx < x1; bx += blockSize) {
            const bxEnd: number = Math.min(x1, bx + blockSize);
            let sumR: number = 0;
            let sumG: number = 0;
            let sumB: number = 0;
            let count: number = 0;
            for (let py = by; py < byEnd; py++) {
              const rowBase: number = py * imgWidth * 4;
              for (let px = bx; px < bxEnd; px++) {
                const idx: number = rowBase + px * 4;
                sumR += pixels[idx];
                sumG += pixels[idx + 1];
                sumB += pixels[idx + 2];
                count++;
              }
            }
            if (count <= 0) {
              continue;
            }
            const avgR: number = Math.round(sumR / count);
            const avgG: number = Math.round(sumG / count);
            const avgB: number = Math.round(sumB / count);
            for (let py = by; py < byEnd; py++) {
              const rowBase: number = py * imgWidth * 4;
              for (let px = bx; px < bxEnd; px++) {
                const idx: number = rowBase + px * 4;
                pixels[idx] = avgR;
                pixels[idx + 1] = avgG;
                pixels[idx + 2] = avgB;
                pixels[idx + 3] = 255;
              }
            }
          }
        }
      }
    }
  }

  private static applyTiledWatermark(
    context: common.Context,
    pixelMap: image.PixelMap,
    width: number,
    height: number,
    watermark: WatermarkPreset
  ): image.PixelMap {
    const canvas: OffscreenCanvas = new OffscreenCanvas(width, height, LengthMetricsUnit.PX);
    const ctx: OffscreenCanvasRenderingContext2D = canvas.getContext('2d');
    ctx.drawImage(pixelMap, 0, 0, width, height);

    const text: string = watermark.text.trim();
    if (text.length > 0) {
      const fontSizePx: number = Math.max(18, Math.round(Math.min(width, height) / 28));
      const stepX: number = Math.max(fontSizePx * (text.length + 3), 240);
      const stepY: number = Math.max(fontSizePx * 5, 140);
      const diagonal: number = Math.ceil(Math.sqrt(width * width + height * height));

      ctx.save();
      ctx.globalAlpha = Math.max(0.08, Math.min(0.65, watermark.opacity));
      ctx.fillStyle = Theme.resolveOpaqueColor(context, $r('app.color.redact_obsidian'));
      ctx.font = `bold ${fontSizePx}px sans-serif`;
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';

      ctx.translate(width / 2, height / 2);
      ctx.rotate((watermark.angleDeg * Math.PI) / 180);

      for (let y = -diagonal; y <= diagonal; y += stepY) {
        const offsetX: number = (Math.abs(Math.round(y / stepY)) % 2 === 1) ? stepX * 0.5 : 0;
        for (let x = -diagonal; x <= diagonal; x += stepX) {
          ctx.fillText(text, x + offsetX, y);
        }
      }
      ctx.restore();
    }

    return ctx.getPixelMap(0, 0, width, height);
  }

  static async cropImageBytes(
    sourceBytes: Uint8Array,
    crop: CropRegion
  ): Promise<Uint8Array> {
    if (sourceBytes.length === 0 || crop.width <= 1 || crop.height <= 1) {
      return sourceBytes;
    }
    let src: image.ImageSource | null = null;
    let pixelMap: image.PixelMap | null = null;
    let packer: image.ImagePacker | null = null;
    try {
      const copyBuf: ArrayBuffer = sourceBytes.buffer.slice(sourceBytes.byteOffset, sourceBytes.byteOffset + sourceBytes.byteLength);
      src = image.createImageSource(copyBuf);
      const info: image.ImageInfo = await src.getImageInfo();
      const maxW: number = info.size.width;
      const maxH: number = info.size.height;
      const rx: number = Math.max(0, Math.min(maxW - 1, Math.round(crop.x)));
      const ry: number = Math.max(0, Math.min(maxH - 1, Math.round(crop.y)));
      const rw: number = Math.max(1, Math.min(maxW - rx, Math.round(crop.width)));
      const rh: number = Math.max(1, Math.min(maxH - ry, Math.round(crop.height)));

      pixelMap = await src.createPixelMap({
        editable: true,
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888,
        desiredRegion: { x: rx, y: ry, size: { width: rw, height: rh } }
      });
      packer = image.createImagePacker();
      const packed: ArrayBuffer = await packer.packToData(pixelMap, {
        format: 'image/jpeg',
        quality: 94
      });
      return new Uint8Array(packed);
    } catch (e) {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'cropImageBytes failed: %{public}s',
        e instanceof Error ? e.message : 'unknown');
      return sourceBytes;
    } finally {
      if (packer) {
        packer.release().catch((): void => {});
      }
      if (pixelMap) {
        pixelMap.release().catch((): void => {});
      }
      if (src) {
        src.release().catch((): void => {});
      }
    }
  }

  static async composeRedactedImage(
    context: common.Context,
    sourceBytes: Uint8Array,
    rects: RedactRect[],
    watermark: WatermarkPreset | null,
    maskMode: MaskMode = 'solid',
    qualityPercent: number = 90,
    stripExif: boolean = true
  ): Promise<ImageComposeOutput> {
    if (sourceBytes.length === 0) {
      return { outputBytes: new Uint8Array(0), outputUri: '' };
    }

    let source: image.ImageSource | null = null;
    let workingMap: image.PixelMap | null = null;
    let watermarkedMap: image.PixelMap | null = null;
    let packer: image.ImagePacker | null = null;

    try {
      const copyBuf: ArrayBuffer = sourceBytes.buffer.slice(
        sourceBytes.byteOffset,
        sourceBytes.byteOffset + sourceBytes.byteLength
      );
      source = image.createImageSource(copyBuf);
      workingMap = await source.createPixelMap({
        editable: true,
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      });
      const info: image.ImageInfo = await workingMap.getImageInfo();
      const width: number = info.size.width;
      const height: number = info.size.height;

      if (rects.length > 0 && width > 0 && height > 0) {
        const byteCount: number = width * height * 4;
        const pixelBuf: ArrayBuffer = new ArrayBuffer(byteCount);
        await workingMap.readPixelsToBuffer(pixelBuf);
        const pixelView: Uint8Array = new Uint8Array(pixelBuf);
        const solidRgba: RgbaChannels = ImageRedactService.resolveSolidRgba(
          context,
          $r('app.color.redact_obsidian')
        );
        ImageRedactService.burnRectsIntoRgbaBuffer(
          pixelView,
          width,
          height,
          rects,
          maskMode,
          solidRgba
        );
        await workingMap.writeBufferToPixels(pixelBuf);
      }

      let exportMap: image.PixelMap = workingMap;
      if (watermark && watermark.text.trim().length > 0 && width > 0 && height > 0) {
        try {
          watermarkedMap = ImageRedactService.applyTiledWatermark(
            context,
            workingMap,
            width,
            height,
            watermark
          );
          exportMap = watermarkedMap;
        } catch (wmErr) {
          hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'applyTiledWatermark skipped: %{public}s',
            wmErr instanceof Error ? wmErr.message : 'unknown');
        }
      }

      packer = image.createImagePacker();
      const clampedQuality: number = Math.max(40, Math.min(100, Math.round(qualityPercent)));
      const encoded: ArrayBuffer = await packer.packToData(exportMap, {
        format: 'image/jpeg',
        quality: clampedQuality
      });

      let outBytes: Uint8Array = new Uint8Array(encoded);
      if (stripExif) {
        outBytes = stripImageMetadata(outBytes);
      }

      const dir: string = ImageRedactService.ensureVaultDir(context);
      const outPath: string = `${dir}/redacted_${Date.now()}.jpg`;
      const outFile: fs.File = fs.openSync(
        outPath,
        fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC
      );
      try {
        const writeBuf: ArrayBuffer = outBytes.buffer.slice(
          outBytes.byteOffset,
          outBytes.byteOffset + outBytes.byteLength
        );
        fs.writeSync(outFile.fd, writeBuf);
      } finally {
        fs.closeSync(outFile.fd);
      }

      return {
        outputBytes: outBytes,
        outputUri: fileUri.getUriFromPath(outPath)
      };
    } catch (e) {
      hilog.error(AppConstants.HILOG_DOMAIN, TAG, 'composeRedactedImage failed: %{public}s',
        e instanceof Error ? e.message : 'unknown');
      return {
        outputBytes: new Uint8Array(0),
        outputUri: ''
      };
    } finally {
      if (packer) {
        packer.release().catch((): void => {});
      }
      if (watermarkedMap) {
        watermarkedMap.release().catch((): void => {});
      }
      if (workingMap) {
        workingMap.release().catch((): void => {});
      }
      if (source) {
        source.release().catch((): void => {});
      }
    }
  }
}

export class ImageRedactBackend implements IImageBackend {
  private getContextFn: () => common.Context | null;
  private maskMode: MaskMode = 'solid';
  private qualityPercent: number = 90;
  private stripExif: boolean = true;

  constructor(getContextFn: () => common.Context | null) {
    this.getContextFn = getContextFn;
  }

  configure(maskMode: MaskMode, qualityPercent: number, stripExif: boolean): void {
    this.maskMode = maskMode;
    this.qualityPercent = qualityPercent;
    this.stripExif = stripExif;
  }

  async composeRedactedImage(
    sourceBytes: Uint8Array,
    rects: RedactRect[],
    watermark: WatermarkPreset | null
  ): Promise<ImageComposeOutput> {
    const ctx: common.Context | null = this.getContextFn();
    if (!ctx) {
      return { outputBytes: new Uint8Array(0), outputUri: '' };
    }
    return await ImageRedactService.composeRedactedImage(
      ctx,
      sourceBytes,
      rects,
      watermark,
      this.maskMode,
      this.qualityPercent,
      this.stripExif
    );
  }
}
