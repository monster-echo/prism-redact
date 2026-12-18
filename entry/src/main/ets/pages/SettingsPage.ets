import { AppConstants, RouteNames } from '../common/Constants';
import { SysIcons } from '../common/SysIcons';
import { Radius, Space, Type } from '../common/Theme';
import { AppTopBar } from '../components/AppTopBar';
import { formatFileSize, StatusPill } from '../components/CommonWidgets';
import { VaultStore } from '../services/VaultStore';

@ComponentV2
export struct SettingsPage {
  @Local store: VaultStore = VaultStore.getInstance();
  @Local versionTapCount: number = 0;

  private shredLabel(hours: number): string {
    if (hours <= 0) {
      return '不自动清理';
    }
    return `${hours} 小时后自动清理`;
  }

  private proCardTitle(): string {
    if (this.store.proTier === 'workbench_pro') {
      return '全能工作台版 · 永久已解锁';
    }
    if (this.store.proTier === 'redact_pro') {
      return '个人隐私脱敏版 · 已买断';
    }
    return '解锁棱镜密扫 Pro';
  }

  private proCardSubtitle(): string {
    if (this.store.proTier === 'workbench_pro') {
      return '感谢支持终北科技纯单机软件 · 同账号多端通用';
    }
    if (this.store.proTier === 'redact_pro') {
      return '补差 ¥10 即可升级全能工作台版（含发票批量导 CSV）';
    }
    return '¥28 起一次买断 · 永久离线 · 零自动续费';
  }

  private confirmShredAll(): void {
    this.store.openConfirmModal({
      title: '彻底粉碎本机缓存与记录',
      message: '将不可逆删除沙盒内所有临时处理图片/PDF、最近处理列表、已导入发票台账及免费计数缓存（不影响您已保存到相册或文件目录的文件，也不影响已购 Pro 权益）。',
      confirmLabel: '确认粉碎',
      isDanger: true,
      onConfirm: (): void => {
        this.store.shredAllData().catch((): void => {});
      }
    });
  }

  private handleVersionTap(): void {
    this.versionTapCount += 1;
    if (this.versionTapCount >= AppConstants.DIAGNOSTICS_TAP_COUNT) {
      this.versionTapCount = 0;
      this.store.pushPage(RouteNames.DIAGNOSTICS);
    }
  }

  @Builder
  AutoShredMenuBuilder() {
    Menu() {
      ForEach(AppConstants.AUTO_SHRED_HOURS_OPTIONS, (hrs: number) => {
        MenuItem({ content: this.shredLabel(hrs) })
          .onClick((): void => {
            this.store.setAutoShredHours(hrs).catch((): void => {});
          })
      }, (hrs: number): string => hrs.toString())
    }
  }

  @Builder
  ProStatusCard() {
    Row({ space: Space.sm }) {
      Column({ space: Space.xxs }) {
        Row({ space: Space.xs }) {
          StatusPill({
            label: 'PRO',
            bgColor: $r('app.color.pro_gold_solid'),
            fgColor: $r('app.color.on_accent')
          })
          Text(this.proCardTitle())
            .fontSize(Type.subtitle)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ink_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(this.proCardSubtitle())
          .fontSize(Type.micro)
          .fontColor($r('app.color.ink_secondary'))
          .lineHeight(18)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.store.proTier === 'free') {
        Button('查看方案')
          .type(ButtonType.Normal)
          .height(36)
          .padding({ left: Space.sm, right: Space.sm })
          .borderRadius(Radius.pill)
          .backgroundColor($r('app.color.pro_gold_solid'))
          .fontColor($r('app.color.on_accent'))
          .fontSize(Type.micro)
          .fontWeight(FontWeight.Medium)
          .onClick((): void => {
            this.store.pushPage(RouteNames.PRO_PAYWALL);
          })
      } else if (this.store.proTier === 'redact_pro') {
        Button('¥10 升级')
          .type(ButtonType.Normal)
          .height(36)
          .padding({ left: Space.sm, right: Space.sm })
          .borderRadius(Radius.pill)
          .backgroundColor($r('app.color.pro_gold_solid'))
          .fontColor($r('app.color.on_accent'))
          .fontSize(Type.micro)
          .fontWeight(FontWeight.Medium)
          .onClick((): void => {
            this.store.pushPage(RouteNames.PRO_PAYWALL);
          })
      } else if (this.store.iapSupported) {
        Button('恢复购买')
          .type(ButtonType.Normal)
          .height(36)
          .padding({ left: Space.sm, right: Space.sm })
          .borderRadius(Radius.pill)
          .backgroundColor($r('app.color.bg_subtle'))
          .fontColor($r('app.color.ink_primary'))
          .fontSize(Type.micro)
          .fontWeight(FontWeight.Medium)
          .onClick((): void => {
            this.store.restorePurchases().catch((): void => {});
          })
      }
    }
    .width('100%')
    .padding(Space.md)
    .borderRadius(Radius.card)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 1, color: $r('app.color.pro_gold_solid') })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  ZeroUploadDashboardCard() {
    Column({ space: Space.sm }) {
      Row({ space: Space.xs }) {
        SymbolGlyph(SysIcons.PRIVACY_SHIELD_FILL)
          .fontSize(Type.subtitle)
          .fontColor([$r('app.color.vault_teal_text')])
        Text('本机零上传隐私自检')
          .fontSize(Type.body)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
          .layoutWeight(1)
        StatusPill({
          label: '飞行模式全可用',
          bgColor: $r('app.color.vault_teal_soft'),
          fgColor: $r('app.color.vault_teal_text')
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row() {
        Column({ space: Space.xxs }) {
          Text('业务服务器')
            .fontSize(Type.micro)
            .fontColor($r('app.color.ink_secondary'))
          Text('0 台')
            .fontSize(Type.subtitle)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ink_primary'))
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Center)

        Divider().vertical(true).height(32).color($r('app.color.line_subtle'))

        Column({ space: Space.xxs }) {
          Text('文档云上传')
            .fontSize(Type.micro)
            .fontColor($r('app.color.ink_secondary'))
          Text('0 字节')
            .fontSize(Type.subtitle)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ink_primary'))
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Center)

        Divider().vertical(true).height(32).color($r('app.color.line_subtle'))

        Column({ space: Space.xxs }) {
          Text('联网权限')
            .fontSize(Type.micro)
            .fontColor($r('app.color.ink_secondary'))
          Text('仅限 IAP')
            .fontSize(Type.subtitle)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.vault_teal_text'))
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .padding({ top: Space.xs, bottom: Space.xs })
      .alignItems(VerticalAlign.Center)

      Row({ space: Space.xxs }) {
        Text('查看权限最小化说明与开源透明声明')
          .fontSize(Type.micro)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.accent_text'))
          .layoutWeight(1)
        Image(SysIcons.CHEVRON_RIGHT)
          .width(16)
          .height(16)
          .fillColor($r('app.color.accent_text'))
      }
      .width('100%')
      .padding({ top: Space.xs })
      .border({ width: { top: 1 }, color: $r('app.color.line_subtle') })
      .alignItems(VerticalAlign.Center)
      .onClick((): void => {
        this.store.pushPage(RouteNames.LEGAL_PERMISSIONS);
      })
    }
    .width('100%')
    .padding(Space.md)
    .borderRadius(Radius.card)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 1, color: $r('app.color.vault_teal') })
  }

  @Builder
  GroupHeaderTitle(title: string) {
    Text(title)
      .fontSize(Type.caption)
      .fontWeight(FontWeight.Bold)
      .fontColor($r('app.color.ink_secondary'))
      .padding({ left: Space.xs, bottom: Space.xs, top: Space.sm })
      .width('100%')
  }

  build() {
    NavDestination() {
      Column() {
        AppTopBar({
          title: '安全与设置',
          showBack: true,
          onBack: (): void => {
            this.store.popPage();
          }
        })

        List({ space: Space.xs }) {
          ListItem() {
            this.ProStatusCard()
          }

          ListItem() {
            this.ZeroUploadDashboardCard()
          }
          .margin({ top: Space.sm })

          ListItemGroup({ header: this.GroupHeaderTitle('隐私保险箱'), style: ListItemGroupStyle.CARD }) {
            ListItem() {
              Row({ space: Space.sm }) {
                SymbolGlyph(SysIcons.TOUCH_ID)
                  .fontSize(Type.subtitle)
                  .fontColor([$r('app.color.accent_text')])
                Column({ space: Space.xxs }) {
                  Text('生物识别应用锁')
                    .fontSize(Type.body)
                    .fontColor($r('app.color.ink_primary'))
                  Text('切后台自动上锁，需指纹/人脸或锁屏密码解锁')
                    .fontSize(Type.micro)
                    .fontColor($r('app.color.ink_muted'))
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Toggle({ type: ToggleType.Switch, isOn: this.store.biometricLockEnabled })
                  .selectedColor($r('app.color.accent_solid'))
                  .onChange((isOn: boolean): void => {
                    if (isOn !== this.store.biometricLockEnabled) {
                      this.store.toggleBiometricLock().catch((): void => {});
                    }
                  })
              }
              .width('100%')
              .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
              .alignItems(VerticalAlign.Center)
            }

            ListItem() {
              Row({ space: Space.sm }) {
                SymbolGlyph(SysIcons.CLOCK)
                  .fontSize(Type.subtitle)
                  .fontColor([$r('app.color.accent_text')])
                Text('临时文件自动销毁')
                  .fontSize(Type.body)
                  .fontColor($r('app.color.ink_primary'))
                  .layoutWeight(1)
                Text(this.shredLabel(this.store.autoShredHours))
                  .fontSize(Type.caption)
                  .fontColor($r('app.color.ink_secondary'))
                Image(SysIcons.CHEVRON_RIGHT)
                  .width(16)
                  .height(16)
                  .fillColor($r('app.color.ink_muted'))
              }
              .width('100%')
              .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
              .alignItems(VerticalAlign.Center)
              .bindMenu(this.AutoShredMenuBuilder())
            }

            ListItem() {
              Row({ space: Space.sm }) {
                SymbolGlyph(SysIcons.PRIVACY_SHIELD)
                  .fontSize(Type.subtitle)
                  .fontColor([$r('app.color.vault_teal_text')])
                Text('导出默认抹除 EXIF 与 GPS')
                  .fontSize(Type.body)
                  .fontColor($r('app.color.ink_primary'))
                  .layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: this.store.defaultStripExif })
                  .selectedColor($r('app.color.accent_solid'))
                  .onChange((isOn: boolean): void => {
                    if (isOn !== this.store.defaultStripExif) {
                      this.store.setDefaultStripExif(isOn).catch((): void => {});
                    }
                  })
              }
              .width('100%')
              .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
              .alignItems(VerticalAlign.Center)
            }

            ListItem() {
              Row({ space: Space.sm }) {
                SymbolGlyph(SysIcons.TRASH)
                  .fontSize(Type.subtitle)
                  .fontColor([$r('app.color.danger_text')])
                Text('本机临时缓存')
                  .fontSize(Type.body)
                  .fontColor($r('app.color.ink_primary'))
                  .layoutWeight(1)
                Text(formatFileSize(this.store.sandboxCacheBytes))
                  .fontSize(Type.caption)
                  .fontColor($r('app.color.ink_secondary'))
                  .fontFeature('"tnum" 1')
                Text('彻底粉碎')
                  .fontSize(Type.micro)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.danger_text'))
                  .padding({ left: Space.sm, right: Space.sm, top: Space.xxs, bottom: Space.xxs })
                  .borderRadius(Radius.pill)
                  .border({ width: 1, color: $r('app.color.danger_text') })
                  .onClick((): void => {
                    this.confirmShredAll();
                  })
              }
              .width('100%')
              .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
              .alignItems(VerticalAlign.Center)
            }
          }
          .divider({ strokeWidth: 1, color: $r('app.color.line_subtle'), startMargin: Space.md, endMargin: Space.md })

          ListItemGroup({ header: this.GroupHeaderTitle('脱敏与水印预设'), style: ListItemGroupStyle.CARD }) {
            ListItem() {
              Row({ space: Space.sm }) {
                SymbolGlyph(SysIcons.TEXTFORMAT)
                  .fontSize(Type.subtitle)
                  .fontColor([$r('app.color.accent_text')])
                Text('防盗水印模板库')
                  .fontSize(Type.body)
                  .fontColor($r('app.color.ink_primary'))
                  .layoutWeight(1)
                Text(`${this.store.watermarkPresets.length} 个预设`)
                  .fontSize(Type.caption)
                  .fontColor($r('app.color.ink_secondary'))
                Image(SysIcons.CHEVRON_RIGHT)
                  .width(16)
                  .height(16)
                  .fillColor($r('app.color.ink_muted'))
              }
              .width('100%')
              .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
              .alignItems(VerticalAlign.Center)
              .onClick((): void => {
                this.store.pushPage(RouteNames.WATERMARK_PRESETS);
              })
            }
          }

          ListItemGroup({ header: this.GroupHeaderTitle('数据自主与合规'), style: ListItemGroupStyle.CARD }) {
            ListItem() {
              Row({ space: Space.sm }) {
                SymbolGlyph(SysIcons.UPLOAD)
                  .fontSize(Type.subtitle)
                  .fontColor([$r('app.color.accent_text')])
                Text('导出本地配置备份 (JSON)')
                  .fontSize(Type.body)
                  .fontColor($r('app.color.ink_primary'))
                  .layoutWeight(1)
                Image(SysIcons.CHEVRON_RIGHT)
                  .width(16)
                  .height(16)
                  .fillColor($r('app.color.ink_muted'))
              }
              .width('100%')
              .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
              .alignItems(VerticalAlign.Center)
              .onClick((): void => {
                this.store.exportBackupJson().catch((): void => {});
              })
            }

            ListItem() {
              Row({ space: Space.sm }) {
                SymbolGlyph(SysIcons.DOWNLOAD)
                  .fontSize(Type.subtitle)
                  .fontColor([$r('app.color.accent_text')])
                Text('从本地备份恢复')
                  .fontSize(Type.body)
                  .fontColor($r('app.color.ink_primary'))
                  .layoutWeight(1)
                Image(SysIcons.CHEVRON_RIGHT)
                  .width(16)
                  .height(16)
                  .fillColor($r('app.color.ink_muted'))
              }
              .width('100%')
              .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
              .alignItems(VerticalAlign.Center)
              .onClick((): void => {
                this.store.pickAndImportBackupJson().catch((): void => {});
              })
            }

            if (this.store.iapSupported) {
              ListItem() {
                Row({ space: Space.sm }) {
                  SymbolGlyph(SysIcons.PRO_CROWN)
                    .fontSize(Type.subtitle)
                    .fontColor([$r('app.color.pro_gold_text')])
                  Text('恢复已购权益')
                    .fontSize(Type.body)
                    .fontColor($r('app.color.ink_primary'))
                    .layoutWeight(1)
                  Image(SysIcons.CHEVRON_RIGHT)
                    .width(16)
                    .height(16)
                    .fillColor($r('app.color.ink_muted'))
                }
                .width('100%')
                .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
                .alignItems(VerticalAlign.Center)
                .onClick((): void => {
                  this.store.restorePurchases().catch((): void => {});
                })
              }
            }

            ListItem() {
              Row({ space: Space.sm }) {
                SymbolGlyph(SysIcons.LEGAL_DOC)
                  .fontSize(Type.subtitle)
                  .fontColor([$r('app.color.ink_secondary')])
                Text('隐私政策')
                  .fontSize(Type.body)
                  .fontColor($r('app.color.ink_primary'))
                  .layoutWeight(1)
                Image(SysIcons.CHEVRON_RIGHT)
                  .width(16)
                  .height(16)
                  .fillColor($r('app.color.ink_muted'))
              }
              .width('100%')
              .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
              .alignItems(VerticalAlign.Center)
              .onClick((): void => {
                this.store.pushPage(RouteNames.LEGAL_PRIVACY);
              })
            }

            ListItem() {
              Row({ space: Space.sm }) {
                SymbolGlyph(SysIcons.DOC_TEXT)
                  .fontSize(Type.subtitle)
                  .fontColor([$r('app.color.ink_secondary')])
                Text('用户协议')
                  .fontSize(Type.body)
                  .fontColor($r('app.color.ink_primary'))
                  .layoutWeight(1)
                Image(SysIcons.CHEVRON_RIGHT)
                  .width(16)
                  .height(16)
                  .fillColor($r('app.color.ink_muted'))
              }
              .width('100%')
              .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
              .alignItems(VerticalAlign.Center)
              .onClick((): void => {
                this.store.pushPage(RouteNames.LEGAL_TERMS);
              })
            }

            ListItem() {
              Row({ space: Space.sm }) {
                SymbolGlyph(SysIcons.INFO)
                  .fontSize(Type.subtitle)
                  .fontColor([$r('app.color.ink_secondary')])
                Text('版本号')
                  .fontSize(Type.body)
                  .fontColor($r('app.color.ink_primary'))
                  .layoutWeight(1)
                Text(`v${this.store.appVersion}`)
                  .fontSize(Type.caption)
                  .fontColor($r('app.color.ink_muted'))
              }
              .width('100%')
              .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
              .alignItems(VerticalAlign.Center)
              .onClick((): void => {
                this.handleVersionTap();
              })
            }
          }
          .divider({ strokeWidth: 1, color: $r('app.color.line_subtle'), startMargin: Space.md, endMargin: Space.md })
        }
        .layoutWeight(1)
        .width('100%')
        .padding({
          left: Space.md,
          right: Space.md,
          top: Space.md,
          bottom: this.store.bottomSafeVp + Space.lg
        })
        .scrollBar(BarState.Off)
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
