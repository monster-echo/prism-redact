import { Radius, Space, Type } from '../../common/Theme';
import { SysIcons } from '../../common/SysIcons';

const cardStorage: LocalStorage = new LocalStorage();

@Entry(cardStorage)
@Component
struct PrismRedactCard2x2 {
  @LocalStorageProp('tierBadge') tierBadge: string = '纯离线';
  @LocalStorageProp('statusHint') statusHint: string = '本机零上传 · 一键脱敏';

  private triggerShortcut(shortcut: string): void {
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: { shortcut: shortcut }
    });
  }

  @Builder
  ShortcutPill(icon: Resource, label: string, shortcut: string) {
    Row({ space: Space.xs }) {
      SymbolGlyph(icon)
        .fontSize(Type.subtitle)
        .fontColor([$r('app.color.accent_text')])
      Text(label)
        .fontSize(Type.micro)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.ink_primary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: Space.sm, right: Space.sm, top: Space.xs, bottom: Space.xs })
    .borderRadius(Radius.control)
    .backgroundColor($r('app.color.bg_subtle'))
    .alignItems(VerticalAlign.Center)
    .onClick((): void => {
      this.triggerShortcut(shortcut);
    })
  }

  build() {
    Column({ space: Space.xs }) {
      Row({ space: Space.xs }) {
        Image(SysIcons.BRAND_PRISM)
          .width(20)
          .height(20)
          .borderRadius(Radius.canvas)
        Text('棱镜密扫')
          .fontSize(Type.body)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
          .maxLines(1)
          .layoutWeight(1)
        Text(this.tierBadge)
          .fontSize(Type.micro)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.vault_teal_text'))
          .padding({ left: Space.xs, right: Space.xs, top: Space.xxs, bottom: Space.xxs })
          .borderRadius(Radius.pill)
          .backgroundColor($r('app.color.vault_teal_soft'))
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(this.statusHint)
        .fontSize(Type.micro)
        .fontColor($r('app.color.ink_secondary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      Column({ space: Space.xxs }) {
        this.ShortcutPill(SysIcons.VIEWFINDER, '证件打码', 'redact_image')
        this.ShortcutPill(SysIcons.DOC_TEXT, 'PDF 物理脱敏', 'redact_pdf')
        this.ShortcutPill(SysIcons.CAMERA, '扫发票识别', 'scan_invoice')
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    }
    .width('100%')
    .height('100%')
    .padding(Space.sm)
    .borderRadius(Radius.card)
    .backgroundColor($r('app.color.bg_card'))
    .alignItems(HorizontalAlign.Start)
  }
}
