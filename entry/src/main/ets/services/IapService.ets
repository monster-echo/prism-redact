import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { iap } from '@kit.IAPKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { SkuId } from '../core/EntitlementModel';
import { IIapBackend } from '../core/VaultOrchestrator';

export interface IapProductDisplay {
  productId: SkuId;
  title: string;
  priceText: string;
  originalPriceText: string;
  description: string;
  fromStore: boolean;
}

export interface IapPurchaseResult {
  success: boolean;
  ownedSkus: string[];
  message: string;
  alreadyOwned: boolean;
}

interface RawPurchaseEnvelope {
  jwsPurchaseOrder?: string;
  productId?: string;
  purchaseToken?: string;
  orderId?: string;
  purchaseState?: number;
}

interface ParsedOrderPayload {
  purchaseToken?: string;
  purchaseOrderId?: string;
  purchaseOrderRevocationReasonCode?: string;
  productId?: string;
}

interface OrderSummary {
  productId: string;
  deliveryToken: string;
  deliveryRef: string;
  paid: boolean;
}

const TAG: string = 'IapService';
const MAX_QUERY_PAGES: number = 5;
const ALL_SKUS: SkuId[] = [
  AppConstants.SKU_WORKBENCH_PRO,
  AppConstants.SKU_REDACT_PRO,
  AppConstants.SKU_WORKBENCH_UPGRADE
];

function defaultProductDisplay(skuId: SkuId): IapProductDisplay {
  if (skuId === AppConstants.SKU_REDACT_PRO) {
    return {
      productId: skuId,
      title: '个人隐私脱敏版 Pro',
      priceText: AppConstants.PRICE_REDACT_PRO,
      originalPriceText: '',
      description: '无限次 PDF 物理真脱敏、批量智能检测、无限防盗水印模板',
      fromStore: false
    };
  }
  if (skuId === AppConstants.SKU_WORKBENCH_UPGRADE) {
    return {
      productId: skuId,
      title: '补差升级全能工作台版',
      priceText: AppConstants.PRICE_WORKBENCH_UPGRADE,
      originalPriceText: '',
      description: '已购个人版专享补差价，解锁无限发票 OCR 与 CSV 报销表导出',
      fromStore: false
    };
  }
  return {
    productId: AppConstants.SKU_WORKBENCH_PRO,
    title: '全能工作台版 Pro',
    priceText: AppConstants.PRICE_WORKBENCH_PRO,
    originalPriceText: '',
    description: '解锁全套隐私脱敏能力 + 无限次发票离线 OCR 与 CSV 一键导出',
    fromStore: false
  };
}

export class IapService {
  static defaultCatalog(): IapProductDisplay[] {
    return ALL_SKUS.map((sku: SkuId): IapProductDisplay => defaultProductDisplay(sku));
  }

  static isApiSupported(): boolean {
    try {
      return canIUse('SystemCapability.Payment.IAP') && iap.ProductType.NONCONSUMABLE !== undefined;
    } catch (_e) {
      return false;
    }
  }

  static async queryEnvironmentSupported(context: common.Context): Promise<boolean> {
    if (!IapService.isApiSupported()) {
      return false;
    }
    try {
      await iap.queryEnvironmentStatus(context);
      return true;
    } catch (e) {
      const code: number | undefined = (e as BusinessError)?.code;
      // 1001860050 means account not logged in yet, device capability still supports IAP
      if (code === 1001860050) {
        return true;
      }
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'queryEnvironmentStatus unavailable code=%{public}s',
        code !== undefined ? code.toString() : 'unknown');
      return false;
    }
  }

  static async queryProducts(context: common.UIAbilityContext): Promise<IapProductDisplay[]> {
    const fallback: IapProductDisplay[] = IapService.defaultCatalog();
    if (!IapService.isApiSupported()) {
      return fallback;
    }
    try {
      const param: iap.QueryProductsParameter = {
        productType: iap.ProductType.NONCONSUMABLE,
        productIds: ALL_SKUS.slice()
      };
      const products: Array<iap.Product> = await iap.queryProducts(context, param);
      if (!products || products.length === 0) {
        return fallback;
      }
      const mapped: IapProductDisplay[] = [];
      for (let i = 0; i < ALL_SKUS.length; i++) {
        const sku: SkuId = ALL_SKUS[i];
        const base: IapProductDisplay = defaultProductDisplay(sku);
        const found: iap.Product | undefined = products.find((p: iap.Product): boolean => p.id === sku);
        if (found) {
          const hasPromo: boolean =
            found.originalMicroPrice > 0 &&
            found.microPrice > 0 &&
            found.originalMicroPrice > found.microPrice;
          mapped.push({
            productId: sku,
            title: found.name || base.title,
            priceText: found.localPrice || base.priceText,
            originalPriceText: hasPromo && found.originalLocalPrice ? found.originalLocalPrice : '',
            description: found.description || base.description,
            fromStore: true
          });
        } else {
          mapped.push(base);
        }
      }
      return mapped;
    } catch (e) {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'queryProducts failed: %{public}s', IapService.errSummary(e));
      return fallback;
    }
  }

  static async purchaseSku(
    context: common.UIAbilityContext,
    skuId: SkuId
  ): Promise<IapPurchaseResult> {
    if (!IapService.isApiSupported()) {
      return {
        success: false,
        ownedSkus: [],
        message: '当前设备环境暂不支持应用内购买',
        alreadyOwned: false
      };
    }
    try {
      const param: iap.PurchaseParameter = {
        productId: skuId,
        productType: iap.ProductType.NONCONSUMABLE
      };
      const res: iap.CreatePurchaseResult = await iap.createPurchase(context, param);
      const payload: ParsedOrderPayload | null = IapService.decodeOrderPayload(res.purchaseData);
      if (!payload || !payload.purchaseToken || !payload.purchaseOrderId) {
        hilog.error(AppConstants.HILOG_DOMAIN, TAG, 'purchase payload missing fields for sku=%{public}s', skuId);
        return {
          success: false,
          ownedSkus: [],
          message: '订单验证失败，请点击「恢复购买」重试',
          alreadyOwned: false
        };
      }
      if (payload.purchaseOrderRevocationReasonCode) {
        hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'purchase revoked for sku=%{public}s', skuId);
        return {
          success: false,
          ownedSkus: [],
          message: '支付未完成或已撤销',
          alreadyOwned: false
        };
      }
      await IapService.acknowledgeDelivery(context, payload.purchaseToken, payload.purchaseOrderId);
      const owned: string[] = await IapService.restorePurchases(context);
      if (!owned.includes(skuId)) {
        owned.push(skuId);
      }
      hilog.info(AppConstants.HILOG_DOMAIN, TAG, 'purchase completed sku=%{public}s', skuId);
      return {
        success: true,
        ownedSkus: owned,
        message: '永久权益已解锁',
        alreadyOwned: false
      };
    } catch (e) {
      const code: number | undefined = (e as BusinessError)?.code;
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'purchase failed sku=%{public}s err=%{public}s',
        skuId, IapService.errSummary(e));
      if (code === 1001860051) {
        // PRODUCT_OWNED -> auto-restore entitlements
        const restored: string[] = await IapService.restorePurchases(context);
        if (!restored.includes(skuId)) {
          restored.push(skuId);
        }
        return {
          success: true,
          ownedSkus: restored,
          message: '检测到您已购买过该权益，已自动恢复',
          alreadyOwned: true
        };
      }
      return {
        success: false,
        ownedSkus: [],
        message: IapService.friendlyError(code),
        alreadyOwned: false
      };
    }
  }

  static async restorePurchases(context: common.UIAbilityContext): Promise<string[]> {
    if (!IapService.isApiSupported()) {
      return [];
    }
    const owned: string[] = [];
    try {
      let continuation: string | undefined = undefined;
      for (let page = 0; page < MAX_QUERY_PAGES; page++) {
        const param: iap.QueryPurchasesParameter = {
          productType: iap.ProductType.NONCONSUMABLE,
          queryType: iap.PurchaseQueryType.ALL
        };
        if (continuation) {
          param.continuationToken = continuation;
        }
        const res: iap.QueryPurchaseResult = await iap.queryPurchases(context, param);
        const rawList: string[] = res.purchaseDataList || [];
        for (let i = 0; i < rawList.length; i++) {
          const order: OrderSummary | null = IapService.parseOrderSummary(rawList[i]);
          if (!order || !order.paid) {
            continue;
          }
          if (order.deliveryToken && order.deliveryRef) {
            await IapService.acknowledgeDelivery(context, order.deliveryToken, order.deliveryRef);
          }
          if (
            (order.productId === AppConstants.SKU_REDACT_PRO ||
              order.productId === AppConstants.SKU_WORKBENCH_PRO ||
              order.productId === AppConstants.SKU_WORKBENCH_UPGRADE) &&
            !owned.includes(order.productId)
          ) {
            owned.push(order.productId);
          }
        }
        continuation = res.continuationToken;
        if (!continuation) {
          break;
        }
      }
      hilog.info(AppConstants.HILOG_DOMAIN, TAG, 'restorePurchases count=%{public}d', owned.length);
      return owned;
    } catch (e) {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'restorePurchases failed: %{public}s', IapService.errSummary(e));
      return owned;
    }
  }

  private static decodeBase64Json(jws: string): ParsedOrderPayload | null {
    try {
      const parts: string[] = jws.split('.');
      if (parts.length < 2) {
        return null;
      }
      let b64: string = parts[1].replace(/-/g, '+').replace(/_/g, '/');
      const pad: number = b64.length % 4;
      if (pad === 2) b64 += '==';
      else if (pad === 3) b64 += '=';
      const bytes: Uint8Array = new util.Base64Helper().decodeSync(b64);
      const text: string = util.TextDecoder.create('utf-8').decodeToString(bytes);
      return JSON.parse(text) as ParsedOrderPayload;
    } catch (_e) {
      return null;
    }
  }

  private static decodeOrderPayload(purchaseData: string): ParsedOrderPayload | null {
    if (!purchaseData) {
      return null;
    }
    try {
      const env: RawPurchaseEnvelope = JSON.parse(purchaseData) as RawPurchaseEnvelope;
      if (env && env.jwsPurchaseOrder) {
        return IapService.decodeBase64Json(env.jwsPurchaseOrder);
      }
      return null;
    } catch (_e) {
      return null;
    }
  }

  private static parseOrderSummary(raw: string): OrderSummary | null {
    if (!raw) {
      return null;
    }
    try {
      const env: RawPurchaseEnvelope = JSON.parse(raw) as RawPurchaseEnvelope;
      if (!env) {
        return null;
      }
      if (env.jwsPurchaseOrder) {
        const payload: ParsedOrderPayload | null = IapService.decodeBase64Json(env.jwsPurchaseOrder);
        if (!payload) {
          return null;
        }
        return {
          productId: payload.productId || '',
          deliveryToken: payload.purchaseToken || '',
          deliveryRef: payload.purchaseOrderId || '',
          paid: !payload.purchaseOrderRevocationReasonCode
        };
      }
      return {
        productId: env.productId || '',
        deliveryToken: env.purchaseToken || '',
        deliveryRef: env.orderId || '',
        paid: env.purchaseState === 0
      };
    } catch (_e) {
      return null;
    }
  }

  private static async acknowledgeDelivery(
    context: common.UIAbilityContext,
    token: string,
    orderRef: string
  ): Promise<void> {
    try {
      await iap.finishPurchase(context, {
        productType: iap.ProductType.NONCONSUMABLE,
        purchaseToken: token,
        purchaseOrderId: orderRef
      });
    } catch (e) {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'finishPurchase skipped: %{public}s', IapService.errSummary(e));
    }
  }

  private static friendlyError(code: number | undefined): string {
    switch (code) {
      case 1001860000:
        return '已取消支付';
      case 1001860004:
        return '操作过于频繁，请稍后重试';
      case 1001860005:
        return '网络异常，请检查网络后重试';
      case 1001860050:
        return '请先登录华为账号后再试';
      case 1001860051:
        return '您已购买过该权益，请点击「恢复购买」';
      default:
        return '购买未完成，请稍后重试';
    }
  }

  private static errSummary(e: Object): string {
    if (e instanceof Error) {
      return e.message;
    }
    const bizErr: BusinessError = e as BusinessError;
    if (bizErr && bizErr.code !== undefined) {
      return `code=${bizErr.code}`;
    }
    return 'unknown';
  }
}

export class IapOrchestratorBackend implements IIapBackend {
  private getContextFn: () => common.UIAbilityContext | null;
  private isPrivacyAcceptedFn: () => boolean;
  lastPurchaseResult: IapPurchaseResult | null = null;

  constructor(
    getContextFn: () => common.UIAbilityContext | null,
    isPrivacyAcceptedFn: () => boolean
  ) {
    this.getContextFn = getContextFn;
    this.isPrivacyAcceptedFn = isPrivacyAcceptedFn;
  }

  async isSupported(): Promise<boolean> {
    if (!this.isPrivacyAcceptedFn()) {
      return false;
    }
    const ctx: common.UIAbilityContext | null = this.getContextFn();
    if (!ctx) {
      return IapService.isApiSupported();
    }
    return await IapService.queryEnvironmentSupported(ctx);
  }

  async queryOwnedSkus(): Promise<string[]> {
    if (!this.isPrivacyAcceptedFn()) {
      return [];
    }
    const ctx: common.UIAbilityContext | null = this.getContextFn();
    if (!ctx) {
      return [];
    }
    return await IapService.restorePurchases(ctx);
  }

  async purchaseSku(skuId: string): Promise<string[]> {
    if (!this.isPrivacyAcceptedFn()) {
      return [];
    }
    const ctx: common.UIAbilityContext | null = this.getContextFn();
    if (!ctx) {
      return [];
    }
    const res: IapPurchaseResult = await IapService.purchaseSku(ctx, skuId as SkuId);
    this.lastPurchaseResult = res;
    return res.ownedSkus;
  }
}
