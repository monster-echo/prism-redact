import { describe, it, expect } from '@ohos/hypium';
import {
  ExifInspectResult,
  inspectImageMetadata,
  stripImageMetadata,
  stripJpegMetadata,
  stripPngMetadata
} from '../main/ets/core/ExifStripper';

function buildTestJpegWithMetadata(): Uint8Array {
  const bytes: number[] = [];
  // SOI: FF D8
  bytes.push(0xff, 0xd8);
  // APP0 JFIF: FF E0 + length(16) + "JFIF\0..."
  bytes.push(0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 1, 1, 0, 0, 1, 0, 1, 0, 0);
  // APP1 EXIF with GPS: FF E1 + length + "Exif\0\0GPSInfo Apple iPhone"
  const app1Payload: number[] = [0x45, 0x78, 0x69, 0x66, 0x00, 0x00, 0x47, 0x50, 0x53, 0x49, 0x6e, 0x66, 0x6f, 0x20, 0x41, 0x70, 0x70, 0x6c, 0x65];
  const app1Len: number = app1Payload.length + 2;
  bytes.push(0xff, 0xe1, (app1Len >> 8) & 0xff, app1Len & 0xff);
  for (let i = 0; i < app1Payload.length; i++) {
    bytes.push(app1Payload[i]);
  }
  // APP13 IPTC: FF ED + length(6) + "IPTC"
  bytes.push(0xff, 0xed, 0x00, 0x06, 0x49, 0x50, 0x54, 0x43);
  // COM: FF FE + length(6) + "NOTE"
  bytes.push(0xff, 0xfe, 0x00, 0x06, 0x4e, 0x4f, 0x54, 0x45);
  // SOF0: FF C0 + length(8) + dummy 6 bytes
  bytes.push(0xff, 0xc0, 0x00, 0x08, 8, 0, 1, 0, 1, 1);
  // SOS: FF DA + length(6) + dummy 4 bytes + scan data + EOI FF D9
  bytes.push(0xff, 0xda, 0x00, 0x06, 1, 1, 0, 0, 0x11, 0x22, 0xff, 0xd9);
  return new Uint8Array(bytes);
}

function makePngChunk(type: string, data: number[]): number[] {
  const len: number = data.length;
  const out: number[] = [
    (len >>> 24) & 0xff,
    (len >>> 16) & 0xff,
    (len >>> 8) & 0xff,
    len & 0xff,
    type.charCodeAt(0),
    type.charCodeAt(1),
    type.charCodeAt(2),
    type.charCodeAt(3)
  ];
  for (let i = 0; i < data.length; i++) {
    out.push(data[i]);
  }
  // 4-byte placeholder CRC
  out.push(0x12, 0x34, 0x56, 0x78);
  return out;
}

function buildTestPngWithMetadata(): Uint8Array {
  const out: number[] = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
  const chunks: number[][] = [
    makePngChunk('IHDR', [0, 0, 0, 1, 0, 0, 0, 1, 8, 6, 0, 0, 0]),
    makePngChunk('eXIf', [0x4d, 0x4d, 0x00, 0x2a, 0x47, 0x50, 0x53]),
    makePngChunk('tEXt', [0x41, 0x75, 0x74, 0x68, 0x6f, 0x72, 0x00, 0x5a, 0x68, 0x61, 0x6e, 0x67]),
    makePngChunk('iTXt', [0x58, 0x4d, 0x50, 0x00, 0x00, 0x00, 0x00, 0x00, 0x3c, 0x78, 0x3e]),
    makePngChunk('IDAT', [0x78, 0x9c, 0x63, 0x60, 0x00, 0x00, 0x00, 0x02, 0x00, 0x01]),
    makePngChunk('IEND', [])
  ];
  for (let c = 0; c < chunks.length; c++) {
    const ch = chunks[c];
    for (let i = 0; i < ch.length; i++) {
      out.push(ch[i]);
    }
  }
  return new Uint8Array(out);
}

function hasAscii(bytes: Uint8Array, needle: string): boolean {
  let text = '';
  for (let i = 0; i < bytes.length; i++) {
    text += String.fromCharCode(bytes[i]);
  }
  return text.includes(needle);
}

export default function exifStripperTests() {
  describe('ExifStripper', () => {
    it('stripsJpegApp1App13ComWhilePreservingSoiSofEoi', 0, () => {
      const jpeg: Uint8Array = buildTestJpegWithMetadata();
      const before: ExifInspectResult = inspectImageMetadata(jpeg);
      expect(before.hasExif).assertTrue();
      expect(before.hasGps).assertTrue();
      expect(before.tags.length > 0).assertTrue();

      const stripped: Uint8Array = stripJpegMetadata(jpeg);
      // Starts with SOI (FF D8) and ends with EOI (FF D9)
      expect(stripped[0]).assertEqual(0xff);
      expect(stripped[1]).assertEqual(0xd8);
      expect(stripped[stripped.length - 2]).assertEqual(0xff);
      expect(stripped[stripped.length - 1]).assertEqual(0xd9);

      // JFIF APP0 preserved, EXIF/IPTC/COM removed
      expect(hasAscii(stripped, 'JFIF')).assertTrue();
      expect(hasAscii(stripped, 'Exif')).assertFalse();
      expect(hasAscii(stripped, 'GPSInfo')).assertFalse();
      expect(hasAscii(stripped, 'IPTC')).assertFalse();
      expect(hasAscii(stripped, 'NOTE')).assertFalse();

      const after: ExifInspectResult = inspectImageMetadata(stripped);
      expect(after.hasExif).assertFalse();
      expect(after.hasGps).assertFalse();
    });

    it('stripsPngExifTextChunksWhileKeepingIhdrIdatIend', 0, () => {
      const png: Uint8Array = buildTestPngWithMetadata();
      const before: ExifInspectResult = inspectImageMetadata(png);
      expect(before.hasExif).assertTrue();

      const stripped: Uint8Array = stripPngMetadata(png);
      // PNG magic header intact
      expect(stripped[0]).assertEqual(0x89);
      expect(stripped[1]).assertEqual(0x50);
      expect(stripped[2]).assertEqual(0x4e);
      expect(stripped[3]).assertEqual(0x47);

      expect(hasAscii(stripped, 'IHDR')).assertTrue();
      expect(hasAscii(stripped, 'IDAT')).assertTrue();
      expect(hasAscii(stripped, 'IEND')).assertTrue();
      expect(hasAscii(stripped, 'eXIf')).assertFalse();
      expect(hasAscii(stripped, 'tEXt')).assertFalse();
      expect(hasAscii(stripped, 'iTXt')).assertFalse();

      const after: ExifInspectResult = inspectImageMetadata(stripped);
      expect(after.hasExif).assertFalse();
    });

    it('dispatchesStripImageMetadataByMagicHeader', 0, () => {
      const jpegOut: Uint8Array = stripImageMetadata(buildTestJpegWithMetadata());
      const pngOut: Uint8Array = stripImageMetadata(buildTestPngWithMetadata());
      expect(inspectImageMetadata(jpegOut).hasExif).assertFalse();
      expect(inspectImageMetadata(pngOut).hasExif).assertFalse();
    });
  });
}
