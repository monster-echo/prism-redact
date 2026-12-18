import { CompressionPreset, RedactRect } from '../core/PdfSanitizer';

export type EditorMode = 'image' | 'pdf';

export type EditorToolTab = 'smart' | 'manual' | 'watermark' | 'exif';

export type InvoiceFilterKind = 'all' | 'needs_review' | 'by_date';

export type LegalDocKind = 'privacy' | 'terms' | 'permissions';

export type MainTabIndex = 0 | 1;

export type ActiveModalKind = 'none' | 'confirm' | 'input' | 'pro_gate';

export interface RedactEditorRouteParams {
  mode: EditorMode;
  sourceUris: string[];
  title: string;
  initialBytes?: Uint8Array;
}

export interface PdfExportRouteParams {
  docUris: string[];
  title: string;
  rects: RedactRect[];
  pageCount: number;
  originalBytes: number;
  pageOrder?: number[];
}

export interface InvoiceReviewRouteParams {
  invoiceId: string;
}

export interface LegalDocRouteParams {
  docKind: LegalDocKind;
}

export interface ConfirmModalConfig {
  title: string;
  message: string;
  confirmLabel: string;
  cancelLabel?: string;
  isDanger?: boolean;
  onConfirm: () => void;
}

export interface InputModalConfig {
  title: string;
  message?: string;
  placeholder: string;
  initialValue: string;
  confirmLabel: string;
  cancelLabel?: string;
  maxLength?: number;
  onConfirm: (value: string) => void;
}

export interface ProGateConfig {
  title: string;
  reason: string;
  featureKey: string;
  ctaLabel?: string;
  onUpgrade?: () => void;
}

export interface ActiveModalState {
  kind: ActiveModalKind;
  confirm?: ConfirmModalConfig;
  input?: InputModalConfig;
  proGate?: ProGateConfig;
}

export interface PdfCompressionOption {
  preset: CompressionPreset;
  label: string;
  subtitle: string;
}

export interface DiagnosticMetricItem {
  label: string;
  value: string;
}
