import { AppConstants, RouteNames } from '../common/Constants';
import { SysIcons } from '../common/SysIcons';
import { ModalSpec, Radius, Space, Type } from '../common/Theme';
import { ConfirmModalConfig, InputModalConfig, ProGateConfig } from '../common/Types';
import { VaultStore } from '../services/VaultStore';

@ComponentV2
export struct AppModalOverlay {
  @BuilderParam content: () => void;
  @Param dismissOnBackdrop: boolean = false;
  @Event onDismiss: () => void = () => {};

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.scrim'))
        .onClick((): void => {
          if (this.dismissOnBackdrop) {
            this.onDismiss();
          }
        })

      Column({ space: ModalSpec.contentGap }) {
        this.content()
      }
      .width(ModalSpec.widthPercent)
      .constraintSize({ maxWidth: ModalSpec.maxWidth })
      .padding(ModalSpec.padding)
      .borderRadius(ModalSpec.radius)
      .backgroundColor($r('app.color.bg_card'))
      .border({ width: 1, color: $r('app.color.line_subtle') })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}

@ComponentV2
export struct AppConfirmModal {
  @Require @Param config: ConfirmModalConfig;
  @Event onClose: () => void = () => {};

  @Builder
  BodyContent() {
    Column({ space: ModalSpec.contentGap }) {
      Row({ space: Space.sm }) {
        Column() {
          SymbolGlyph(this.config.isDanger ? SysIcons.WARNING : SysIcons.INFO)
            .fontSize(Type.title)
            .fontColor([this.config.isDanger ? $r('app.color.danger_text') : $r('app.color.accent_text')])
        }
        .width(40)
        .height(40)
        .borderRadius(Radius.pill)
        .backgroundColor(this.config.isDanger ? $r('app.color.bg_subtle') : $r('app.color.accent_soft'))
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)

        Text(this.config.title)
          .fontSize(Type.subtitle)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(this.config.message)
        .fontSize(Type.body)
        .fontColor($r('app.color.ink_secondary'))
        .lineHeight(22)
        .width('100%')

      Row({ space: ModalSpec.actionGap }) {
        Button(this.config.cancelLabel || '取消')
          .type(ButtonType.Normal)
          .layoutWeight(1)
          .height(ModalSpec.buttonHeight)
          .borderRadius(ModalSpec.buttonRadius)
          .backgroundColor($r('app.color.bg_subtle'))
          .fontColor($r('app.color.ink_primary'))
          .fontSize(Type.body)
          .fontWeight(FontWeight.Medium)
          .onClick((): void => {
            this.onClose();
          })

        Button(this.config.confirmLabel)
          .type(ButtonType.Normal)
          .layoutWeight(1)
          .height(ModalSpec.buttonHeight)
          .borderRadius(ModalSpec.buttonRadius)
          .backgroundColor(this.config.isDanger ? $r('app.color.danger_solid') : $r('app.color.accent_solid'))
          .fontColor($r('app.color.on_accent'))
          .fontSize(Type.body)
          .fontWeight(FontWeight.Medium)
          .onClick((): void => {
            const cb: () => void = this.config.onConfirm;
            this.onClose();
            cb();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
  }

  build() {
    AppModalOverlay({
      dismissOnBackdrop: true,
      onDismiss: (): void => {
        this.onClose();
      },
      content: (): void => {
        this.BodyContent();
      }
    })
  }
}

@ComponentV2
export struct AppProGateModal {
  @Require @Param config: ProGateConfig;
  @Event onClose: () => void = () => {};

  @Builder
  BodyContent() {
    Column({ space: ModalSpec.contentGap }) {
      Column() {
        SymbolGlyph(SysIcons.LOCK_CLOSED)
          .fontSize(Type.title)
          .fontColor([$r('app.color.pro_gold_text')])
      }
      .width(48)
      .height(48)
      .borderRadius(Radius.pill)
      .backgroundColor($r('app.color.pro_gold_soft'))
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)

      Text(this.config.title)
        .fontSize(Type.subtitle)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ink_primary'))
        .textAlign(TextAlign.Center)
        .width('100%')

      Text(this.config.reason)
        .fontSize(Type.body)
        .fontColor($r('app.color.ink_secondary'))
        .textAlign(TextAlign.Center)
        .lineHeight(22)
        .width('100%')

      Row({ space: ModalSpec.actionGap }) {
        Button('暂不升级')
          .type(ButtonType.Normal)
          .layoutWeight(1)
          .height(ModalSpec.buttonHeight)
          .borderRadius(ModalSpec.buttonRadius)
          .backgroundColor($r('app.color.bg_subtle'))
          .fontColor($r('app.color.ink_primary'))
          .fontSize(Type.body)
          .fontWeight(FontWeight.Medium)
          .onClick((): void => {
            this.onClose();
          })

        Button(this.config.ctaLabel || '查看解锁方案')
          .type(ButtonType.Normal)
          .layoutWeight(1)
          .height(ModalSpec.buttonHeight)
          .borderRadius(ModalSpec.buttonRadius)
          .backgroundColor($r('app.color.pro_gold_solid'))
          .fontColor($r('app.color.on_accent'))
          .fontSize(Type.body)
          .fontWeight(FontWeight.Medium)
          .onClick((): void => {
            if (this.config.onUpgrade) {
              this.config.onUpgrade();
            } else {
              this.onClose();
              VaultStore.getInstance().pushPage(RouteNames.PRO_PAYWALL);
            }
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }

  build() {
    AppModalOverlay({
      dismissOnBackdrop: true,
      onDismiss: (): void => {
        this.onClose();
      },
      content: (): void => {
        this.BodyContent();
      }
    })
  }
}

@ComponentV2
export struct AppInputModal {
  @Require @Param config: InputModalConfig;
  @Event onClose: () => void = () => {};
  @Local draftValue: string = '';

  aboutToAppear(): void {
    this.draftValue = this.config.initialValue || '';
  }

  @Builder
  BodyContent() {
    Column({ space: ModalSpec.contentGap }) {
      Text(this.config.title)
        .fontSize(Type.subtitle)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ink_primary'))
        .width('100%')

      if (this.config.message && this.config.message.length > 0) {
        Text(this.config.message)
          .fontSize(Type.caption)
          .fontColor($r('app.color.ink_secondary'))
          .width('100%')
      }

      TextInput({ text: this.draftValue, placeholder: this.config.placeholder })
        .width('100%')
        .height(ModalSpec.buttonHeight)
        .fontSize(Type.body)
        .fontColor($r('app.color.ink_primary'))
        .placeholderColor($r('app.color.ink_muted'))
        .backgroundColor($r('app.color.bg_subtle'))
        .borderRadius(ModalSpec.buttonRadius)
        .border({ width: 1, color: $r('app.color.line_subtle') })
        .padding({ left: Space.sm, right: Space.sm })
        .maxLength(this.config.maxLength || 80)
        .onChange((val: string): void => {
          this.draftValue = val;
        })

      Row({ space: ModalSpec.actionGap }) {
        Button(this.config.cancelLabel || '取消')
          .type(ButtonType.Normal)
          .layoutWeight(1)
          .height(ModalSpec.buttonHeight)
          .borderRadius(ModalSpec.buttonRadius)
          .backgroundColor($r('app.color.bg_subtle'))
          .fontColor($r('app.color.ink_primary'))
          .fontSize(Type.body)
          .fontWeight(FontWeight.Medium)
          .onClick((): void => {
            this.onClose();
          })

        Button(this.config.confirmLabel)
          .type(ButtonType.Normal)
          .layoutWeight(1)
          .height(ModalSpec.buttonHeight)
          .borderRadius(ModalSpec.buttonRadius)
          .backgroundColor($r('app.color.accent_solid'))
          .fontColor($r('app.color.on_accent'))
          .fontSize(Type.body)
          .fontWeight(FontWeight.Medium)
          .onClick((): void => {
            const val: string = this.draftValue.trim();
            const cb: (v: string) => void = this.config.onConfirm;
            this.onClose();
            cb(val);
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
  }

  build() {
    AppModalOverlay({
      dismissOnBackdrop: true,
      onDismiss: (): void => {
        this.onClose();
      },
      content: (): void => {
        this.BodyContent();
      }
    })
  }
}

@ComponentV2
export struct PrivacyConsentModal {
  @Local store: VaultStore = VaultStore.getInstance();
  @Local hasCheckedAgreement: boolean = false;

  @Builder
  BodyContent() {
    Column({ space: ModalSpec.contentGap }) {
      Row({ space: Space.sm }) {
        Image(SysIcons.BRAND_PRISM)
          .width(36)
          .height(36)
          .borderRadius(Radius.canvas)

        Column({ space: Space.xxs }) {
          Text(`欢迎使用${AppConstants.APP_NAME}`)
            .fontSize(Type.subtitle)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ink_primary'))
          Text('纯离线隐私脱敏与发票 OCR 工作台')
            .fontSize(Type.micro)
            .fontColor($r('app.color.vault_teal_text'))
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Column({ space: Space.xs }) {
        Text('我们高度重视您的隐私与文档安全。在您开始使用前，请仔细阅读并了解：')
          .fontSize(Type.body)
          .fontColor($r('app.color.ink_primary'))
          .lineHeight(21)

        Text('1. 本应用无业务服务器，证件打码、PDF 物理擦除与发票离线 OCR 全部在您的设备本机完成，绝不上传任何文档内容。')
          .fontSize(Type.caption)
          .fontColor($r('app.color.ink_secondary'))
          .lineHeight(20)

        Text('2. 相机权限仅在您主动点击「拍照扫描」时按需申请；网络权限仅在您主动购买或恢复 Pro 权益时用于华为 IAP 校验。')
          .fontSize(Type.caption)
          .fontColor($r('app.color.ink_secondary'))
          .lineHeight(20)
      }
      .width('100%')
      .padding(Space.sm)
      .borderRadius(Radius.control)
      .backgroundColor($r('app.color.bg_subtle'))
      .alignItems(HorizontalAlign.Start)

      Row({ space: Space.xs }) {
        Checkbox({ name: 'privacy_consent', group: 'consent_group' })
          .select(this.hasCheckedAgreement)
          .selectedColor($r('app.color.accent_solid'))
          .width(20)
          .height(20)
          .onChange((checked: boolean): void => {
            this.hasCheckedAgreement = checked;
          })

        Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
          Text('我已阅读并同意')
            .fontSize(Type.caption)
            .fontColor($r('app.color.ink_secondary'))
            .padding({ right: Space.xxs })
          Text('《隐私政策》')
            .fontSize(Type.caption)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.accent_text'))
            .padding({ right: Space.xxs })
            .onClick((): void => {
              this.store.pushPage(RouteNames.LEGAL_PRIVACY);
            })
          Text('与')
            .fontSize(Type.caption)
            .fontColor($r('app.color.ink_secondary'))
            .padding({ right: Space.xxs })
          Text('《用户协议》')
            .fontSize(Type.caption)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.accent_text'))
            .onClick((): void => {
              this.store.pushPage(RouteNames.LEGAL_TERMS);
            })
        }
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: ModalSpec.actionGap }) {
        Button('不同意')
          .type(ButtonType.Normal)
          .layoutWeight(1)
          .height(ModalSpec.buttonHeight)
          .borderRadius(ModalSpec.buttonRadius)
          .backgroundColor($r('app.color.bg_subtle'))
          .fontColor($r('app.color.ink_primary'))
          .fontSize(Type.body)
          .fontWeight(FontWeight.Medium)
          .onClick((): void => {
            this.store.declinePrivacy();
          })

        Button('同意并继续')
          .type(ButtonType.Normal)
          .layoutWeight(1)
          .height(ModalSpec.buttonHeight)
          .borderRadius(ModalSpec.buttonRadius)
          .backgroundColor($r('app.color.accent_solid'))
          .fontColor($r('app.color.on_accent'))
          .fontSize(Type.body)
          .fontWeight(FontWeight.Medium)
          .onClick((): void => {
            if (!this.hasCheckedAgreement) {
              this.store.showToast('请先勾选同意《隐私政策》与《用户协议》');
              return;
            }
            this.store.acceptPrivacy().catch((): void => {});
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
  }

  build() {
    AppModalOverlay({
      dismissOnBackdrop: false,
      content: (): void => {
        this.BodyContent();
      }
    })
  }
}
