import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { Radius, Space, Type } from '../common/Theme';
import { LegalDocKind } from '../common/Types';
import { AppTopBar } from '../components/AppTopBar';
import { VaultStore } from '../services/VaultStore';

interface LegalLineBlock {
  id: string;
  kind: 'title' | 'heading' | 'subheading' | 'bullet' | 'body' | 'divider';
  text: string;
}

@ComponentV2
export struct LegalDocPage {
  @Local store: VaultStore = VaultStore.getInstance();
  @Param docKind: LegalDocKind = 'privacy';
  @Local blocks: LegalLineBlock[] = [];
  @Local isLoading: boolean = true;

  private pageTitle(): string {
    if (this.docKind === 'terms') {
      return '用户协议';
    }
    if (this.docKind === 'permissions') {
      return '系统权限与能力清单';
    }
    return '隐私政策';
  }

  private cleanMarkdownInline(raw: string): string {
    return raw.replace(/\*\*/g, '').replace(/`/g, '').trim();
  }

  private parseMarkdown(raw: string): LegalLineBlock[] {
    const lines: string[] = raw.split(/\r?\n/);
    const out: LegalLineBlock[] = [];
    for (let i = 0; i < lines.length; i++) {
      const line: string = lines[i].trim();
      if (line.length === 0) {
        continue;
      }
      if (line === '---') {
        out.push({ id: `blk_${i}`, kind: 'divider', text: '' });
      } else if (line.startsWith('# ')) {
        out.push({ id: `blk_${i}`, kind: 'title', text: this.cleanMarkdownInline(line.slice(2)) });
      } else if (line.startsWith('## ')) {
        out.push({ id: `blk_${i}`, kind: 'heading', text: this.cleanMarkdownInline(line.slice(3)) });
      } else if (line.startsWith('### ')) {
        out.push({ id: `blk_${i}`, kind: 'subheading', text: this.cleanMarkdownInline(line.slice(4)) });
      } else if (line.startsWith('- ')) {
        out.push({ id: `blk_${i}`, kind: 'bullet', text: this.cleanMarkdownInline(line.slice(2)) });
      } else if (line.startsWith('|')) {
        if (/^\|[\s:|\-]+\|$/.test(line)) {
          continue;
        }
        const cells: string[] = line
          .split('|')
          .map((c: string): string => this.cleanMarkdownInline(c))
          .filter((c: string): boolean => c.length > 0);
        if (cells.length > 0) {
          out.push({ id: `blk_${i}`, kind: 'bullet', text: cells.join(' ｜ ') });
        }
      } else {
        out.push({ id: `blk_${i}`, kind: 'body', text: this.cleanMarkdownInline(line) });
      }
    }
    return out;
  }

  aboutToAppear(): void {
    this.loadDocument().catch((): void => {});
  }

  private async loadDocument(): Promise<void> {
    this.isLoading = true;
    try {
      const hostCtx: common.Context | undefined = this.getUIContext()?.getHostContext();
      if (hostCtx) {
        const fileName: string = `legal/${this.docKind}.md`;
        const bytes: Uint8Array = await hostCtx.resourceManager.getRawFileContent(fileName);
        const text: string = util.TextDecoder.create('utf-8').decodeToString(bytes);
        this.blocks = this.parseMarkdown(text);
      }
    } catch (_e) {
      this.blocks = [
        { id: 'fallback_1', kind: 'heading', text: this.pageTitle() },
        { id: 'fallback_2', kind: 'body', text: '文档加载失败，请返回重试。' }
      ];
    } finally {
      this.isLoading = false;
    }
  }

  build() {
    NavDestination() {
      Column() {
        AppTopBar({
          title: this.pageTitle(),
          showBack: true,
          onBack: (): void => {
            this.store.popPage();
          }
        })

        if (this.isLoading) {
          Column() {
            LoadingProgress()
              .width(32)
              .height(32)
              .color($r('app.color.accent_solid'))
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else {
          Scroll() {
            Column({ space: Space.sm }) {
              ForEach(this.blocks, (blk: LegalLineBlock) => {
                if (blk.kind === 'divider') {
                  Divider()
                    .color($r('app.color.line_subtle'))
                    .margin({ top: Space.xs, bottom: Space.xs })
                } else if (blk.kind === 'title') {
                  Text(blk.text)
                    .fontSize(Type.title)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.ink_primary'))
                    .width('100%')
                } else if (blk.kind === 'heading') {
                  Text(blk.text)
                    .fontSize(Type.subtitle)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.ink_primary'))
                    .margin({ top: Space.sm })
                    .width('100%')
                } else if (blk.kind === 'subheading') {
                  Text(blk.text)
                    .fontSize(Type.body)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.accent_text'))
                    .margin({ top: Space.xs })
                    .width('100%')
                } else if (blk.kind === 'bullet') {
                  Row({ space: Space.xs }) {
                    Column()
                      .width(6)
                      .height(6)
                      .margin({ top: Space.xs })
                      .borderRadius(Radius.pill)
                      .backgroundColor($r('app.color.accent_solid'))
                    Text(blk.text)
                      .fontSize(Type.body)
                      .fontColor($r('app.color.ink_secondary'))
                      .lineHeight(22)
                      .layoutWeight(1)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Top)
                } else {
                  Text(blk.text)
                    .fontSize(Type.body)
                    .fontColor($r('app.color.ink_secondary'))
                    .lineHeight(22)
                    .width('100%')
                }
              }, (blk: LegalLineBlock): string => blk.id)
            }
            .width('100%')
            .padding({
              left: Space.md,
              right: Space.md,
              top: Space.md,
              bottom: this.store.bottomSafeVp + Space.lg
            })
            .backgroundColor($r('app.color.bg_card'))
            .borderRadius(Radius.card)
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ left: Space.md, right: Space.md, top: Space.sm })
          .align(Alignment.TopStart)
          .scrollBar(BarState.Auto)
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
