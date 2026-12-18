import { image } from '@kit.ImageKit';
import { SysIcons } from '../common/SysIcons';
import { Radius, Space, Type } from '../common/Theme';
import { InvoiceReviewRouteParams } from '../common/Types';
import { AppTopBar } from '../components/AppTopBar';
import { StatusPill } from '../components/CommonWidgets';
import { InvoiceRecord } from '../core/InvoiceParser';
import { TextOcrLine } from '../core/PiiDetector';
import { VaultStore } from '../services/VaultStore';

@ComponentV2
export struct InvoiceReviewPage {
  @Local store: VaultStore = VaultStore.getInstance();
  @Require @Param routeParam: InvoiceReviewRouteParams;

  @Local record: InvoiceRecord | null = null;
  @Local previewPixelMap: image.PixelMap | null = null;
  @Local showOcrRawStrip: boolean = false;
  @Local sellerName: string = '';
  @Local sellerTaxId: string = '';
  @Local invoiceNumber: string = '';
  @Local issueDate: string = '';
  @Local amountExclTaxStr: string = '0.00';
  @Local taxAmountStr: string = '0.00';
  @Local totalAmountStr: string = '0.00';

  aboutToAppear(): void {
    const found: InvoiceRecord | undefined = this.store.invoices.find(
      (item: InvoiceRecord): boolean => item.id === this.routeParam.invoiceId
    );
    if (found) {
      this.record = found;
      this.sellerName = found.sellerName;
      this.sellerTaxId = found.sellerTaxId;
      this.invoiceNumber = found.invoiceNumber;
      this.issueDate = found.issueDate;
      this.amountExclTaxStr = found.amountExclTax.toFixed(2);
      this.taxAmountStr = found.taxAmount.toFixed(2);
      this.totalAmountStr = found.totalAmount.toFixed(2);
      const hasSource: boolean = !!(found.sourceUri && found.sourceUri.length > 0);
      this.showOcrRawStrip = !hasSource;
      if (hasSource && found.sourceType === 'pdf' && found.sourceUri) {
        this.loadPdfPreview(found.sourceUri).catch((): void => {});
      }
    }
  }

  aboutToDisappear(): void {
    if (this.previewPixelMap) {
      this.previewPixelMap.release().catch((): void => {});
      this.previewPixelMap = null;
    }
  }

  private async loadPdfPreview(uri: string): Promise<void> {
    const pm: image.PixelMap | null = await this.store.renderPdfPage(uri, 0);
    if (pm) {
      if (this.previewPixelMap) {
        this.previewPixelMap.release().catch((): void => {});
      }
      this.previewPixelMap = pm;
    }
  }

  private parseMoney(raw: string): number {
    const val: number = parseFloat(raw.trim());
    return isNaN(val) ? 0 : Math.round(val * 100) / 100;
  }

  private isReconciled(): boolean {
    const excl: number = this.parseMoney(this.amountExclTaxStr);
    const tax: number = this.parseMoney(this.taxAmountStr);
    const total: number = this.parseMoney(this.totalAmountStr);
    return total > 0 && Math.abs(excl + tax - total) <= 0.02;
  }

  private isLineHighlighted(lineText: string): boolean {
    const trimmed: string = lineText.trim();
    if (trimmed.length === 0) {
      return false;
    }
    if (this.invoiceNumber && trimmed.includes(this.invoiceNumber)) {
      return true;
    }
    if (this.sellerTaxId && trimmed.includes(this.sellerTaxId)) {
      return true;
    }
    return trimmed.includes('合计') || trimmed.includes('税号') || trimmed.includes('发票号码');
  }

  private saveChanges(): void {
    if (!this.record) {
      return;
    }
    const excl: number = this.parseMoney(this.amountExclTaxStr);
    const tax: number = this.parseMoney(this.taxAmountStr);
    const total: number = this.parseMoney(this.totalAmountStr);
    const reasons: string[] = [];
    if (this.invoiceNumber.trim().length === 0) reasons.push('缺少发票号码');
    if (this.issueDate.trim().length === 0) reasons.push('缺少开票日期');
    if (this.sellerName.trim().length === 0) reasons.push('缺少销售方名称');
    if (this.sellerTaxId.trim().length === 0) reasons.push('缺少销售方税号');
    if (total <= 0) reasons.push('缺少价税合计金额');
    if (Math.abs(excl + tax - total) > 0.02) reasons.push('价税合计勾稽校验不一致');

    const updated: InvoiceRecord = {
      id: this.record.id,
      sourceType: this.record.sourceType,
      fileName: this.record.fileName,
      sourceUri: this.record.sourceUri,
      sellerName: this.sellerName.trim(),
      sellerTaxId: this.sellerTaxId.trim().toUpperCase(),
      invoiceNumber: this.invoiceNumber.trim(),
      issueDate: this.issueDate.trim(),
      amountExclTax: excl,
      taxAmount: tax,
      totalAmount: total,
      confidence: reasons.length === 0 ? 1.0 : this.record.confidence,
      needsReview: reasons.length > 0,
      reviewReasons: reasons,
      selected: this.record.selected,
      rawLines: this.record.rawLines
    };

    this.store.updateInvoice(updated).then((): void => {
      this.store.showToast('发票校对已保存并同步汇总');
      this.store.popPage();
    }).catch((): void => {});
  }

  @Builder
  FieldEditor(label: string, value: string, placeholder: string, onChange: (v: string) => void, numeric: boolean = false) {
    Column({ space: Space.xxs }) {
      Text(label)
        .fontSize(Type.micro)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.ink_secondary'))
      TextInput({ text: value, placeholder: placeholder })
        .width('100%')
        .height(44)
        .fontSize(Type.body)
        .fontColor($r('app.color.ink_primary'))
        .placeholderColor($r('app.color.ink_muted'))
        .backgroundColor($r('app.color.bg_subtle'))
        .borderRadius(Radius.control)
        .border({ width: 1, color: $r('app.color.line_subtle') })
        .padding({ left: Space.sm, right: Space.sm })
        .type(numeric ? InputType.NUMBER_DECIMAL : InputType.Normal)
        .onChange((val: string): void => {
          onChange(val);
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    NavDestination() {
      Column() {
        AppTopBar({
          title: '对照原图校对发票',
          showBack: true,
          rightText: '保存',
          rightAccent: true,
          onBack: (): void => {
            this.store.popPage();
          },
          onRightAction: (): void => {
            this.saveChanges();
          }
        })

        if (!this.record) {
          Column({ space: Space.sm }) {
            Text('未找到该发票记录')
              .fontSize(Type.subtitle)
              .fontColor($r('app.color.ink_secondary'))
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else {
          Scroll() {
            Column({ space: Space.md }) {
              Column({ space: Space.xs }) {
                Row({ space: Space.xs }) {
                  SymbolGlyph(SysIcons.DOC_TEXT)
                    .fontSize(Type.subtitle)
                    .fontColor([$r('app.color.accent_text')])
                  Text(this.record.fileName)
                    .fontSize(Type.body)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.ink_primary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  StatusPill({
                    label: this.record.sourceType === 'pdf' ? '电子发票 PDF' : '票据图像',
                    bgColor: $r('app.color.bg_subtle'),
                    fgColor: $r('app.color.ink_secondary')
                  })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                if (this.record.sourceUri && this.record.sourceUri.length > 0) {
                  Column({ space: Space.xs }) {
                    if (this.record.sourceType === 'image') {
                      Image(this.record.sourceUri)
                        .width('100%')
                        .height(220)
                        .objectFit(ImageFit.Contain)
                        .borderRadius(Radius.canvas)
                        .backgroundColor($r('app.color.bg_canvas_stage'))
                    } else if (this.previewPixelMap) {
                      Image(this.previewPixelMap)
                        .width('100%')
                        .height(220)
                        .objectFit(ImageFit.Contain)
                        .borderRadius(Radius.canvas)
                        .backgroundColor($r('app.color.bg_canvas_stage'))
                    } else {
                      Row({ space: Space.xs }) {
                        LoadingProgress()
                          .width(20)
                          .height(20)
                          .color($r('app.color.accent_solid'))
                        Text('正在渲染发票原件预览...')
                          .fontSize(Type.micro)
                          .fontColor($r('app.color.ink_secondary'))
                      }
                      .width('100%')
                      .height(120)
                      .borderRadius(Radius.canvas)
                      .backgroundColor($r('app.color.bg_canvas_stage'))
                      .justifyContent(FlexAlign.Center)
                      .alignItems(VerticalAlign.Center)
                    }

                    if (this.record.rawLines.length > 0) {
                      Row({ space: Space.xs }) {
                        Text(this.showOcrRawStrip ? '收起离线 OCR 原文摘录' : '展开离线 OCR 原文摘录（琥珀框标示关键字段）')
                          .fontSize(Type.micro)
                          .fontWeight(FontWeight.Medium)
                          .fontColor($r('app.color.accent_text'))
                          .layoutWeight(1)
                        Image(SysIcons.CHEVRON_RIGHT)
                          .width(14)
                          .height(14)
                          .fillColor($r('app.color.accent_text'))
                      }
                      .width('100%')
                      .padding({ top: Space.xxs, bottom: Space.xxs })
                      .alignItems(VerticalAlign.Center)
                      .onClick((): void => {
                        this.showOcrRawStrip = !this.showOcrRawStrip;
                      })
                    }
                  }
                  .width('100%')
                }

                if (this.showOcrRawStrip && this.record.rawLines.length > 0) {
                  Column({ space: Space.xxs }) {
                    Text('离线 OCR 原文摘录（琥珀框标示关键字段行）')
                      .fontSize(Type.micro)
                      .fontColor($r('app.color.ink_muted'))

                    ForEach(this.record.rawLines.slice(0, 10), (line: TextOcrLine, idx: number) => {
                      Text(line.text)
                        .fontSize(Type.micro)
                        .fontColor(this.isLineHighlighted(line.text) ? $r('app.color.pii_amber') : $r('app.color.ink_primary'))
                        .padding({ left: Space.xs, right: Space.xs, top: Space.xxs, bottom: Space.xxs })
                        .borderRadius(Radius.canvas)
                        .backgroundColor(this.isLineHighlighted(line.text) ? $r('app.color.pii_amber_soft') : $r('app.color.bg_subtle'))
                        .border({
                          width: 1,
                          color: this.isLineHighlighted(line.text) ? $r('app.color.pii_amber') : $r('app.color.transparent')
                        })
                        .width('100%')
                    }, (line: TextOcrLine, idx: number): string => `ocr_${idx}_${line.text}`)
                  }
                  .width('100%')
                  .padding({ top: Space.xs })
                  .alignItems(HorizontalAlign.Start)
                } else if (!this.record.sourceUri || this.record.sourceUri.length === 0) {
                  Text('暂无原件路径与 OCR 原文行记录，您可直接核对并补全下方结构化字段。')
                    .fontSize(Type.micro)
                    .fontColor($r('app.color.ink_muted'))
                }
              }
              .width('100%')
              .padding(Space.md)
              .borderRadius(Radius.card)
              .backgroundColor($r('app.color.bg_card'))
              .border({ width: 1, color: $r('app.color.line_subtle') })
              .alignItems(HorizontalAlign.Start)

              Row({ space: Space.xs }) {
                SymbolGlyph(this.isReconciled() ? SysIcons.CHECK_CIRCLE : SysIcons.WARNING)
                  .fontSize(Type.subtitle)
                  .fontColor([this.isReconciled() ? $r('app.color.vault_teal_text') : $r('app.color.pii_amber')])
                Text(
                  this.isReconciled()
                    ? '价税合计勾稽通过：不含税金额 + 税额 = 价税合计'
                    : '提示：不含税金额 + 税额 与 价税合计 存在差额，请对照原票核实'
                )
                  .fontSize(Type.micro)
                  .fontColor(this.isReconciled() ? $r('app.color.vault_teal_text') : $r('app.color.pii_amber'))
                  .layoutWeight(1)
              }
              .width('100%')
              .padding(Space.sm)
              .borderRadius(Radius.control)
              .backgroundColor(this.isReconciled() ? $r('app.color.vault_teal_soft') : $r('app.color.pii_amber_soft'))
              .alignItems(VerticalAlign.Center)

              Column({ space: Space.sm }) {
                this.FieldEditor('销售方 / 开票方名称', this.sellerName, '请输入开票方企业名称', (v: string): void => {
                  this.sellerName = v;
                })
                this.FieldEditor('销售方税号 / 统一社会信用代码', this.sellerTaxId, '15/18/20 位税号', (v: string): void => {
                  this.sellerTaxId = v;
                })
                this.FieldEditor('发票号码', this.invoiceNumber, '8 位或 20 位数字号码', (v: string): void => {
                  this.invoiceNumber = v;
                })
                this.FieldEditor('开票日期', this.issueDate, 'YYYY-MM-DD', (v: string): void => {
                  this.issueDate = v;
                })

                Row({ space: Space.sm }) {
                  Column() {
                    this.FieldEditor('不含税金额 (元)', this.amountExclTaxStr, '0.00', (v: string): void => {
                      this.amountExclTaxStr = v;
                    }, true)
                  }
                  .layoutWeight(1)

                  Column() {
                    this.FieldEditor('税额 (元)', this.taxAmountStr, '0.00', (v: string): void => {
                      this.taxAmountStr = v;
                    }, true)
                  }
                  .layoutWeight(1)
                }
                .width('100%')

                this.FieldEditor('价税合计 (元)', this.totalAmountStr, '0.00', (v: string): void => {
                  this.totalAmountStr = v;
                }, true)
              }
              .width('100%')
              .padding(Space.md)
              .borderRadius(Radius.card)
              .backgroundColor($r('app.color.bg_card'))
              .border({ width: 1, color: $r('app.color.line_subtle') })
            }
            .width('100%')
            .padding({ left: Space.md, right: Space.md, top: Space.md, bottom: Space.lg })
          }
          .layoutWeight(1)
          .width('100%')
          .align(Alignment.TopStart)

          Row({ space: Space.sm }) {
            Button('保存校对并更新台账')
              .type(ButtonType.Normal)
              .width('100%')
              .height(48)
              .borderRadius(Radius.control)
              .backgroundColor($r('app.color.accent_solid'))
              .fontColor($r('app.color.on_accent'))
              .fontSize(Type.subtitle)
              .fontWeight(FontWeight.Medium)
              .onClick((): void => {
                this.saveChanges();
              })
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
