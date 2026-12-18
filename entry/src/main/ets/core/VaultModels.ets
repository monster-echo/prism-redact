export type MaskMode = 'solid' | 'mosaic';

export interface WatermarkPreset {
  id: string;
  text: string;
  angleDeg: number;
  opacity: number;
  isDefault: boolean;
}

export const DEFAULT_WATERMARK_PRESETS: WatermarkPreset[] = [
  { id: 'wm_rent', text: '仅限租房使用 · 他用无效', angleDeg: -30, opacity: 0.28, isDefault: true },
  { id: 'wm_job', text: '仅限求职入职 · 他用无效', angleDeg: -30, opacity: 0.28, isDefault: true },
  { id: 'wm_gov', text: '仅限政务办理 · 他用无效', angleDeg: -30, opacity: 0.28, isDefault: true },
  { id: 'wm_bank', text: '仅限银行办理 · 他用无效', angleDeg: -30, opacity: 0.28, isDefault: true }
];

export interface RecentRedactItem {
  id: string;
  title: string;
  sourceType: 'image' | 'pdf';
  createdAt: number;
  exifStripped: boolean;
  redactedCount: number;
  outputUri: string;
}

export interface LaunchIntent {
  route: string;
  uri: string;
  mimeType: string;
}

export interface LocalConfigBackup {
  version: number;
  exportedAt: number;
  watermarkPresets: WatermarkPreset[];
  autoShredHours: number;
  defaultStripExif: boolean;
  biometricLockEnabled: boolean;
}

export function serializeLocalConfigBackup(backup: LocalConfigBackup): string {
  return JSON.stringify(backup);
}

interface RawWatermarkPresetShape {
  id?: string;
  text?: string;
  angleDeg?: number;
  opacity?: number;
  isDefault?: boolean;
}

interface RawBackupShape {
  version?: number;
  exportedAt?: number;
  watermarkPresets?: RawWatermarkPresetShape[];
  autoShredHours?: number;
  defaultStripExif?: boolean;
  biometricLockEnabled?: boolean;
}

export function parseLocalConfigBackup(jsonText: string): LocalConfigBackup {
  let raw: RawBackupShape;
  try {
    raw = JSON.parse(jsonText) as RawBackupShape;
  } catch (_err) {
    throw new Error('INVALID_BACKUP');
  }

  if (
    !raw ||
    typeof raw.version !== 'number' ||
    raw.version < 1 ||
    typeof raw.exportedAt !== 'number' ||
    !Array.isArray(raw.watermarkPresets) ||
    typeof raw.autoShredHours !== 'number' ||
    raw.autoShredHours < 0 ||
    typeof raw.defaultStripExif !== 'boolean' ||
    typeof raw.biometricLockEnabled !== 'boolean'
  ) {
    throw new Error('INVALID_BACKUP');
  }

  const presets: WatermarkPreset[] = [];
  for (let i = 0; i < raw.watermarkPresets.length; i++) {
    const item: RawWatermarkPresetShape = raw.watermarkPresets[i];
    if (
      !item ||
      typeof item.id !== 'string' ||
      typeof item.text !== 'string' ||
      typeof item.angleDeg !== 'number' ||
      typeof item.opacity !== 'number' ||
      typeof item.isDefault !== 'boolean'
    ) {
      throw new Error('INVALID_BACKUP');
    }
    presets.push({
      id: item.id,
      text: item.text,
      angleDeg: item.angleDeg,
      opacity: item.opacity,
      isDefault: item.isDefault
    });
  }

  return {
    version: raw.version,
    exportedAt: raw.exportedAt,
    watermarkPresets: presets,
    autoShredHours: raw.autoShredHours,
    defaultStripExif: raw.defaultStripExif,
    biometricLockEnabled: raw.biometricLockEnabled
  };
}
