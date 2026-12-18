import { AppConstants, RouteNames } from '../common/Constants';
import { SysIcons } from '../common/SysIcons';
import { Radius, Space, Type } from '../common/Theme';
import {
  InvoiceReviewRouteParams,
  PdfExportRouteParams,
  RedactEditorRouteParams
} from '../common/Types';
import {
  AppConfirmModal,
  AppInputModal,
  AppProGateModal,
  PrivacyConsentModal
} from '../components/AppModal';
import { BiometricLockOverlay, ToastBanner } from '../components/CommonWidgets';
import { VaultStore } from '../services/VaultStore';
import { DiagnosticsPage } from './DiagnosticsPage';
import { InvoiceReviewPage } from './InvoiceReviewPage';
import { InvoiceVaultTab } from './InvoiceVaultTab';
import { LegalDocPage } from './LegalDocPage';
import { PdfExportPage } from './PdfExportPage';
import { ProPaywallPage } from './ProPaywallPage';
import { RedactEditorPage } from './RedactEditorPage';
import { SettingsPage } from './SettingsPage';
import { WatermarkPresetsPage } from './WatermarkPresetsPage';
import { WorkbenchTab } from './WorkbenchTab';

@Entry
@ComponentV2
struct Index {
  @Local store: VaultStore = VaultStore.getInstance();

  private isWide(): boolean {
    return this.store.windowWidthVp >= 840;
  }

  @Builder
  TabBarItem(index: number, label: string, icon: Resource) {
    Column({ space: Space.xxs }) {
      SymbolGlyph(icon)
        .fontSize(Type.title)
        .fontColor([this.store.activeTab === index ? $r('app.color.accent_text') : $r('app.color.ink_muted')])
      Text(label)
        .fontSize(Type.micro)
        .fontWeight(this.store.activeTab === index ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.store.activeTab === index ? $r('app.color.accent_text') : $r('app.color.ink_muted'))
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  SideRailItem(index: number, label: string, icon: Resource) {
    Row({ space: Space.sm }) {
      SymbolGlyph(icon)
        .fontSize(Type.subtitle)
        .fontColor([this.store.activeTab === index ? $r('app.color.accent_text') : $r('app.color.ink_secondary')])
      Text(label)
        .fontSize(Type.body)
        .fontWeight(this.store.activeTab === index ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.store.activeTab === index ? $r('app.color.accent_text') : $r('app.color.ink_secondary'))
    }
    .width('100%')
    .height(48)
    .padding({ left: Space.md, right: Space.md })
    .borderRadius(Radius.control)
    .backgroundColor(this.store.activeTab === index ? $r('app.color.accent_soft') : $r('app.color.transparent'))
    .alignItems(VerticalAlign.Center)
    .onClick((): void => {
      this.store.switchTab(index);
    })
  }

  @Builder
  PageRouter(name: string, param: Object) {
    if (name === RouteNames.REDACT_EDITOR) {
      RedactEditorPage({ routeParam: param as RedactEditorRouteParams })
    } else if (name === RouteNames.PDF_EXPORT) {
      PdfExportPage({ routeParam: param as PdfExportRouteParams })
    } else if (name === RouteNames.INVOICE_REVIEW) {
      InvoiceReviewPage({ routeParam: param as InvoiceReviewRouteParams })
    } else if (name === RouteNames.SETTINGS) {
      SettingsPage()
    } else if (name === RouteNames.WATERMARK_PRESETS) {
      WatermarkPresetsPage()
    } else if (name === RouteNames.PRO_PAYWALL) {
      ProPaywallPage()
    } else if (name === RouteNames.LEGAL_PRIVACY) {
      LegalDocPage({ docKind: 'privacy' })
    } else if (name === RouteNames.LEGAL_TERMS) {
      LegalDocPage({ docKind: 'terms' })
    } else if (name === RouteNames.LEGAL_PERMISSIONS) {
      LegalDocPage({ docKind: 'permissions' })
    } else if (name === RouteNames.DIAGNOSTICS) {
      DiagnosticsPage()
    }
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Navigation(this.store.navStack) {
        Stack({ alignContent: Alignment.Center }) {
          Row() {
            if (this.isWide()) {
              Column({ space: Space.xs }) {
                Row({ space: Space.xs }) {
                  Image(SysIcons.BRAND_PRISM)
                    .width(28)
                    .height(28)
                    .borderRadius(Radius.canvas)
                  Text(AppConstants.APP_NAME)
                    .fontSize(Type.subtitle)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.ink_primary'))
                }
                .width('100%')
                .padding({ bottom: Space.md })
                .alignItems(VerticalAlign.Center)

                this.SideRailItem(0, '工作台', SysIcons.TAB_WORKBENCH)
                this.SideRailItem(1, '发票台', SysIcons.TAB_INVOICE)
              }
              .width(200)
              .height('100%')
              .padding({
                top: this.store.topSafeVp + Space.md,
                bottom: this.store.bottomSafeVp + Space.md,
                left: Space.sm,
                right: Space.sm
              })
              .backgroundColor($r('app.color.bg_card'))
              .border({ width: { right: 1 }, color: $r('app.color.line_subtle') })
            }

            Column() {
              Tabs({ barPosition: BarPosition.End, index: this.store.activeTab }) {
                TabContent() {
                  WorkbenchTab()
                }
                .tabBar(this.TabBarItem(0, '工作台', SysIcons.TAB_WORKBENCH))

                TabContent() {
                  InvoiceVaultTab()
                }
                .tabBar(this.TabBarItem(1, '发票台', SysIcons.TAB_INVOICE))
              }
              .layoutWeight(1)
              .width('100%')
              .barHeight(this.isWide() ? 0 : 56)
              .barBackgroundColor($r('app.color.bg_card'))
              .scrollable(false)
              .onChange((idx: number): void => {
                this.store.switchTab(idx);
              })
            }
            .layoutWeight(1)
            .height('100%')
            .backgroundColor($r('app.color.bg_card'))
            .padding({ bottom: this.store.bottomSafeVp })
          }
          .width('100%')
          .height('100%')

          if (
            !AppConstants.AGC_PRIVACY_HOSTED &&
            this.store.privacyChecked &&
            !this.store.privacyAccepted &&
            !this.store.isOnLegalRoute()
          ) {
            PrivacyConsentModal()
          }
        }
        .width('100%')
        .height('100%')
      }
      .width('100%')
      .height('100%')
      .mode(NavigationMode.Stack)
      .hideTitleBar(true)
      .navDestination(this.PageRouter)
      .onNavBarStateChange((_isVisible: boolean): void => {
        this.store.onNavStackChanged();
      })

      if (this.store.privacyAccepted && this.store.biometricLockEnabled && this.store.isAppLocked) {
        BiometricLockOverlay()
      }

      if (this.store.activeModal.kind === 'confirm' && this.store.activeModal.confirm) {
        AppConfirmModal({
          config: this.store.activeModal.confirm,
          onClose: (): void => {
            this.store.closeModal();
          }
        })
      }

      if (this.store.activeModal.kind === 'input' && this.store.activeModal.input) {
        AppInputModal({
          config: this.store.activeModal.input,
          onClose: (): void => {
            this.store.closeModal();
          }
        })
      }

      if (this.store.activeModal.kind === 'pro_gate' && this.store.activeModal.proGate) {
        AppProGateModal({
          config: this.store.activeModal.proGate,
          onClose: (): void => {
            this.store.closeModal();
          }
        })
      }

      if (this.store.toastMessage.length > 0) {
        ToastBanner({ message: this.store.toastMessage })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_primary'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
