export interface ExifInspectResult {
  hasExif: boolean;
  hasGps: boolean;
  tags: string[];
}

const PNG_MAGIC: number[] = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];

function isJpegBytes(bytes: Uint8Array): boolean {
  return bytes.length >= 2 && bytes[0] === 0xff && bytes[1] === 0xd8;
}

function isPngBytes(bytes: Uint8Array): boolean {
  if (bytes.length < PNG_MAGIC.length) {
    return false;
  }
  for (let i = 0; i < PNG_MAGIC.length; i++) {
    if (bytes[i] !== PNG_MAGIC[i]) {
      return false;
    }
  }
  return true;
}

function sliceAscii(bytes: Uint8Array, start: number, end: number): string {
  let out: string = '';
  const limit: number = Math.min(end, bytes.length);
  for (let i = start; i < limit; i++) {
    out += String.fromCharCode(bytes[i]);
  }
  return out;
}

function pushTag(tags: string[], tag: string): void {
  if (!tags.includes(tag)) {
    tags.push(tag);
  }
}

function isStandaloneJpegMarker(marker: number): boolean {
  return (
    marker === 0x00 ||
    marker === 0x01 ||
    (marker >= 0xd0 && marker <= 0xd7) ||
    marker === 0xd8 ||
    marker === 0xd9
  );
}

export function inspectImageMetadata(bytes: Uint8Array): ExifInspectResult {
  let hasExif: boolean = false;
  let hasGps: boolean = false;
  const tags: string[] = [];

  if (isJpegBytes(bytes)) {
    let pos: number = 2;
    while (pos + 1 < bytes.length) {
      while (pos < bytes.length && bytes[pos] !== 0xff) {
        pos++;
      }
      while (pos < bytes.length && bytes[pos] === 0xff) {
        pos++;
      }
      if (pos >= bytes.length) {
        break;
      }
      const marker: number = bytes[pos++];
      if (marker === 0xd9 || marker === 0xda) {
        break;
      }
      if (isStandaloneJpegMarker(marker)) {
        continue;
      }
      if (pos + 1 >= bytes.length) {
        break;
      }
      const segLen: number = (bytes[pos] << 8) | bytes[pos + 1];
      if (segLen < 2 || pos + segLen > bytes.length) {
        break;
      }
      const payloadStart: number = pos + 2;
      const payloadEnd: number = pos + segLen;
      if (marker === 0xe1) {
        hasExif = true;
        pushTag(tags, 'APP1');
        const ascii: string = sliceAscii(bytes, payloadStart, payloadEnd);
        if (ascii.includes('Exif')) {
          pushTag(tags, 'EXIF');
        }
        if (ascii.includes('http://ns.adobe.com/xap') || ascii.includes('XMP')) {
          pushTag(tags, 'XMP');
        }
        if (ascii.includes('GPS')) {
          hasGps = true;
          pushTag(tags, 'GPS');
        }
      } else if (marker === 0xed) {
        hasExif = true;
        pushTag(tags, 'IPTC');
      } else if (marker === 0xfe) {
        hasExif = true;
        pushTag(tags, 'COM');
      }
      pos += segLen;
    }
    return { hasExif: hasExif, hasGps: hasGps, tags: tags };
  }

  if (isPngBytes(bytes)) {
    let pos: number = 8;
    while (pos + 12 <= bytes.length) {
      const chunkLen: number =
        ((bytes[pos] << 24) | (bytes[pos + 1] << 16) | (bytes[pos + 2] << 8) | bytes[pos + 3]) >>> 0;
      const chunkType: string = sliceAscii(bytes, pos + 4, pos + 8);
      const totalChunkSize: number = 12 + chunkLen;
      if (pos + totalChunkSize > bytes.length) {
        break;
      }
      if (
        chunkType === 'eXIf' ||
        chunkType === 'tEXt' ||
        chunkType === 'iTXt' ||
        chunkType === 'zTXt'
      ) {
        hasExif = true;
        pushTag(tags, chunkType);
        const ascii: string = sliceAscii(bytes, pos + 8, pos + 8 + chunkLen);
        if (ascii.includes('GPS')) {
          hasGps = true;
          pushTag(tags, 'GPS');
        }
      }
      pos += totalChunkSize;
      if (chunkType === 'IEND') {
        break;
      }
    }
    return { hasExif: hasExif, hasGps: hasGps, tags: tags };
  }

  return { hasExif: false, hasGps: false, tags: [] };
}

export function stripJpegMetadata(bytes: Uint8Array): Uint8Array {
  if (!isJpegBytes(bytes)) {
    return new Uint8Array(bytes);
  }
  const out: number[] = [0xff, 0xd8];
  let pos: number = 2;

  while (pos < bytes.length) {
    if (bytes[pos] !== 0xff) {
      pos++;
      continue;
    }
    const markerStart: number = pos;
    while (pos < bytes.length && bytes[pos] === 0xff) {
      pos++;
    }
    if (pos >= bytes.length) {
      break;
    }
    const marker: number = bytes[pos++];
    if (marker === 0xda) {
      // SOS: copy from 0xFF 0xDA through end of image (including EOI)
      out.push(0xff, marker);
      for (let i = pos; i < bytes.length; i++) {
        out.push(bytes[i]);
      }
      return new Uint8Array(out);
    }
    if (marker === 0xd9) {
      out.push(0xff, 0xd9);
      return new Uint8Array(out);
    }
    if (isStandaloneJpegMarker(marker)) {
      out.push(0xff, marker);
      continue;
    }
    if (pos + 1 >= bytes.length) {
      for (let i = markerStart; i < bytes.length; i++) {
        out.push(bytes[i]);
      }
      break;
    }
    const segLen: number = (bytes[pos] << 8) | bytes[pos + 1];
    if (segLen < 2 || pos + segLen > bytes.length) {
      for (let i = markerStart; i < bytes.length; i++) {
        out.push(bytes[i]);
      }
      break;
    }
    // Strip APP1 (EXIF/XMP), APP13 (IPTC), COM (Comment)
    if (marker === 0xe1 || marker === 0xed || marker === 0xfe) {
      pos += segLen;
      continue;
    }
    out.push(0xff, marker);
    for (let i = pos; i < pos + segLen; i++) {
      out.push(bytes[i]);
    }
    pos += segLen;
  }

  return new Uint8Array(out);
}

export function stripPngMetadata(bytes: Uint8Array): Uint8Array {
  if (!isPngBytes(bytes)) {
    return new Uint8Array(bytes);
  }
  const out: number[] = PNG_MAGIC.slice();
  let pos: number = 8;

  while (pos + 12 <= bytes.length) {
    const chunkLen: number =
      ((bytes[pos] << 24) | (bytes[pos + 1] << 16) | (bytes[pos + 2] << 8) | bytes[pos + 3]) >>> 0;
    const chunkType: string = sliceAscii(bytes, pos + 4, pos + 8);
    const totalChunkSize: number = 12 + chunkLen;
    if (pos + totalChunkSize > bytes.length) {
      for (let i = pos; i < bytes.length; i++) {
        out.push(bytes[i]);
      }
      break;
    }
    const shouldStrip: boolean =
      chunkType === 'eXIf' ||
      chunkType === 'tEXt' ||
      chunkType === 'iTXt' ||
      chunkType === 'zTXt';
    if (!shouldStrip) {
      for (let i = pos; i < pos + totalChunkSize; i++) {
        out.push(bytes[i]);
      }
    }
    pos += totalChunkSize;
    if (chunkType === 'IEND') {
      break;
    }
  }

  return new Uint8Array(out);
}

export function stripImageMetadata(bytes: Uint8Array): Uint8Array {
  if (isJpegBytes(bytes)) {
    return stripJpegMetadata(bytes);
  }
  if (isPngBytes(bytes)) {
    return stripPngMetadata(bytes);
  }
  return new Uint8Array(bytes);
}
