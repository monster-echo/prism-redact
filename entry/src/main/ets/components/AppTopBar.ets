import { SysIcons } from '../common/SysIcons';
import { Radius, Space, Type } from '../common/Theme';
import { VaultStore } from '../services/VaultStore';

@ComponentV2
export struct AppTopBar {
  @Local store: VaultStore = VaultStore.getInstance();
  @Require @Param title: string;
  @Param showBack: boolean = true;
  @Param useCloseIcon: boolean = false;
  @Param rightText: string = '';
  @Param rightAccent: boolean = false;
  @Event onBack: () => void = () => {
    VaultStore.getInstance().popPage();
  };
  @Event onRightAction: () => void = () => {};

  build() {
    Row({ space: Space.xs }) {
      if (this.showBack) {
        Row() {
          Image(this.useCloseIcon ? SysIcons.CLOSE : SysIcons.BACK)
            .width(20)
            .height(20)
            .fillColor($r('app.color.ink_primary'))
        }
        .width(48)
        .height(48)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(Radius.control)
        .accessibilityText(this.useCloseIcon ? '关闭' : '返回')
        .onClick((): void => {
          this.onBack();
        })
      }

      Text(this.title)
        .fontSize(Type.subtitle)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ink_primary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      if (this.rightText.length > 0) {
        Text(this.rightText)
          .fontSize(Type.caption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.rightAccent ? $r('app.color.accent_text') : $r('app.color.ink_secondary'))
          .padding({ left: Space.sm, right: Space.sm, top: Space.xs, bottom: Space.xs })
          .borderRadius(Radius.pill)
          .backgroundColor(this.rightAccent ? $r('app.color.accent_soft') : $r('app.color.transparent'))
          .onClick((): void => {
            this.onRightAction();
          })
      }
    }
    .width('100%')
    .padding({
      top: this.store.topSafeVp + Space.xs,
      bottom: Space.xs,
      left: Space.sm,
      right: Space.md
    })
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: { bottom: 1 }, color: $r('app.color.line_subtle') })
    .alignItems(VerticalAlign.Center)
  }
}
