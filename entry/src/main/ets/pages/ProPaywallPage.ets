import { AppConstants } from '../common/Constants';
import { SysIcons } from '../common/SysIcons';
import { Radius, Space, Type } from '../common/Theme';
import { StatusPill } from '../components/CommonWidgets';
import { SkuId } from '../core/EntitlementModel';
import { IapProductDisplay } from '../services/IapService';
import { VaultStore } from '../services/VaultStore';

@ComponentV2
export struct ProPaywallPage {
  @Local store: VaultStore = VaultStore.getInstance();
  @Local selectedSku: SkuId = AppConstants.SKU_WORKBENCH_PRO;

  aboutToAppear(): void {
    if (this.store.proTier === 'redact_pro') {
      this.selectedSku = AppConstants.SKU_WORKBENCH_UPGRADE;
    } else {
      this.selectedSku = AppConstants.SKU_WORKBENCH_PRO;
    }
  }

  private activeSkuForCheckout(): SkuId {
    if (this.store.proTier === 'redact_pro') {
      return AppConstants.SKU_WORKBENCH_UPGRADE;
    }
    return this.selectedSku;
  }

  private activeProduct(): IapProductDisplay {
    return this.store.getProductDisplay(this.activeSkuForCheckout());
  }

  @Builder
  BenefitLine(text: string, isPrimary: boolean) {
    Row({ space: Space.xs }) {
      SymbolGlyph(SysIcons.CHECK_CIRCLE)
        .fontSize(Type.subtitle)
        .fontColor([isPrimary ? $r('app.color.accent_text') : $r('app.color.vault_teal_text')])
      Text(text)
        .fontSize(Type.caption)
        .fontColor($r('app.color.ink_primary'))
        .lineHeight(20)
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  TierCard(
    skuId: SkuId,
    title: string,
    badgeLabel: string,
    priceFallback: string,
    benefits: string[]
  ) {
    Column({ space: Space.sm }) {
      if (badgeLabel.length > 0) {
        Text(badgeLabel)
          .fontSize(Type.micro)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.on_accent'))
          .padding({ left: Space.sm, right: Space.sm, top: Space.xxs, bottom: Space.xxs })
          .borderRadius(Radius.pill)
          .backgroundColor($r('app.color.pro_gold_solid'))
      }

      Row({ space: Space.sm }) {
        Column() {
          if (this.activeSkuForCheckout() === skuId) {
            Column()
              .width(10)
              .height(10)
              .borderRadius(Radius.pill)
              .backgroundColor($r('app.color.on_accent'))
          }
        }
        .width(20)
        .height(20)
        .borderRadius(Radius.pill)
        .backgroundColor(this.activeSkuForCheckout() === skuId ? $r('app.color.accent_solid') : $r('app.color.bg_card'))
        .border({
          width: 2,
          color: this.activeSkuForCheckout() === skuId ? $r('app.color.accent_solid') : $r('app.color.line_subtle')
        })
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)

        Text(title)
          .fontSize(Type.subtitle)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
          .layoutWeight(1)

        Column({ space: Space.xxs }) {
          Text(this.store.getProductDisplay(skuId).priceText || priceFallback)
            .fontSize(Type.title)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.activeSkuForCheckout() === skuId ? $r('app.color.accent_text') : $r('app.color.ink_primary'))
            .fontFeature('"tnum" 1')
          Text('一次买断')
            .fontSize(Type.micro)
            .fontColor($r('app.color.ink_muted'))
        }
        .alignItems(HorizontalAlign.End)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Column({ space: Space.xs }) {
        ForEach(benefits, (line: string, idx: number) => {
          this.BenefitLine(line, skuId === AppConstants.SKU_WORKBENCH_PRO || skuId === AppConstants.SKU_WORKBENCH_UPGRADE)
        }, (line: string, idx: number): string => `${skuId}_${idx}`)
      }
      .width('100%')
    }
    .width('100%')
    .padding(Space.md)
    .borderRadius(Radius.card)
    .backgroundColor(this.activeSkuForCheckout() === skuId ? $r('app.color.bg_card') : $r('app.color.bg_card'))
    .border({
      width: this.activeSkuForCheckout() === skuId ? 2 : 1,
      color: this.activeSkuForCheckout() === skuId ? $r('app.color.accent_solid') : $r('app.color.line_subtle')
    })
    .alignItems(HorizontalAlign.Start)
    .onClick((): void => {
      this.selectedSku = skuId;
    })
  }

  build() {
    NavDestination() {
      Column() {
        Row() {
          Row() {
            Image(SysIcons.CLOSE)
              .width(20)
              .height(20)
              .fillColor($r('app.color.ink_primary'))
          }
          .width(48)
          .height(48)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .accessibilityText('关闭')
          .onClick((): void => {
            this.store.popPage();
          })

          Blank()

          if (this.store.iapSupported) {
            Text('恢复购买')
              .fontSize(Type.caption)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.ink_secondary'))
              .padding({ left: Space.sm, right: Space.sm, top: Space.xs, bottom: Space.xs })
              .onClick((): void => {
                this.store.restorePurchases().catch((): void => {});
              })
          }
        }
        .width('100%')
        .padding({
          top: this.store.topSafeVp + Space.xs,
          left: Space.xs,
          right: Space.md
        })
        .alignItems(VerticalAlign.Center)

        Scroll() {
          Column({ space: Space.md }) {
            Column({ space: Space.sm }) {
              Image(SysIcons.BRAND_PRISM)
                .width(56)
                .height(56)
                .borderRadius(Radius.card)

              Text('一次买断 · 永久离线使用')
                .fontSize(Type.title)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.ink_primary'))

              Row({ space: Space.xs }) {
                StatusPill({ label: '零自动续费' })
                StatusPill({ label: '无广告无账号' })
                StatusPill({ label: '同账号多端通用' })
              }
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .padding({ top: Space.xs, bottom: Space.xs })

            if (this.store.proTier === 'workbench_pro') {
              Column({ space: Space.xs }) {
                Row({ space: Space.xs }) {
                  SymbolGlyph(SysIcons.PRO_CROWN)
                    .fontSize(Type.title)
                    .fontColor([$r('app.color.pro_gold_text')])
                  Text('全能工作台版 Pro · 永久已解锁')
                    .fontSize(Type.subtitle)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.ink_primary'))
                }
                .alignItems(VerticalAlign.Center)

                Text('感谢支持苏州终北科技纯单机软件，您已拥有全部脱敏、PDF 物理擦除与发票离线 OCR 导表永久权益。')
                  .fontSize(Type.caption)
                  .fontColor($r('app.color.ink_secondary'))
                  .lineHeight(20)
              }
              .width('100%')
              .padding(Space.md)
              .borderRadius(Radius.card)
              .backgroundColor($r('app.color.bg_card'))
              .border({ width: 2, color: $r('app.color.pro_gold_solid') })
              .alignItems(HorizontalAlign.Start)
            } else if (this.store.proTier === 'redact_pro') {
              this.TierCard(
                AppConstants.SKU_WORKBENCH_UPGRADE,
                '补差升级全能工作台版',
                '已购个人版专享补差',
                AppConstants.PRICE_WORKBENCH_UPGRADE,
                [
                  '仅补差价即可升级，与直接购买全能版总支出完全一致',
                  '解锁电子发票批量离线 OCR 与 UTF-8 BOM CSV 导出',
                  '包含个人隐私脱敏版全部无限次 PDF 脱敏与 PII 权益'
                ]
              )
            } else {
              this.TierCard(
                AppConstants.SKU_WORKBENCH_PRO,
                '全能工作台版',
                '报销首选 · 省心全含',
                AppConstants.PRICE_WORKBENCH_PRO,
                [
                  '包含「个人隐私脱敏版」全部永久权益',
                  '电子发票批量离线 OCR 与标准 CSV 表格导出',
                  '免费享后续纸质小票明细重构与表格升级'
                ]
              )

              this.TierCard(
                AppConstants.SKU_REDACT_PRO,
                '个人隐私脱敏版',
                '',
                AppConstants.PRICE_REDACT_PRO,
                [
                  '无限次 PDF 底层物理真脱敏与元数据剥离',
                  '证件/截图敏感信息自动检出与一键全遮罩',
                  '无限自定义防盗水印模板与批量体积压缩'
                ]
              )
            }

            Row({ space: Space.xs }) {
              SymbolGlyph(SysIcons.PRIVACY_SHIELD)
                .fontSize(Type.subtitle)
                .fontColor([$r('app.color.pii_amber')])
              Text('支持无损补差升级：先买 ¥28 个人版，日后随时仅补 ¥10 即可无缝升级 ¥38 全能工作台版，绝不多花一分钱。')
                .fontSize(Type.micro)
                .fontColor($r('app.color.pii_amber'))
                .lineHeight(18)
                .layoutWeight(1)
            }
            .width('100%')
            .padding(Space.sm)
            .borderRadius(Radius.control)
            .backgroundColor($r('app.color.pii_amber_soft'))
            .alignItems(VerticalAlign.Center)

            Column({ space: Space.xxs }) {
              Text('免费版永久保留')
                .fontSize(Type.caption)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.ink_primary'))
              Text(`永久无广告 · 导出零推广水印 · 无限手动涂抹与单张 EXIF 抹除 · 每月 ${AppConstants.FREE_PDF_MONTHLY_LIMIT} 次 PDF 真脱敏 · 每日 ${AppConstants.FREE_INVOICE_DAILY_LIMIT} 张单票识别`)
                .fontSize(Type.micro)
                .fontColor($r('app.color.ink_secondary'))
                .lineHeight(18)
            }
            .width('100%')
            .padding(Space.sm)
            .borderRadius(Radius.card)
            .backgroundColor($r('app.color.bg_card'))
            .border({ width: 1, color: $r('app.color.line_subtle') })
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .padding({ left: Space.md, right: Space.md, bottom: Space.lg })
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.TopStart)

        if (this.store.proTier !== 'workbench_pro') {
          Column({ space: Space.xs }) {
            Button(
              `${this.activeProduct().priceText} 立即买断 · 永久解锁`
            )
              .type(ButtonType.Normal)
              .width('100%')
              .height(48)
              .borderRadius(Radius.control)
              .backgroundColor($r('app.color.accent_solid'))
              .fontColor($r('app.color.on_accent'))
              .fontSize(Type.subtitle)
              .fontWeight(FontWeight.Bold)
              .enabled(this.store.iapSupported && !this.store.isBusy)
              .opacity(this.store.iapSupported && !this.store.isBusy ? 1 : 0.45)
              .onClick((): void => {
                this.store.purchaseSku(this.activeSkuForCheckout()).catch((): void => {});
              })

            Text('仅支付时由华为 IAP 联网校验 · 同一华为账号手机/平板通用 · 绝无自动续费')
              .fontSize(Type.micro)
              .fontColor($r('app.color.ink_muted'))
              .textAlign(TextAlign.Center)
              .width('100%')
          }
          .width('100%')
          .padding({
            left: Space.md,
            right: Space.md,
            top: Space.sm,
            bottom: this.store.bottomSafeVp + Space.sm
          })
          .backgroundColor($r('app.color.bg_card'))
          .border({ width: { top: 1 }, color: $r('app.color.line_subtle') })
        }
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
