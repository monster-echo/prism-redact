import { common } from '@kit.AbilityKit';
import { faceDetector, textRecognition } from '@kit.CoreVisionKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { BoundingBox, TextOcrLine } from '../core/PiiDetector';
import { IVisionBackend } from '../core/VaultOrchestrator';

const TAG: string = 'VisionOcrService';

export class VisionOcrService {
  static isTextRecognitionAvailable(): boolean {
    try {
      return canIUse('SystemCapability.AI.OCR.TextRecognition');
    } catch (_e) {
      return false;
    }
  }

  static isFaceDetectorAvailable(): boolean {
    try {
      return canIUse('SystemCapability.AI.Face.Detector');
    } catch (_e) {
      return false;
    }
  }

  private static async decodeRgbaPixelMap(sourceUri: string, bytes?: Uint8Array): Promise<image.PixelMap | null> {
    let imageSource: image.ImageSource | null = null;
    let openedFd: number = -1;
    try {
      if (bytes && bytes.length > 0) {
        const copyBuf: ArrayBuffer = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
        imageSource = image.createImageSource(copyBuf);
      } else if (sourceUri.length > 0) {
        const file: fs.File = fs.openSync(sourceUri, fs.OpenMode.READ_ONLY);
        openedFd = file.fd;
        imageSource = image.createImageSource(openedFd);
      } else {
        return null;
      }

      const decodeOpts: image.DecodingOptions = {
        editable: false,
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      };
      return await imageSource.createPixelMap(decodeOpts);
    } catch (e) {
      const msg: string = e instanceof Error ? e.message : 'decode failed';
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'decodeRgbaPixelMap failed: %{public}s', msg);
      return null;
    } finally {
      if (imageSource) {
        imageSource.release().catch((): void => {});
      }
      if (openedFd >= 0) {
        try {
          fs.closeSync(openedFd);
        } catch (_e) {
          // Ignore close error
        }
      }
    }
  }

  private static boxFromPoints(points: Array<textRecognition.PixelPoint>): BoundingBox {
    if (!points || points.length === 0) {
      return { left: 0, top: 0, width: 0, height: 0 };
    }
    let minX: number = points[0].x;
    let minY: number = points[0].y;
    let maxX: number = points[0].x;
    let maxY: number = points[0].y;
    for (let i = 1; i < points.length; i++) {
      const pt: textRecognition.PixelPoint = points[i];
      if (pt.x < minX) minX = pt.x;
      if (pt.y < minY) minY = pt.y;
      if (pt.x > maxX) maxX = pt.x;
      if (pt.y > maxY) maxY = pt.y;
    }
    return {
      left: Math.max(0, minX),
      top: Math.max(0, minY),
      width: Math.max(1, maxX - minX),
      height: Math.max(1, maxY - minY)
    };
  }

  static async recognizePixelMapLines(
    pixelMap: image.PixelMap,
    privacyAccepted: boolean
  ): Promise<TextOcrLine[]> {
    if (!privacyAccepted || !VisionOcrService.isTextRecognitionAvailable()) {
      return [];
    }
    let initialized: boolean = false;
    try {
      initialized = await textRecognition.init();
      if (!initialized) {
        return [];
      }
      const visionInfo: textRecognition.VisionInfo = { pixelMap: pixelMap };
      const config: textRecognition.TextRecognitionConfiguration = {
        isDirectionDetectionSupported: true
      };
      const res: textRecognition.TextRecognitionResult = await textRecognition.recognizeText(visionInfo, config);
      const out: TextOcrLine[] = [];
      const blocks: Array<textRecognition.TextBlock> = res.blocks || [];
      for (let b = 0; b < blocks.length; b++) {
        const lines: Array<textRecognition.TextLine> = blocks[b].lines || [];
        for (let l = 0; l < lines.length; l++) {
          const line: textRecognition.TextLine = lines[l];
          const val: string = (line.value || '').trim();
          if (val.length === 0) {
            continue;
          }
          const box: BoundingBox = VisionOcrService.boxFromPoints(line.cornerPoints || []);
          out.push({
            text: val,
            left: box.left,
            top: box.top,
            width: box.width,
            height: box.height
          });
        }
      }
      return out;
    } catch (e) {
      const msg: string = e instanceof Error ? e.message : 'ocr unavailable';
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'recognizePixelMapLines fallback: %{public}s', msg);
      return [];
    } finally {
      if (initialized) {
        textRecognition.release().catch((): void => {});
      }
    }
  }

  static async recognizeTextLines(
    _context: common.Context | null,
    sourceUri: string,
    bytes: Uint8Array | undefined,
    privacyAccepted: boolean
  ): Promise<TextOcrLine[]> {
    if (!privacyAccepted || !VisionOcrService.isTextRecognitionAvailable()) {
      return [];
    }
    const pixelMap: image.PixelMap | null = await VisionOcrService.decodeRgbaPixelMap(sourceUri, bytes);
    if (!pixelMap) {
      return [];
    }
    try {
      return await VisionOcrService.recognizePixelMapLines(pixelMap, privacyAccepted);
    } finally {
      pixelMap.release().catch((): void => {});
    }
  }

  static async detectFacesFromPixelMap(
    pixelMap: image.PixelMap,
    privacyAccepted: boolean
  ): Promise<BoundingBox[]> {
    if (!privacyAccepted || !VisionOcrService.isFaceDetectorAvailable()) {
      return [];
    }
    let initialized: boolean = false;
    try {
      initialized = await faceDetector.init();
      if (!initialized) {
        return [];
      }
      const visionInfo: faceDetector.VisionInfo = { pixelMap: pixelMap };
      const faces: Array<faceDetector.Face> = await faceDetector.detect(visionInfo);
      const boxes: BoundingBox[] = [];
      for (let i = 0; i < faces.length; i++) {
        const rect: faceDetector.FaceRectangle = faces[i].rect;
        if (rect && rect.width > 0 && rect.height > 0) {
          boxes.push({
            left: Math.max(0, rect.left),
            top: Math.max(0, rect.top),
            width: rect.width,
            height: rect.height
          });
        }
      }
      return boxes;
    } catch (e) {
      const msg: string = e instanceof Error ? e.message : 'face detect unavailable';
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'detectFacesFromPixelMap fallback: %{public}s', msg);
      return [];
    } finally {
      if (initialized) {
        faceDetector.release().catch((): void => {});
      }
    }
  }

  static async detectFaces(
    _context: common.Context | null,
    sourceUri: string,
    bytes: Uint8Array | undefined,
    privacyAccepted: boolean
  ): Promise<BoundingBox[]> {
    if (!privacyAccepted || !VisionOcrService.isFaceDetectorAvailable()) {
      return [];
    }
    const pixelMap: image.PixelMap | null = await VisionOcrService.decodeRgbaPixelMap(sourceUri, bytes);
    if (!pixelMap) {
      return [];
    }
    try {
      return await VisionOcrService.detectFacesFromPixelMap(pixelMap, privacyAccepted);
    } finally {
      pixelMap.release().catch((): void => {});
    }
  }
}

export class VisionOcrBackend implements IVisionBackend {
  private getContextFn: () => common.Context | null;
  private isPrivacyAcceptedFn: () => boolean;
  private preExtractedMap: Map<string, TextOcrLine[]> = new Map();

  constructor(
    getContextFn: () => common.Context | null,
    isPrivacyAcceptedFn: () => boolean
  ) {
    this.getContextFn = getContextFn;
    this.isPrivacyAcceptedFn = isPrivacyAcceptedFn;
  }

  setPreExtractedLines(sourceUri: string, lines: TextOcrLine[]): void {
    this.preExtractedMap.set(sourceUri, lines.slice());
  }

  clearPreExtractedLines(sourceUri?: string): void {
    if (sourceUri !== undefined) {
      this.preExtractedMap.delete(sourceUri);
    } else {
      this.preExtractedMap.clear();
    }
  }

  async recognizeTextLines(sourceUri: string, bytes?: Uint8Array): Promise<TextOcrLine[]> {
    if (!this.isPrivacyAcceptedFn()) {
      return [];
    }
    const cached: TextOcrLine[] | undefined = this.preExtractedMap.get(sourceUri);
    if (cached !== undefined) {
      this.preExtractedMap.delete(sourceUri);
      return cached;
    }
    return await VisionOcrService.recognizeTextLines(
      this.getContextFn(),
      sourceUri,
      bytes,
      true
    );
  }
}
