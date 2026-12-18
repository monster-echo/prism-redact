import { SysIcons } from '../common/SysIcons';
import { Radius, Space, Type } from '../common/Theme';
import { AppTopBar } from '../components/AppTopBar';
import { formatFileSize, StatusPill } from '../components/CommonWidgets';
import { VaultStore } from '../services/VaultStore';

@ComponentV2
export struct DiagnosticsPage {
  @Local store: VaultStore = VaultStore.getInstance();

  aboutToAppear(): void {
    this.store.refreshDiagnostics();
  }

  @Builder
  MetricRow(label: string, value: string, highlightOk: boolean) {
    Row({ space: Space.sm }) {
      Text(label)
        .fontSize(Type.body)
        .fontColor($r('app.color.ink_primary'))
        .layoutWeight(1)
      StatusPill({
        label: value,
        bgColor: highlightOk ? $r('app.color.vault_teal_soft') : $r('app.color.bg_subtle'),
        fgColor: highlightOk ? $r('app.color.vault_teal_text') : $r('app.color.ink_secondary')
      })
    }
    .width('100%')
    .padding({ top: Space.sm, bottom: Space.sm })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    NavDestination() {
      Column() {
        AppTopBar({
          title: '本地运行诊断',
          showBack: true,
          rightText: '刷新',
          rightAccent: true,
          onBack: (): void => {
            this.store.popPage();
          },
          onRightAction: (): void => {
            this.store.refreshDiagnostics();
            this.store.showToast('诊断状态已刷新');
          }
        })

        Scroll() {
          Column({ space: Space.md }) {
            Column({ space: Space.xs }) {
              Text('应用与沙盒状态')
                .fontSize(Type.subtitle)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.ink_primary'))
                .width('100%')

              this.MetricRow('应用版本', `v${this.store.appVersion}`, true)
              Divider().color($r('app.color.line_subtle'))
              this.MetricRow('沙盒缓存占用', formatFileSize(this.store.sandboxCacheBytes), true)
              Divider().color($r('app.color.line_subtle'))
              this.MetricRow('当前订阅权益档位', this.store.proTier, this.store.proTier !== 'free')
            }
            .width('100%')
            .padding(Space.md)
            .borderRadius(Radius.card)
            .backgroundColor($r('app.color.bg_card'))
            .border({ width: 1, color: $r('app.color.line_subtle') })

            Column({ space: Space.xs }) {
              Text('系统 Kit 能力检测（本机环境）')
                .fontSize(Type.subtitle)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.ink_primary'))
                .width('100%')

              this.MetricRow('@kit.PDFKit', this.store.pdfKitReady ? '就绪' : '降级模式', this.store.pdfKitReady)
              Divider().color($r('app.color.line_subtle'))
              this.MetricRow('@kit.CoreVisionKit', this.store.visionReady ? '就绪' : '不可用', this.store.visionReady)
              Divider().color($r('app.color.line_subtle'))
              this.MetricRow('@kit.UserAuthenticationKit', this.store.userAuthReady ? '已录入可用' : '未录入', this.store.userAuthReady)
              Divider().color($r('app.color.line_subtle'))
              this.MetricRow('@kit.IAPKit', this.store.iapSupported ? '支持' : '当前环境不支持', this.store.iapSupported)
            }
            .width('100%')
            .padding(Space.md)
            .borderRadius(Radius.card)
            .backgroundColor($r('app.color.bg_card'))
            .border({ width: 1, color: $r('app.color.line_subtle') })

            Column({ space: Space.xs }) {
              Row() {
                Text('沙盒清理日志（不含任何文档敏感信息）')
                  .fontSize(Type.subtitle)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.ink_primary'))
                  .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              if (this.store.cleanupLogs.length === 0) {
                Row({ space: Space.xs }) {
                  SymbolGlyph(SysIcons.PRIVACY_SHIELD)
                    .fontSize(Type.subtitle)
                    .fontColor([$r('app.color.vault_teal_text')])
                  Text('本次会话暂无缓存清理记录')
                    .fontSize(Type.caption)
                    .fontColor($r('app.color.ink_secondary'))
                }
                .width('100%')
                .padding({ top: Space.sm, bottom: Space.sm })
                .alignItems(VerticalAlign.Center)
              } else {
                ForEach(this.store.cleanupLogs, (entry: string, idx: number) => {
                  Text(entry)
                    .fontSize(Type.caption)
                    .fontColor($r('app.color.ink_secondary'))
                    .width('100%')
                    .padding({ top: Space.xxs, bottom: Space.xxs })
                }, (entry: string, idx: number): string => `${idx}_${entry}`)
              }
            }
            .width('100%')
            .padding(Space.md)
            .borderRadius(Radius.card)
            .backgroundColor($r('app.color.bg_card'))
            .border({ width: 1, color: $r('app.color.line_subtle') })
          }
          .width('100%')
          .padding({
            left: Space.md,
            right: Space.md,
            top: Space.md,
            bottom: this.store.bottomSafeVp + Space.lg
          })
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.TopStart)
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
