import { AppConstants, RouteNames } from '../common/Constants';
import { SysIcons } from '../common/SysIcons';
import { Radius, Space, Type } from '../common/Theme';
import { EmptyStateView, formatRelativeTime, StatusPill } from '../components/CommonWidgets';
import { QuotaCheckResult } from '../core/EntitlementModel';
import { RecentRedactItem } from '../core/VaultModels';
import { VaultStore } from '../services/VaultStore';

@ComponentV2
export struct WorkbenchTab {
  @Local store: VaultStore = VaultStore.getInstance();
  @Local showShareBanner: boolean = true;

  private proPillLabel(): string {
    if (this.store.proTier === 'workbench_pro') {
      return 'PRO';
    }
    if (this.store.proTier === 'redact_pro') {
      return '隐私版';
    }
    return '升级';
  }

  private pdfQuotaLabel(): string {
    if (this.store.proTier !== 'free') {
      return '无限次';
    }
    const q: QuotaCheckResult = this.store.getPdfQuotaCheck();
    return `本月剩 ${q.remaining}/${AppConstants.FREE_PDF_MONTHLY_LIMIT} 次`;
  }

  private invoiceQuotaLabel(): string {
    if (this.store.proTier === 'workbench_pro') {
      return '全能工作台';
    }
    const q: QuotaCheckResult = this.store.getInvoiceQuotaCheck();
    return `今日剩 ${q.remaining}/${AppConstants.FREE_INVOICE_DAILY_LIMIT} 张`;
  }

  private confirmClearRecent(): void {
    if (this.store.recentItems.length === 0) {
      return;
    }
    const count: number = this.store.recentItems.length;
    this.store.openConfirmModal({
      title: '清空最近本地处理',
      message: `将从本机沙盒彻底删除 ${count} 份临时处理文件及记录（不影响您已保存到相册或文件目录的成品）。`,
      confirmLabel: '确认清空',
      isDanger: true,
      onConfirm: (): void => {
        this.store.clearRecentItems().catch((): void => {});
      }
    });
  }

  @Builder
  TopHeader() {
    Row({ space: Space.xs }) {
      Row({ space: Space.xs }) {
        Image(SysIcons.BRAND_PRISM)
          .width(24)
          .height(24)
          .borderRadius(Radius.canvas)

        Text(AppConstants.APP_NAME)
          .fontSize(Type.title)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        StatusPill({
          label: '纯离线 · 零上传',
          icon: SysIcons.PRIVACY_SHIELD_FILL,
          bgColor: $r('app.color.vault_teal_soft'),
          fgColor: $r('app.color.vault_teal_text')
        })
      }
      .layoutWeight(1)
      .alignItems(VerticalAlign.Center)

      Row({ space: Space.xxs }) {
        Row({ space: Space.xxs }) {
          SymbolGlyph(SysIcons.PRO_CROWN)
            .fontSize(Type.micro)
            .fontColor([this.store.proTier === 'free' ? $r('app.color.pro_gold_text') : $r('app.color.on_accent')])
          Text(this.proPillLabel())
            .fontSize(Type.micro)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.store.proTier === 'free' ? $r('app.color.pro_gold_text') : $r('app.color.on_accent'))
            .maxLines(1)
        }
        .padding({ left: Space.sm, right: Space.sm, top: Space.xs, bottom: Space.xs })
        .borderRadius(Radius.pill)
        .backgroundColor(this.store.proTier === 'free' ? $r('app.color.pro_gold_soft') : $r('app.color.pro_gold_solid'))
        .border({ width: 1, color: $r('app.color.pro_gold_solid') })
        .alignItems(VerticalAlign.Center)
        .onClick((): void => {
          this.store.pushPage(RouteNames.PRO_PAYWALL);
        })

        Row() {
          SymbolGlyph(SysIcons.SETTINGS)
            .fontSize(Type.title)
            .fontColor([$r('app.color.ink_primary')])
        }
        .width(48)
        .height(48)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(Radius.control)
        .accessibilityText('安全与设置')
        .onClick((): void => {
          this.store.pushPage('settings');
        })
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({
      top: this.store.topSafeVp + Space.xs,
      bottom: Space.xs,
      left: Space.md,
      right: Space.xs
    })
    .backgroundColor($r('app.color.bg_primary'))
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  ShareBannerCard() {
    Row({ space: Space.xs }) {
      SymbolGlyph(SysIcons.SHARE)
        .fontSize(Type.subtitle)
        .fontColor([$r('app.color.accent_text')])

      Text('微信或文件管理器选「用其他应用打开」→ 棱镜密扫，1秒打码直接回传')
        .fontSize(Type.micro)
        .fontColor($r('app.color.ink_secondary'))
        .lineHeight(18)
        .layoutWeight(1)

      Row() {
        Image(SysIcons.CLOSE)
          .width(16)
          .height(16)
          .fillColor($r('app.color.ink_muted'))
      }
      .width(32)
      .height(32)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .accessibilityText('关闭提示')
      .onClick((): void => {
        this.showShareBanner = false;
      })
    }
    .width('100%')
    .padding({ left: Space.sm, right: Space.xs, top: Space.xs, bottom: Space.xs })
    .borderRadius(Radius.control)
    .backgroundColor($r('app.color.bg_subtle'))
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  HeroRedactionCard() {
    Column({ space: Space.sm }) {
      Row({ space: Space.sm }) {
        Column() {
          SymbolGlyph(SysIcons.VIEWFINDER)
            .fontSize(Type.title)
            .fontColor([$r('app.color.accent_text')])
        }
        .width(44)
        .height(44)
        .borderRadius(Radius.control)
        .backgroundColor($r('app.color.accent_soft'))
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)

        Column({ space: Space.xxs }) {
          Text('证件与截图智能打码')
            .fontSize(Type.subtitle)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ink_primary'))
          Text('本地规则与离线 OCR 检出 · 防盗斜铺水印 · 抹除 EXIF 定位')
            .fontSize(Type.caption)
            .fontColor($r('app.color.ink_secondary'))
            .lineHeight(18)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: Space.sm }) {
        Button() {
          Row({ space: Space.xs }) {
            SymbolGlyph(SysIcons.CAMERA_FILL)
              .fontSize(Type.subtitle)
              .fontColor([$r('app.color.on_accent')])
            Text('拍照扫描')
              .fontSize(Type.body)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.on_accent'))
          }
          .alignItems(VerticalAlign.Center)
        }
        .type(ButtonType.Normal)
        .layoutWeight(1)
        .height(46)
        .borderRadius(Radius.control)
        .backgroundColor($r('app.color.accent_solid'))
        .onClick((): void => {
          this.store.captureAndOpenImageEditor().catch((): void => {});
        })

        Button() {
          Row({ space: Space.xs }) {
            SymbolGlyph(SysIcons.PICTURE)
              .fontSize(Type.subtitle)
              .fontColor([$r('app.color.ink_primary')])
            Text('从相册导入')
              .fontSize(Type.body)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.ink_primary'))
          }
          .alignItems(VerticalAlign.Center)
        }
        .type(ButtonType.Normal)
        .layoutWeight(1)
        .height(46)
        .borderRadius(Radius.control)
        .backgroundColor($r('app.color.bg_subtle'))
        .onClick((): void => {
          this.store.pickAndOpenImageEditor().catch((): void => {});
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding(Space.md)
    .borderRadius(Radius.hero)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 1, color: $r('app.color.line_subtle') })
    .shadow(ShadowStyle.OUTER_DEFAULT_XS)
  }

  @Builder
  SecondaryGridCards() {
    Row({ space: Space.sm }) {
      Column({ space: Space.xs }) {
        Column() {
          SymbolGlyph(SysIcons.DOC_TEXT)
            .fontSize(Type.title)
            .fontColor([$r('app.color.accent_text')])
        }
        .width(40)
        .height(40)
        .borderRadius(Radius.control)
        .backgroundColor($r('app.color.accent_soft'))
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)

        Text('PDF 物理真脱敏')
          .fontSize(Type.body)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text('擦除底层文字 · 剥离元数据 · 合并压缩')
          .fontSize(Type.micro)
          .fontColor($r('app.color.ink_secondary'))
          .lineHeight(17)
          .maxLines(2)

        StatusPill({
          label: this.pdfQuotaLabel(),
          bgColor: $r('app.color.bg_subtle'),
          fgColor: $r('app.color.ink_secondary')
        })
      }
      .layoutWeight(1)
      .padding(Space.md)
      .borderRadius(Radius.card)
      .backgroundColor($r('app.color.bg_card'))
      .border({ width: 1, color: $r('app.color.line_subtle') })
      .shadow(ShadowStyle.OUTER_DEFAULT_XS)
      .alignItems(HorizontalAlign.Start)
      .onClick((): void => {
        this.store.pickAndOpenPdfEditor().catch((): void => {});
      })

      Column({ space: Space.xs }) {
        Column() {
          SymbolGlyph(SysIcons.LIST_SQUARE)
            .fontSize(Type.title)
            .fontColor([$r('app.color.vault_teal_text')])
        }
        .width(40)
        .height(40)
        .borderRadius(Radius.control)
        .backgroundColor($r('app.color.vault_teal_soft'))
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)

        Text('电子发票离线 OCR')
          .fontSize(Type.body)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text('提取金额税号 · 校对并导出 CSV')
          .fontSize(Type.micro)
          .fontColor($r('app.color.ink_secondary'))
          .lineHeight(17)
          .maxLines(2)

        StatusPill({
          label: this.invoiceQuotaLabel(),
          bgColor: $r('app.color.vault_teal_soft'),
          fgColor: $r('app.color.vault_teal_text')
        })
      }
      .layoutWeight(1)
      .padding(Space.md)
      .borderRadius(Radius.card)
      .backgroundColor($r('app.color.bg_card'))
      .border({ width: 1, color: $r('app.color.line_subtle') })
      .shadow(ShadowStyle.OUTER_DEFAULT_XS)
      .alignItems(HorizontalAlign.Start)
      .onClick((): void => {
        this.store.switchTab(1);
      })
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  RecentItemCard(item: RecentRedactItem) {
    Row({ space: Space.sm }) {
      Column() {
        SymbolGlyph(item.sourceType === 'pdf' ? SysIcons.DOC_TEXT : SysIcons.PICTURE_FILL)
          .fontSize(Type.title)
          .fontColor([item.sourceType === 'pdf' ? $r('app.color.ink_primary') : $r('app.color.accent_text')])
      }
      .width(44)
      .height(44)
      .borderRadius(Radius.control)
      .backgroundColor($r('app.color.bg_subtle'))
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)

      Column({ space: Space.xxs }) {
        Text(item.title)
          .fontSize(Type.body)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.ink_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Row({ space: Space.xs }) {
          StatusPill({
            label: item.sourceType === 'pdf' ? '物理真脱敏' : (item.exifStripped ? '已抹除 EXIF' : '已脱敏'),
            bgColor: $r('app.color.vault_teal_soft'),
            fgColor: $r('app.color.vault_teal_text')
          })
          Text(`已遮罩 ${item.redactedCount} 处 · ${formatRelativeTime(item.createdAt)}`)
            .fontSize(Type.micro)
            .fontColor($r('app.color.ink_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Row() {
        SymbolGlyph(SysIcons.SHARE)
          .fontSize(Type.subtitle)
          .fontColor([$r('app.color.accent_text')])
      }
      .width(40)
      .height(40)
      .borderRadius(Radius.pill)
      .backgroundColor($r('app.color.accent_soft'))
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .accessibilityText('分享文件')
      .onClick((): void => {
        if (item.outputUri.length > 0) {
          this.store.shareFile(item.outputUri, item.title, item.sourceType).catch((): void => {});
        } else {
          this.store.showToast('该记录为内存演示项，请先保存或重新导出');
        }
      })
    }
    .width('100%')
    .padding(Space.sm)
    .borderRadius(Radius.card)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 1, color: $r('app.color.line_subtle') })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column() {
      this.TopHeader()

      Scroll() {
        Column({ space: Space.md }) {
          if (this.showShareBanner) {
            this.ShareBannerCard()
          }

          this.HeroRedactionCard()
          this.SecondaryGridCards()

          if (this.store.biometricLockEnabled) {
            Row({ space: Space.xs }) {
              SymbolGlyph(SysIcons.LOCK_CLOSED)
                .fontSize(Type.subtitle)
                .fontColor([$r('app.color.vault_teal_text')])
              Text('隐私保险箱已开启自动上锁')
                .fontSize(Type.caption)
                .fontColor($r('app.color.ink_secondary'))
                .layoutWeight(1)
              Text('立即锁定')
                .fontSize(Type.caption)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.accent_text'))
                .padding({ left: Space.sm, right: Space.sm, top: Space.xxs, bottom: Space.xxs })
                .borderRadius(Radius.pill)
                .backgroundColor($r('app.color.accent_soft'))
                .onClick((): void => {
                  this.store.onAppBackground();
                })
            }
            .width('100%')
            .padding({ left: Space.sm, right: Space.sm, top: Space.xs, bottom: Space.xs })
            .borderRadius(Radius.card)
            .backgroundColor($r('app.color.bg_card'))
            .border({ width: 1, color: $r('app.color.line_subtle') })
            .alignItems(VerticalAlign.Center)
          }

          Row() {
            Text('最近本地处理')
              .fontSize(Type.subtitle)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.ink_primary'))
              .layoutWeight(1)

            if (this.store.recentItems.length > 0) {
              Text('一键清空')
                .fontSize(Type.caption)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.danger_text'))
                .padding({ left: Space.xs, right: Space.xs, top: Space.xxs, bottom: Space.xxs })
                .onClick((): void => {
                  this.confirmClearRecent();
                })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.store.recentItems.length === 0) {
            EmptyStateView({
              icon: SysIcons.PRIVACY_SHIELD,
              title: '本地隐私沙盒暂无临时文件',
              subtitle: '所有文档与图片仅保存在您的设备本机，绝不上传至任何服务器',
              ctaLabel: '从相册导入体验脱敏',
              onCtaClick: (): void => {
                this.store.pickAndOpenImageEditor().catch((): void => {});
              }
            })
          } else {
            Column({ space: Space.xs }) {
              ForEach(this.store.recentItems, (item: RecentRedactItem) => {
                this.RecentItemCard(item)
              }, (item: RecentRedactItem): string => item.id)
            }
            .width('100%')
          }
        }
        .width('100%')
        .padding({ left: Space.md, right: Space.md, top: Space.xs, bottom: Space.lg })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_primary'))
  }
}
