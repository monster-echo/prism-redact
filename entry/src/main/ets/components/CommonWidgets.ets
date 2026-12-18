import { SysIcons } from '../common/SysIcons';
import { Radius, Space, Type } from '../common/Theme';
import { VaultStore } from '../services/VaultStore';

export function formatFileSize(bytes: number): string {
  if (bytes <= 0) {
    return '0 B';
  }
  if (bytes < 1024) {
    return `${bytes} B`;
  }
  if (bytes < 1024 * 1024) {
    return `${(bytes / 1024).toFixed(1)} KB`;
  }
  return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
}

export function formatRelativeTime(timestampMs: number): string {
  if (timestampMs <= 0) {
    return '刚刚';
  }
  const diffMin: number = Math.max(0, Math.floor((Date.now() - timestampMs) / 60000));
  if (diffMin < 1) {
    return '刚刚';
  }
  if (diffMin < 60) {
    return `${diffMin} 分钟前`;
  }
  const diffHours: number = Math.floor(diffMin / 60);
  if (diffHours < 24) {
    return `${diffHours} 小时前`;
  }
  const diffDays: number = Math.floor(diffHours / 24);
  return `${diffDays} 天前`;
}

export function formatMoney(amount: number): string {
  return `¥${amount.toFixed(2)}`;
}

@ComponentV2
export struct StatusPill {
  @Require @Param label: string;
  @Param bgColor: Resource = $r('app.color.vault_teal_soft');
  @Param fgColor: Resource = $r('app.color.vault_teal_text');
  @Param icon: Resource | null = null;

  build() {
    Row({ space: Space.xxs }) {
      if (this.icon !== null) {
        SymbolGlyph(this.icon)
          .fontSize(Type.micro)
          .fontColor([this.fgColor])
      }
      Text(this.label)
        .fontSize(Type.micro)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.fgColor)
        .maxLines(1)
    }
    .padding({ left: Space.xs, right: Space.xs, top: Space.xxs, bottom: Space.xxs })
    .borderRadius(Radius.pill)
    .backgroundColor(this.bgColor)
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
export struct EmptyStateView {
  @Require @Param icon: Resource;
  @Require @Param title: string;
  @Param subtitle: string = '';
  @Param ctaLabel: string = '';
  @Event onCtaClick: () => void = () => {};

  build() {
    Column({ space: Space.sm }) {
      Column() {
        SymbolGlyph(this.icon)
          .fontSize(Type.display)
          .fontColor([$r('app.color.accent_text')])
      }
      .width(64)
      .height(64)
      .borderRadius(Radius.pill)
      .backgroundColor($r('app.color.accent_soft'))
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)

      Text(this.title)
        .fontSize(Type.subtitle)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ink_primary'))
        .textAlign(TextAlign.Center)

      if (this.subtitle.length > 0) {
        Text(this.subtitle)
          .fontSize(Type.caption)
          .fontColor($r('app.color.ink_secondary'))
          .textAlign(TextAlign.Center)
          .lineHeight(20)
      }

      if (this.ctaLabel.length > 0) {
        Button(this.ctaLabel)
          .type(ButtonType.Normal)
          .height(44)
          .padding({ left: Space.lg, right: Space.lg })
          .borderRadius(Radius.control)
          .backgroundColor($r('app.color.accent_solid'))
          .fontColor($r('app.color.on_accent'))
          .fontSize(Type.body)
          .fontWeight(FontWeight.Medium)
          .margin({ top: Space.xs })
          .onClick((): void => {
            this.onCtaClick();
          })
      }
    }
    .width('100%')
    .padding(Space.lg)
    .borderRadius(Radius.card)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 1, color: $r('app.color.line_subtle') })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }
}

@ComponentV2
export struct BiometricLockOverlay {
  @Local store: VaultStore = VaultStore.getInstance();

  build() {
    Column({ space: Space.md }) {
      Image(SysIcons.BRAND_PRISM)
        .width(64)
        .height(64)
        .borderRadius(Radius.card)

      Column() {
        SymbolGlyph(SysIcons.LOCK_CLOSED)
          .fontSize(Type.title)
          .fontColor([$r('app.color.accent_text')])
      }
      .width(48)
      .height(48)
      .borderRadius(Radius.pill)
      .backgroundColor($r('app.color.accent_soft'))
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)

      Text('隐私保险箱已锁定')
        .fontSize(Type.title)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ink_primary'))

      Text('请验证指纹、人脸或锁屏密码以访问本地脱敏记录与发票台账')
        .fontSize(Type.body)
        .fontColor($r('app.color.ink_secondary'))
        .textAlign(TextAlign.Center)
        .padding({ left: Space.lg, right: Space.lg })

      Button('立即验证解锁')
        .type(ButtonType.Normal)
        .height(48)
        .padding({ left: Space.xl, right: Space.xl })
        .borderRadius(Radius.control)
        .backgroundColor($r('app.color.accent_solid'))
        .fontColor($r('app.color.on_accent'))
        .fontSize(Type.subtitle)
        .fontWeight(FontWeight.Medium)
        .margin({ top: Space.sm })
        .onClick((): void => {
          this.store.unlockBiometric().catch((): void => {});
        })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_primary'))
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}

@ComponentV2
export struct ToastBanner {
  @Require @Param message: string;
  @Local store: VaultStore = VaultStore.getInstance();

  build() {
    Row({ space: Space.xs }) {
      SymbolGlyph(SysIcons.INFO)
        .fontSize(Type.subtitle)
        .fontColor([$r('app.color.on_accent')])
      Text(this.message)
        .fontSize(Type.caption)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.on_accent'))
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
    .margin({ top: this.store.topSafeVp + Space.md, left: Space.md, right: Space.md })
    .borderRadius(Radius.pill)
    .backgroundColor($r('app.color.redact_obsidian'))
    .alignItems(VerticalAlign.Center)
  }
}
