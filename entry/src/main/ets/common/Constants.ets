import {
  FREE_INVOICE_DAILY_LIMIT as CORE_FREE_INVOICE_DAILY_LIMIT,
  FREE_PDF_MONTHLY_LIMIT as CORE_FREE_PDF_MONTHLY_LIMIT,
  SkuId
} from '../core/EntitlementModel';

export class AppConstants {
  static readonly APP_NAME: string = '棱镜密扫';
  static readonly APP_NAME_EN: string = 'Prism Redact';
  static readonly BUNDLE_NAME: string = 'tech.zhongbei.prismredact';
  static readonly VENDOR: string = 'zhongbei';
  static readonly APP_VERSION: string = '1.0.0';
  static readonly PREFS_NAME: string = 'prism_redact_prefs';

  /** 首版未启用 AGC 平台隐私托管，使用应用内单层明示同意弹窗（防双弹窗）。 */
  static readonly AGC_PRIVACY_HOSTED: boolean = false;

  /** IAP 永久买断商品 SKU IDs */
  static readonly SKU_REDACT_PRO: SkuId = 'redact_pro_lifetime';
  static readonly SKU_WORKBENCH_PRO: SkuId = 'workbench_pro_lifetime';
  static readonly SKU_WORKBENCH_UPGRADE: SkuId = 'workbench_upgrade_addon';

  /** 离线默认价格展示（连网同步 IAP 商品信息后优先使用华为商品详情返回价） */
  static readonly PRICE_REDACT_PRO: string = '¥28';
  static readonly PRICE_WORKBENCH_PRO: string = '¥38';
  static readonly PRICE_WORKBENCH_UPGRADE: string = '¥10';

  /** 免费额度约束 */
  static readonly FREE_PDF_MONTHLY_LIMIT: number = CORE_FREE_PDF_MONTHLY_LIMIT;
  static readonly FREE_INVOICE_DAILY_LIMIT: number = CORE_FREE_INVOICE_DAILY_LIMIT;
  static readonly FREE_CUSTOM_WATERMARK_LIMIT: number = 1;
  static readonly MAX_RECENT_ITEMS: number = 40;

  /** 自动销毁时长选项（小时），0 代表不自动销毁 */
  static readonly AUTO_SHRED_HOURS_OPTIONS: number[] = [0, 1, 24, 72];
  static readonly DEFAULT_AUTO_SHRED_HOURS: number = 24;

  /** Menu 退场后延迟弹出确认 Modal 的毫秒数，避免动画吞弹窗 */
  static readonly MENU_TO_MODAL_DELAY_MS: number = 120;

  /** 诊断页隐藏入口所需的连击次数 */
  static readonly DIAGNOSTICS_TAP_COUNT: number = 7;

  /** 桌面 2x2 卡片名称 */
  static readonly WIDGET_2X2_NAME: string = 'prism_redact_card_2x2';

  static readonly SUPPORT_EMAIL: string = 'hello@zhongbei.tech';
  static readonly COMPANY_NAME: string = '苏州终北科技有限公司';
  static readonly POLICY_UPDATED_DATE: string = '2026年12月18日';

  static readonly HILOG_DOMAIN: number = 0xD001;
  static readonly HILOG_TAG: string = 'PrismRedact';
}

export class PrivacyKeys {
  static readonly PRIVACY_ACCEPTED: string = 'privacyAccepted';
  static readonly QUOTA_STATE: string = 'quotaState';
  static readonly RECENT_ITEMS: string = 'recentItems';
  static readonly INVOICES: string = 'invoices';
  static readonly WATERMARK_PRESETS: string = 'watermarkPresets';
  static readonly BIOMETRIC_LOCK: string = 'biometricLockEnabled';
  static readonly AUTO_SHRED_HOURS: string = 'autoShredHours';
  static readonly DEFAULT_STRIP_EXIF: string = 'defaultStripExif';
  static readonly OWNED_SKUS: string = 'ownedSkus';
}

export class RouteNames {
  static readonly REDACT_EDITOR: string = 'redact_editor';
  static readonly PDF_EXPORT: string = 'pdf_export';
  static readonly INVOICE_REVIEW: string = 'invoice_review';
  static readonly SETTINGS: string = 'settings';
  static readonly WATERMARK_PRESETS: string = 'watermark_presets';
  static readonly PRO_PAYWALL: string = 'pro_paywall';
  static readonly LEGAL_PRIVACY: string = 'legal_privacy';
  static readonly LEGAL_TERMS: string = 'legal_terms';
  static readonly LEGAL_PERMISSIONS: string = 'legal_permissions';
  static readonly DIAGNOSTICS: string = 'diagnostics';
}
