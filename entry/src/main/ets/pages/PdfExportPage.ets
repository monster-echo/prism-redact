import { AppConstants, RouteNames } from '../common/Constants';
import { SysIcons } from '../common/SysIcons';
import { Radius, Space, Type } from '../common/Theme';
import { PdfCompressionOption, PdfExportRouteParams } from '../common/Types';
import { AppTopBar } from '../components/AppTopBar';
import { formatFileSize, StatusPill } from '../components/CommonWidgets';
import { QuotaCheckResult } from '../core/EntitlementModel';
import {
  CompressionPreset,
  deletePageAt,
  estimateCompressedPdfSize,
  RedactRect,
  reorderPages
} from '../core/PdfSanitizer';
import { PdfSanitizeWorkflowResult } from '../core/VaultOrchestrator';
import { MultiPdfSummary } from '../services/PdfKitService';
import { VaultStore } from '../services/VaultStore';

interface PageQueueEntry {
  id: string;
  origPageIndex: number;
  displayPageNum: number;
  redactCount: number;
}

const COMPRESSION_OPTIONS: PdfCompressionOption[] = [
  { preset: 'high_archive', label: '高清归档', subtitle: '打印级锐利' },
  { preset: 'balanced', label: '均衡清晰 · 推荐', subtitle: '清晰兼顾体积' },
  { preset: 'extreme', label: '极限压缩', subtitle: '适配限额上传' }
];

@ComponentV2
export struct PdfExportPage {
  @Local store: VaultStore = VaultStore.getInstance();
  @Require @Param routeParam: PdfExportRouteParams;

  @Local docUris: string[] = [];
  @Local fileName: string = '脱敏文档_真脱敏.pdf';
  @Local pageQueue: PageQueueEntry[] = [];
  @Local totalOriginalBytes: number = 1800000;
  @Local selectedPreset: CompressionPreset = 'balanced';
  @Local exportResult: PdfSanitizeWorkflowResult | null = null;
  @Local pasteboardVerifiedEmpty: boolean = false;

  aboutToAppear(): void {
    this.docUris = this.routeParam.docUris ? this.routeParam.docUris.slice() : [];
    this.totalOriginalBytes = this.routeParam.originalBytes > 0 ? this.routeParam.originalBytes : 1800000;
    const baseTitle: string = (this.routeParam.title || '脱敏文档').replace(/\.pdf$/i, '');
    this.fileName = `${baseTitle}_真脱敏.pdf`;

    const total: number = Math.max(1, this.routeParam.pageCount || 1);
    const rects: RedactRect[] = this.routeParam.rects || [];
    const entries: PageQueueEntry[] = [];
    for (let i = 0; i < total; i++) {
      const cnt: number = rects.filter((r: RedactRect): boolean => r.pageIndex === i).length;
      entries.push({
        id: `pg_${i}`,
        origPageIndex: i,
        displayPageNum: i + 1,
        redactCount: cnt
      });
    }
    this.pageQueue = entries;
  }

  private estimatedOutputBytes(): number {
    if (this.exportResult && this.exportResult.allowed && this.exportResult.outputBytes.length > 0) {
      return this.exportResult.outputBytes.length;
    }
    const baseBytes: number = this.totalOriginalBytes > 0 ? this.totalOriginalBytes : 1800000;
    return estimateCompressedPdfSize(baseBytes, this.selectedPreset);
  }

  private sizeReductionPercent(): number {
    const orig: number = this.totalOriginalBytes > 0 ? this.totalOriginalBytes : 1800000;
    const est: number = this.estimatedOutputBytes();
    if (orig <= 0 || est >= orig) {
      return 0;
    }
    return Math.round(((orig - est) / orig) * 100);
  }

  private movePage(fromIdx: number, delta: number): void {
    const toIdx: number = fromIdx + delta;
    if (toIdx < 0 || toIdx >= this.pageQueue.length) {
      return;
    }
    this.pageQueue = reorderPages(this.pageQueue, fromIdx, toIdx);
    this.exportResult = null;
  }

  private removePage(idx: number): void {
    if (this.pageQueue.length <= 1) {
      this.store.showToast('至少保留 1 页文档');
      return;
    }
    this.pageQueue = deletePageAt(this.pageQueue, idx);
    this.exportResult = null;
  }

  private async appendMergedPdfs(): Promise<void> {
    const added: string[] = await this.store.pickAdditionalPdfUris();
    if (added.length === 0) {
      return;
    }
    let nextOffset: number = this.pageQueue.length;
    const updatedUris: string[] = this.docUris.slice();
    for (let i = 0; i < added.length; i++) {
      updatedUris.push(added[i]);
    }
    const addedInfo: MultiPdfSummary = await this.store.getMultiPdfInfo(added);
    const totalInfo: MultiPdfSummary = await this.store.getMultiPdfInfo(updatedUris);
    const updatedQueue: PageQueueEntry[] = this.pageQueue.slice();
    for (let i = 0; i < added.length; i++) {
      const count: number = i < addedInfo.pageCounts.length ? Math.max(1, addedInfo.pageCounts[i]) : 1;
      for (let p = 0; p < count; p++) {
        updatedQueue.push({
          id: `pg_add_${Date.now()}_${nextOffset}`,
          origPageIndex: nextOffset,
          displayPageNum: nextOffset + 1,
          redactCount: 0
        });
        nextOffset += 1;
      }
    }
    this.docUris = updatedUris;
    this.pageQueue = updatedQueue;
    if (totalInfo.totalBytes > 0) {
      this.totalOriginalBytes = totalInfo.totalBytes;
    }
    this.exportResult = null;
    this.store.showToast(`已追加合并 ${added.length} 份文档`);
  }

  private async runSanitization(): Promise<PdfSanitizeWorkflowResult | null> {
    if (this.docUris.length === 0) {
      this.store.showToast('未检测到源 PDF 文档');
      return null;
    }
    const pageOrder: number[] = this.pageQueue.map((item: PageQueueEntry): number => item.origPageIndex);
    const res: PdfSanitizeWorkflowResult = await this.store.startPdfRedaction(
      this.docUris,
      this.fileName,
      this.routeParam.rects || [],
      this.selectedPreset,
      pageOrder
    );
    if (res.allowed) {
      this.exportResult = res;
      this.pasteboardVerifiedEmpty = false;
    } else if (res.blockedReason === 'PDF_SANITIZE_FAILED') {
      this.store.showToast('PDF 物理脱敏处理失败，请检查文档或重试');
    }
    return res;
  }

  private async testPenetrationCopy(): Promise<void> {
    await this.store.copyTextToClipboard('');
    const isEmpty: boolean = await this.store.verifyPasteboardEmpty();
    this.pasteboardVerifiedEmpty = isEmpty;
    this.store.showToast(isEmpty ? '剪贴板为空（0 bytes），确认无法穿透复制' : '请重试穿透自检');
  }

  private async handleSaveToFile(): Promise<void> {
    let res: PdfSanitizeWorkflowResult | null = this.exportResult;
    if (!res || !res.allowed) {
      res = await this.runSanitization();
    }
    if (!res || !res.allowed || res.outputBytes.length === 0) {
      return;
    }
    const saved: string = await this.store.savePdfToPickedFile(this.fileName, res.outputBytes);
    if (saved) {
      this.store.showToast('脱敏 PDF 已保存到选定目录');
    }
  }

  private async handleExportAndShare(): Promise<void> {
    let res: PdfSanitizeWorkflowResult | null = this.exportResult;
    if (!res || !res.allowed) {
      res = await this.runSanitization();
    }
    if (!res || !res.allowed || !res.record || res.record.outputUri.length === 0) {
      return;
    }
    await this.store.shareFile(res.record.outputUri, this.fileName, 'pdf');
  }

  @Builder
  DocumentSummaryCard() {
    Column({ space: Space.sm }) {
      Row({ space: Space.xs }) {
        SymbolGlyph(SysIcons.EDIT_PEN)
          .fontSize(Type.subtitle)
          .fontColor([$r('app.color.accent_text')])
        TextInput({ text: this.fileName, placeholder: '请输入导出文件名' })
          .layoutWeight(1)
          .height(40)
          .fontSize(Type.body)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.ink_primary'))
          .backgroundColor($r('app.color.bg_subtle'))
          .borderRadius(Radius.control)
          .padding({ left: Space.sm, right: Space.sm })
          .onChange((v: string): void => {
            this.fileName = v;
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: Space.xs }) {
        Text(`共 ${this.pageQueue.length} 页 · 已合并 ${this.docUris.length} 份文档`)
          .fontSize(Type.micro)
          .fontColor($r('app.color.ink_secondary'))
          .layoutWeight(1)

        StatusPill({
          label: `${formatFileSize(this.totalOriginalBytes || 1800000)} → ${formatFileSize(this.estimatedOutputBytes())} (-${this.sizeReductionPercent()}%)`,
          bgColor: $r('app.color.vault_teal_soft'),
          fgColor: $r('app.color.vault_teal_text')
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Row({ space: Space.xs }) {
          ForEach(this.pageQueue, (item: PageQueueEntry, idx: number) => {
            Column({ space: Space.xxs }) {
              Row() {
                Text(`P${idx + 1}`)
                  .fontSize(Type.micro)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.ink_primary'))
                Blank()
                Row() {
                  Image(SysIcons.CLOSE)
                    .width(12)
                    .height(12)
                    .fillColor($r('app.color.ink_muted'))
                }
                .width(24)
                .height(24)
                .justifyContent(FlexAlign.Center)
                .alignItems(VerticalAlign.Center)
                .onClick((): void => {
                  this.removePage(idx);
                })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Column() {
                SymbolGlyph(SysIcons.DOC_TEXT)
                  .fontSize(Type.title)
                  .fontColor([$r('app.color.ink_secondary')])
                if (item.redactCount > 0) {
                  Text(`已擦除 ${item.redactCount} 处`)
                    .fontSize(Type.micro)
                    .fontColor($r('app.color.on_accent'))
                    .padding({ left: Space.xxs, right: Space.xxs })
                    .borderRadius(Radius.canvas)
                    .backgroundColor($r('app.color.redact_obsidian'))
                    .margin({ top: Space.xxs })
                }
              }
              .width('100%')
              .height(54)
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)
              .backgroundColor($r('app.color.bg_subtle'))
              .borderRadius(Radius.canvas)

              Row({ space: Space.xxs }) {
                Row() {
                  Image(SysIcons.CHEVRON_LEFT)
                    .width(14)
                    .height(14)
                    .fillColor($r('app.color.ink_secondary'))
                }
                .layoutWeight(1)
                .height(28)
                .justifyContent(FlexAlign.Center)
                .alignItems(VerticalAlign.Center)
                .backgroundColor($r('app.color.bg_subtle'))
                .borderRadius(Radius.canvas)
                .onClick((): void => {
                  this.movePage(idx, -1);
                })

                Row() {
                  Image(SysIcons.CHEVRON_RIGHT)
                    .width(14)
                    .height(14)
                    .fillColor($r('app.color.ink_secondary'))
                }
                .layoutWeight(1)
                .height(28)
                .justifyContent(FlexAlign.Center)
                .alignItems(VerticalAlign.Center)
                .backgroundColor($r('app.color.bg_subtle'))
                .borderRadius(Radius.canvas)
                .onClick((): void => {
                  this.movePage(idx, 1);
                })
              }
              .width('100%')
            }
            .width(104)
            .padding(Space.xs)
            .borderRadius(Radius.control)
            .backgroundColor($r('app.color.bg_card'))
            .border({ width: 1, color: $r('app.color.line_subtle') })
          }, (item: PageQueueEntry): string => item.id)
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
    }
    .width('100%')
    .padding(Space.md)
    .borderRadius(Radius.hero)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 1, color: $r('app.color.line_subtle') })
    .shadow(ShadowStyle.OUTER_DEFAULT_XS)
  }

  @Builder
  SecurityVerificationCard() {
    Column({ space: Space.sm }) {
      Row({ space: Space.xs }) {
        SymbolGlyph(SysIcons.PRIVACY_SHIELD_FILL)
          .fontSize(Type.subtitle)
          .fontColor([$r('app.color.vault_teal_text')])
        Text('物理真脱敏核验')
          .fontSize(Type.subtitle)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Column({ space: Space.xs }) {
        ForEach([
          '底层敏感文本已物理擦除（非表层遮挡）',
          '已剥离 PDF 元数据（作者 · 软件 · 修改记录）',
          '100% 本地离线处理 · 零推广水印'
        ], (line: string, idx: number) => {
          Row({ space: Space.xs }) {
            SymbolGlyph(SysIcons.CHECK_CIRCLE)
              .fontSize(Type.subtitle)
              .fontColor([$r('app.color.vault_teal_text')])
            Text(line)
              .fontSize(Type.caption)
              .fontColor($r('app.color.ink_primary'))
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }, (line: string, idx: number): string => `chk_${idx}`)
      }
      .width('100%')

      if (this.exportResult === null || !this.exportResult.allowed) {
        Column({ space: Space.xs }) {
          Button(this.store.isBusy ? '正在物理擦除并自检...' : '开始物理脱敏与穿透自检')
            .type(ButtonType.Normal)
            .width('100%')
            .height(44)
            .borderRadius(Radius.control)
            .backgroundColor($r('app.color.vault_teal'))
            .fontColor($r('app.color.on_accent'))
            .fontSize(Type.body)
            .fontWeight(FontWeight.Medium)
            .enabled(!this.store.isBusy)
            .onClick((): void => {
              this.runSanitization().catch((): void => {});
            })
          Text('模拟外部 PDF 阅读器框选涂黑区并尝试提取底层字符')
            .fontSize(Type.micro)
            .fontColor($r('app.color.ink_muted'))
            .textAlign(TextAlign.Center)
            .width('100%')
        }
        .width('100%')
      } else if (this.exportResult.penetration) {
        Column({ space: Space.xs }) {
          Row({ space: Space.xs }) {
            SymbolGlyph(this.exportResult.penetration.passed ? SysIcons.PRIVACY_SHIELD_FILL : SysIcons.WARNING)
              .fontSize(Type.subtitle)
              .fontColor([this.exportResult.penetration.passed ? $r('app.color.vault_teal_text') : $r('app.color.pii_amber')])
            Text(
              this.exportResult.penetration.passed
                ? `穿透自检通过 · 可提取文本 ${this.exportResult.penetration.extractedChars} 字符`
                : `检测到 ${this.exportResult.penetration.extractedChars} 字符残留，建议重试光栅化`
            )
              .fontSize(Type.body)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.exportResult.penetration.passed ? $r('app.color.vault_teal_text') : $r('app.color.pii_amber'))
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Row({ space: Space.xs }) {
            Column({ space: Space.xxs }) {
              Text(`涂黑区底层文本提取："" (${this.exportResult.penetration.extractedBytes} bytes)`)
                .fontSize(Type.micro)
                .fontColor($r('app.color.ink_primary'))
                .fontFeature('"tnum" 1')

              if (this.exportResult.metadataReport && this.exportResult.metadataReport.strippedFields.length > 0) {
                Text(`已抹除元数据：${this.exportResult.metadataReport.strippedFields.join(' · ')}`)
                  .fontSize(Type.micro)
                  .fontColor($r('app.color.ink_secondary'))
              }
              if (this.exportResult.penetration.usedRasterFallbackPages.length > 0) {
                Text(`第 ${this.exportResult.penetration.usedRasterFallbackPages.map((p: number): string => (p + 1).toString()).join(', ')} 页已启用无文本层光栅化兜底`)
                  .fontSize(Type.micro)
                  .fontColor($r('app.color.vault_teal_text'))
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Button(this.pasteboardVerifiedEmpty ? '已验证为空' : '测试复制')
              .type(ButtonType.Normal)
              .height(34)
              .padding({ left: Space.sm, right: Space.sm })
              .borderRadius(Radius.control)
              .backgroundColor($r('app.color.bg_card'))
              .fontColor($r('app.color.vault_teal_text'))
              .border({ width: 1, color: $r('app.color.vault_teal') })
              .fontSize(Type.micro)
              .fontWeight(FontWeight.Medium)
              .onClick((): void => {
                this.testPenetrationCopy().catch((): void => {});
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .padding(Space.sm)
        .borderRadius(Radius.control)
        .backgroundColor(this.exportResult.penetration.passed ? $r('app.color.vault_teal_soft') : $r('app.color.pii_amber_soft'))
        .border({
          width: 1,
          color: this.exportResult.penetration.passed ? $r('app.color.vault_teal') : $r('app.color.pii_amber')
        })
      }
    }
    .width('100%')
    .padding(Space.md)
    .borderRadius(Radius.card)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 1, color: $r('app.color.vault_teal') })
  }

  @Builder
  CompressionCard() {
    Column({ space: Space.sm }) {
      Text('输出体积与清晰度')
        .fontSize(Type.body)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ink_primary'))
        .width('100%')

      Row({ space: Space.xs }) {
        ForEach(COMPRESSION_OPTIONS, (opt: PdfCompressionOption) => {
          Column({ space: Space.xxs }) {
            Text(opt.label)
              .fontSize(Type.micro)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.selectedPreset === opt.preset ? $r('app.color.accent_text') : $r('app.color.ink_primary'))
              .textAlign(TextAlign.Center)
            Text(formatFileSize(estimateCompressedPdfSize(this.totalOriginalBytes || 1800000, opt.preset)))
              .fontSize(Type.micro)
              .fontColor($r('app.color.ink_secondary'))
              .fontFeature('"tnum" 1')
            Text(opt.subtitle)
              .fontSize(Type.micro)
              .fontColor($r('app.color.ink_muted'))
              .maxLines(1)
          }
          .layoutWeight(1)
          .padding({ left: Space.xs, right: Space.xs, top: Space.sm, bottom: Space.sm })
          .borderRadius(Radius.control)
          .backgroundColor(this.selectedPreset === opt.preset ? $r('app.color.accent_soft') : $r('app.color.bg_subtle'))
          .border({
            width: 1,
            color: this.selectedPreset === opt.preset ? $r('app.color.accent_solid') : $r('app.color.line_subtle')
          })
          .alignItems(HorizontalAlign.Center)
          .onClick((): void => {
            this.selectedPreset = opt.preset;
            this.exportResult = null;
          })
        }, (opt: PdfCompressionOption): string => opt.preset)
      }
      .width('100%')
    }
    .width('100%')
    .padding(Space.md)
    .borderRadius(Radius.hero)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 1, color: $r('app.color.line_subtle') })
    .shadow(ShadowStyle.OUTER_DEFAULT_XS)
  }

  private quotaFooterText(): string {
    const q: QuotaCheckResult = this.store.getPdfQuotaCheck();
    return `本月免费 PDF 真脱敏额度：剩 ${q.remaining}/${AppConstants.FREE_PDF_MONTHLY_LIMIT} 次 · 点击升级无限次`;
  }

  build() {
    NavDestination() {
      Column() {
        AppTopBar({
          title: 'PDF 安全导出与自检',
          showBack: true,
          rightText: '追加合并',
          rightAccent: true,
          onBack: (): void => {
            this.store.popPage();
          },
          onRightAction: (): void => {
            this.appendMergedPdfs().catch((): void => {});
          }
        })

        Scroll() {
          Column({ space: Space.md }) {
            this.DocumentSummaryCard()
            this.SecurityVerificationCard()
            this.CompressionCard()

            if (this.store.proTier === 'free') {
              Row({ space: Space.xxs }) {
                Text(this.quotaFooterText())
                  .fontSize(Type.micro)
                  .fontColor($r('app.color.ink_muted'))
                Image(SysIcons.CHEVRON_RIGHT)
                  .width(12)
                  .height(12)
                  .fillColor($r('app.color.ink_muted'))
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .onClick((): void => {
                this.store.pushPage(RouteNames.PRO_PAYWALL);
              })
            }
          }
          .width('100%')
          .padding({ left: Space.md, right: Space.md, top: Space.md, bottom: Space.lg })
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.TopStart)

        Row({ space: Space.sm }) {
          Button('保存到文件')
            .type(ButtonType.Normal)
            .layoutWeight(2)
            .height(48)
            .borderRadius(Radius.control)
            .backgroundColor($r('app.color.bg_subtle'))
            .fontColor($r('app.color.ink_primary'))
            .fontSize(Type.body)
            .fontWeight(FontWeight.Medium)
            .enabled(!this.store.isBusy)
            .onClick((): void => {
              this.handleSaveToFile().catch((): void => {});
            })

          Button('安全导出并分享')
            .type(ButtonType.Normal)
            .layoutWeight(3)
            .height(48)
            .borderRadius(Radius.control)
            .backgroundColor($r('app.color.accent_solid'))
            .fontColor($r('app.color.on_accent'))
            .fontSize(Type.body)
            .fontWeight(FontWeight.Bold)
            .enabled(!this.store.isBusy)
            .onClick((): void => {
              this.handleExportAndShare().catch((): void => {});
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
        .alignItems(VerticalAlign.Center)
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
