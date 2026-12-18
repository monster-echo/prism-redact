import { AppConstants, RouteNames } from '../common/Constants';
import { SysIcons } from '../common/SysIcons';
import { Radius, Space, Type } from '../common/Theme';
import { InvoiceFilterKind, InvoiceReviewRouteParams } from '../common/Types';
import { EmptyStateView, formatMoney, StatusPill } from '../components/CommonWidgets';
import { InvoiceRecord, InvoiceSummary } from '../core/InvoiceParser';
import { VaultStore } from '../services/VaultStore';

@ComponentV2
export struct InvoiceVaultTab {
  @Local store: VaultStore = VaultStore.getInstance();
  @Local filterKind: InvoiceFilterKind = 'all';

  private filteredInvoices(): InvoiceRecord[] {
    let list: InvoiceRecord[] = this.store.invoices.slice();
    if (this.filterKind === 'needs_review') {
      list = list.filter((inv: InvoiceRecord): boolean => inv.needsReview);
    } else if (this.filterKind === 'by_date') {
      list.sort((a: InvoiceRecord, b: InvoiceRecord): number =>
        (b.issueDate || '').localeCompare(a.issueDate || '')
      );
    }
    return list;
  }

  private isAllSelected(): boolean {
    if (this.store.invoices.length === 0) {
      return false;
    }
    return this.store.invoices.every((inv: InvoiceRecord): boolean => inv.selected);
  }

  @Builder
  ImportMenuBuilder() {
    Menu() {
      MenuItem({ content: '选择电子发票 PDF' })
        .onClick((): void => {
          this.store.pickAndImportInvoices('pdf').catch((): void => {});
        })
      MenuItem({ content: '从相册选票据图' })
        .onClick((): void => {
          this.store.pickAndImportInvoices('image').catch((): void => {});
        })
      MenuItem({ content: '拍照扫描清晰票据' })
        .onClick((): void => {
          this.store.captureAndImportInvoice().catch((): void => {});
        })
    }
  }

  @Builder
  TopHeader() {
    Row({ space: Space.xs }) {
      Row({ space: Space.xs }) {
        Text('发票台')
          .fontSize(Type.title)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
          .maxLines(1)

        StatusPill({
          label: '纯离线 OCR',
          icon: SysIcons.PRIVACY_SHIELD_FILL,
          bgColor: $r('app.color.vault_teal_soft'),
          fgColor: $r('app.color.vault_teal_text')
        })
      }
      .layoutWeight(1)
      .alignItems(VerticalAlign.Center)

      Row({ space: Space.xxs }) {
        Button() {
          Row({ space: Space.xxs }) {
            SymbolGlyph(SysIcons.PLUS)
              .fontSize(Type.caption)
              .fontColor([$r('app.color.on_accent')])
            Text('导入')
              .fontSize(Type.caption)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.on_accent'))
          }
          .alignItems(VerticalAlign.Center)
        }
        .type(ButtonType.Normal)
        .height(36)
        .padding({ left: Space.sm, right: Space.sm })
        .borderRadius(Radius.pill)
        .backgroundColor($r('app.color.accent_solid'))
        .bindMenu(this.ImportMenuBuilder())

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
  SummaryKpiCard(summary: InvoiceSummary) {
    Row({ space: Space.sm }) {
      Column({ space: Space.xxs }) {
        Text('本次待导出价税合计')
          .fontSize(Type.micro)
          .fontColor($r('app.color.ink_secondary'))
        Text(formatMoney(summary.totalAmount))
          .fontSize(Type.display)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
          .fontFeature('"tnum" 1')
          .maxLines(1)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Column({ space: Space.xxs }) {
        Text(`共 ${summary.count} 张发票`)
          .fontSize(Type.caption)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.ink_primary'))
        Text(`税额 ${formatMoney(summary.totalTax)}`)
          .fontSize(Type.micro)
          .fontColor($r('app.color.ink_secondary'))
          .fontFeature('"tnum" 1')

        if (summary.needsReviewCount > 0) {
          Text(`待核对 ${summary.needsReviewCount} 张`)
            .fontSize(Type.micro)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.pii_amber'))
            .padding({ left: Space.xs, right: Space.xs, top: Space.xxs, bottom: Space.xxs })
            .borderRadius(Radius.pill)
            .backgroundColor($r('app.color.pii_amber_soft'))
            .onClick((): void => {
              this.filterKind = this.filterKind === 'needs_review' ? 'all' : 'needs_review';
            })
        } else {
          StatusPill({
            label: '全部已核验',
            bgColor: $r('app.color.vault_teal_soft'),
            fgColor: $r('app.color.vault_teal_text')
          })
        }
      }
      .alignItems(HorizontalAlign.End)
    }
    .width('100%')
    .padding(Space.md)
    .borderRadius(Radius.hero)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 1, color: $r('app.color.line_subtle') })
    .shadow(ShadowStyle.OUTER_DEFAULT_XS)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  FilterRow(summary: InvoiceSummary) {
    Row({ space: Space.xs }) {
      Text(`全部 (${summary.count})`)
        .fontSize(Type.micro)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.filterKind === 'all' ? $r('app.color.on_accent') : $r('app.color.ink_secondary'))
        .padding({ left: Space.sm, right: Space.sm, top: Space.xs, bottom: Space.xs })
        .borderRadius(Radius.pill)
        .backgroundColor(this.filterKind === 'all' ? $r('app.color.accent_solid') : $r('app.color.bg_card'))
        .border({ width: 1, color: this.filterKind === 'all' ? $r('app.color.accent_solid') : $r('app.color.line_subtle') })
        .onClick((): void => {
          this.filterKind = 'all';
        })

      Text(`待核对 (${summary.needsReviewCount})`)
        .fontSize(Type.micro)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.filterKind === 'needs_review' ? $r('app.color.on_accent') : $r('app.color.pii_amber'))
        .padding({ left: Space.sm, right: Space.sm, top: Space.xs, bottom: Space.xs })
        .borderRadius(Radius.pill)
        .backgroundColor(this.filterKind === 'needs_review' ? $r('app.color.pii_amber_solid') : $r('app.color.bg_card'))
        .border({ width: 1, color: this.filterKind === 'needs_review' ? $r('app.color.pii_amber_solid') : $r('app.color.line_subtle') })
        .onClick((): void => {
          this.filterKind = 'needs_review';
        })

      Text('按开票日期')
        .fontSize(Type.micro)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.filterKind === 'by_date' ? $r('app.color.on_accent') : $r('app.color.ink_secondary'))
        .padding({ left: Space.sm, right: Space.sm, top: Space.xs, bottom: Space.xs })
        .borderRadius(Radius.pill)
        .backgroundColor(this.filterKind === 'by_date' ? $r('app.color.accent_solid') : $r('app.color.bg_card'))
        .border({ width: 1, color: this.filterKind === 'by_date' ? $r('app.color.accent_solid') : $r('app.color.line_subtle') })
        .onClick((): void => {
          this.filterKind = 'by_date';
        })

      Blank()

      if (this.store.invoices.length > 1) {
        Text('去重')
          .fontSize(Type.micro)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.accent_text'))
          .padding({ left: Space.sm, right: Space.sm, top: Space.xs, bottom: Space.xs })
          .borderRadius(Radius.pill)
          .backgroundColor($r('app.color.accent_soft'))
          .onClick((): void => {
            this.store.deduplicateInvoices().catch((): void => {});
          })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  InvoiceItemCard(item: InvoiceRecord) {
    Column({ space: Space.xs }) {
      Row({ space: Space.xs }) {
        Checkbox({ name: item.id, group: 'inv_select' })
          .select(item.selected)
          .selectedColor($r('app.color.accent_solid'))
          .width(20)
          .height(20)
          .onChange((checked: boolean): void => {
            if (checked !== item.selected) {
              this.store.toggleInvoiceSelected(item.id);
            }
          })

        Text(item.sellerName.length > 0 ? item.sellerName : item.fileName)
          .fontSize(Type.body)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Text(formatMoney(item.totalAmount))
          .fontSize(Type.subtitle)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
          .fontFeature('"tnum" 1')
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: Space.sm }) {
        Text(`日期：${item.issueDate || '待确认'}`)
          .fontSize(Type.micro)
          .fontColor(item.issueDate ? $r('app.color.ink_secondary') : $r('app.color.pii_amber'))
          .fontFeature('"tnum" 1')
          .layoutWeight(1)
        Text(`税额：${formatMoney(item.taxAmount)}`)
          .fontSize(Type.micro)
          .fontColor($r('app.color.ink_secondary'))
          .fontFeature('"tnum" 1')
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: Space.sm }) {
        Text(`税号：${item.sellerTaxId || '待确认'}`)
          .fontSize(Type.micro)
          .fontColor(item.sellerTaxId ? $r('app.color.ink_secondary') : $r('app.color.pii_amber'))
          .fontFeature('"tnum" 1')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(`票号：${item.invoiceNumber || '待确认'}`)
          .fontSize(Type.micro)
          .fontColor(item.invoiceNumber ? $r('app.color.ink_secondary') : $r('app.color.pii_amber'))
          .fontFeature('"tnum" 1')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: Space.xs }) {
        StatusPill({
          label: item.needsReview ? '请核对原图' : (item.sourceType === 'pdf' ? '电子发票 · 已核验' : '票据图 · 已核验'),
          bgColor: item.needsReview ? $r('app.color.pii_amber_soft') : $r('app.color.vault_teal_soft'),
          fgColor: item.needsReview ? $r('app.color.pii_amber') : $r('app.color.vault_teal_text')
        })

        Blank()

        Text('复制')
          .fontSize(Type.micro)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.ink_secondary'))
          .padding({ left: Space.sm, right: Space.sm, top: Space.xxs, bottom: Space.xxs })
          .borderRadius(Radius.pill)
          .backgroundColor($r('app.color.bg_subtle'))
          .onClick((): void => {
            const summaryLine: string =
              `${item.sellerName || item.fileName} | 发票号 ${item.invoiceNumber || '-'} | 税号 ${item.sellerTaxId || '-'} | ${item.issueDate || '-'} | 价税合计 ¥${item.totalAmount.toFixed(2)}`;
            this.store.copyTextToClipboard(summaryLine).then((ok: boolean): void => {
              this.store.showToast(ok ? '已复制该张发票字段' : '复制失败');
            }).catch((): void => {});
          })

        Text('对照原图校对')
          .fontSize(Type.micro)
          .fontWeight(FontWeight.Medium)
          .fontColor(item.needsReview ? $r('app.color.pii_amber') : $r('app.color.accent_text'))
          .padding({ left: Space.sm, right: Space.sm, top: Space.xxs, bottom: Space.xxs })
          .borderRadius(Radius.pill)
          .backgroundColor(item.needsReview ? $r('app.color.pii_amber_soft') : $r('app.color.accent_soft'))
          .onClick((): void => {
            const param: InvoiceReviewRouteParams = { invoiceId: item.id };
            this.store.pushPage(RouteNames.INVOICE_REVIEW, param);
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding(Space.sm)
    .borderRadius(Radius.card)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 1, color: item.needsReview ? $r('app.color.pii_amber') : $r('app.color.line_subtle') })
  }

  build() {
    Column() {
      this.TopHeader()

      Scroll() {
        Column({ space: Space.md }) {
          this.SummaryKpiCard(this.store.getInvoiceSummary())

          if (this.store.invoices.length > 0) {
            this.FilterRow(this.store.getInvoiceSummary())
          }

          if (this.store.isBusy) {
            Row({ space: Space.sm }) {
              LoadingProgress()
                .width(24)
                .height(24)
                .color($r('app.color.accent_solid'))
              Text('正在本机离线 OCR 识别票据字段...')
                .fontSize(Type.caption)
                .fontColor($r('app.color.ink_secondary'))
            }
            .width('100%')
            .padding(Space.sm)
            .borderRadius(Radius.card)
            .backgroundColor($r('app.color.bg_card'))
            .alignItems(VerticalAlign.Center)
          }

          if (this.filteredInvoices().length === 0) {
            EmptyStateView({
              icon: SysIcons.DOC_TEXT,
              title: this.store.invoices.length === 0 ? '尚未导入电子发票' : '当前筛选无待核对发票',
              subtitle: this.store.invoices.length === 0
                ? `导入标准电子发票 PDF 或清晰票据，断网离线提取金额、税号与日期并导出 CSV（免费版每日 ${AppConstants.FREE_INVOICE_DAILY_LIMIT} 张）`
                : '可切换筛选条件查看全部已导入发票',
              ctaLabel: this.store.invoices.length === 0 ? '选择电子发票 PDF' : '查看全部发票',
              onCtaClick: (): void => {
                if (this.store.invoices.length === 0) {
                  this.store.pickAndImportInvoices('pdf').catch((): void => {});
                } else {
                  this.filterKind = 'all';
                }
              }
            })
          } else {
            Column({ space: Space.sm }) {
              ForEach(this.filteredInvoices(), (item: InvoiceRecord) => {
                this.InvoiceItemCard(item)
              }, (item: InvoiceRecord): string =>
                `${item.id}_${item.sellerName}_${item.sellerTaxId}_${item.invoiceNumber}_${item.issueDate}_${item.taxAmount.toFixed(2)}_${item.totalAmount.toFixed(2)}_${item.needsReview ? '1' : '0'}_${item.selected ? '1' : '0'}`
              )
            }
            .width('100%')
          }

          Text('v1.0.0 支持标准电子发票与清晰票据离线导 CSV；全能工作台版将于 v1.1 免费升级纸质小票明细重构与 .xlsx 导出。')
            .fontSize(Type.micro)
            .fontColor($r('app.color.ink_muted'))
            .lineHeight(18)
            .width('100%')
            .padding({ top: Space.xs, bottom: Space.sm })
        }
        .width('100%')
        .padding({ left: Space.md, right: Space.md, top: Space.xs, bottom: Space.md })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)

      if (this.store.invoices.length > 0) {
        Row({ space: Space.xs }) {
          Row({ space: Space.xxs }) {
            Checkbox({ name: 'select_all', group: 'inv_select_all' })
              .select(this.isAllSelected())
              .selectedColor($r('app.color.accent_solid'))
              .width(20)
              .height(20)
              .onChange((checked: boolean): void => {
                if (checked !== this.isAllSelected()) {
                  this.store.selectAllInvoices(checked);
                }
              })
            Text(`已选 ${this.store.getInvoiceSummary().selectedCount}/${this.store.invoices.length}`)
              .fontSize(Type.micro)
              .fontColor($r('app.color.ink_primary'))
              .fontFeature('"tnum" 1')
          }
          .alignItems(VerticalAlign.Center)

          Blank()

          Button('复制汇总')
            .type(ButtonType.Normal)
            .height(40)
            .padding({ left: Space.sm, right: Space.sm })
            .borderRadius(Radius.control)
            .backgroundColor($r('app.color.bg_subtle'))
            .fontColor($r('app.color.ink_primary'))
            .fontSize(Type.caption)
            .fontWeight(FontWeight.Medium)
            .onClick((): void => {
              this.store.copyInvoicesSummary().catch((): void => {});
            })

          Button() {
            Row({ space: Space.xxs }) {
              Text('导出 CSV')
                .fontSize(Type.caption)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.on_accent'))
              if (!this.store.canExportCsv()) {
                Text('PRO')
                  .fontSize(Type.micro)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.on_accent'))
                  .padding({ left: Space.xxs, right: Space.xxs })
                  .borderRadius(Radius.pill)
                  .backgroundColor($r('app.color.pro_gold_solid'))
              }
            }
            .alignItems(VerticalAlign.Center)
          }
          .type(ButtonType.Normal)
          .height(40)
          .padding({ left: Space.md, right: Space.md })
          .borderRadius(Radius.control)
          .backgroundColor($r('app.color.accent_solid'))
          .onClick((): void => {
            this.store.exportInvoicesCsv().catch((): void => {});
          })
        }
        .width('100%')
        .padding({ left: Space.md, right: Space.md, top: Space.xs, bottom: Space.xs })
        .backgroundColor($r('app.color.bg_card'))
        .border({ width: { top: 1 }, color: $r('app.color.line_subtle') })
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_primary'))
  }
}
