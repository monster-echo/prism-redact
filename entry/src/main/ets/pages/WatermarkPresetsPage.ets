import { AppConstants } from '../common/Constants';
import { SysIcons } from '../common/SysIcons';
import { Radius, Space, Type } from '../common/Theme';
import { AppTopBar } from '../components/AppTopBar';
import { StatusPill } from '../components/CommonWidgets';
import { WatermarkPreset } from '../core/VaultModels';
import { VaultStore } from '../services/VaultStore';

@ComponentV2
export struct WatermarkPresetsPage {
  @Local store: VaultStore = VaultStore.getInstance();

  private openAddModal(): void {
    this.store.openInputModal({
      title: '新增防盗水印模板',
      message: '建议包含用途与“他用无效”字样，导出时将自动以 -30° 斜铺水印覆盖全图。',
      placeholder: '例如：仅限房屋租赁备案使用 · 他用无效',
      initialValue: '',
      confirmLabel: '保存模板',
      maxLength: 48,
      onConfirm: (val: string): void => {
        this.store.addWatermarkPreset(val, -30, 0.28).catch((): void => {});
      }
    });
  }

  private openEditModal(preset: WatermarkPreset): void {
    this.store.openInputModal({
      title: '编辑水印文案',
      placeholder: '请输入防盗水印文案',
      initialValue: preset.text,
      confirmLabel: '保存修改',
      maxLength: 48,
      onConfirm: (val: string): void => {
        this.store.updateWatermarkPreset(preset.id, val).catch((): void => {});
      }
    });
  }

  private openDeleteConfirm(preset: WatermarkPreset): void {
    this.store.openConfirmModal({
      title: '删除自定义水印模板',
      message: `确定删除「${preset.text}」吗？`,
      confirmLabel: '删除',
      isDanger: true,
      onConfirm: (): void => {
        this.store.deleteWatermarkPreset(preset.id).catch((): void => {});
      }
    });
  }

  @Builder
  PresetCard(preset: WatermarkPreset) {
    Row({ space: Space.sm }) {
      Column({ space: Space.xxs }) {
        Text(preset.text)
          .fontSize(Type.body)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.ink_primary'))
          .width('100%')

        Row({ space: Space.xs }) {
          StatusPill({
            label: preset.isDefault ? '系统内置' : '自定义',
            bgColor: preset.isDefault ? $r('app.color.bg_subtle') : $r('app.color.accent_soft'),
            fgColor: preset.isDefault ? $r('app.color.ink_secondary') : $r('app.color.accent_text')
          })
          Text(`角度 ${preset.angleDeg}° · 透明度 ${Math.round(preset.opacity * 100)}%`)
            .fontSize(Type.micro)
            .fontColor($r('app.color.ink_muted'))
        }
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Row({ space: Space.xxs }) {
        Row() {
          SymbolGlyph(SysIcons.EDIT_PEN)
            .fontSize(Type.subtitle)
            .fontColor([$r('app.color.accent_text')])
        }
        .width(40)
        .height(40)
        .borderRadius(Radius.control)
        .backgroundColor($r('app.color.accent_soft'))
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .accessibilityText('编辑模板')
        .onClick((): void => {
          this.openEditModal(preset);
        })

        if (!preset.isDefault) {
          Row() {
            SymbolGlyph(SysIcons.TRASH)
              .fontSize(Type.subtitle)
              .fontColor([$r('app.color.danger_text')])
          }
          .width(40)
          .height(40)
          .borderRadius(Radius.control)
          .backgroundColor($r('app.color.bg_subtle'))
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .accessibilityText('删除模板')
          .onClick((): void => {
            this.openDeleteConfirm(preset);
          })
        }
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding(Space.sm)
    .borderRadius(Radius.card)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 1, color: $r('app.color.line_subtle') })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    NavDestination() {
      Column() {
        AppTopBar({
          title: '防盗水印模板库',
          showBack: true,
          rightText: '新增模板',
          rightAccent: true,
          onBack: (): void => {
            this.store.popPage();
          },
          onRightAction: (): void => {
            this.openAddModal();
          }
        })

        Scroll() {
          Column({ space: Space.sm }) {
            Row({ space: Space.xs }) {
              SymbolGlyph(SysIcons.INFO)
                .fontSize(Type.subtitle)
                .fontColor([$r('app.color.accent_text')])
              Text(
                this.store.proTier === 'free'
                  ? `免费版含 4 套常用模板及 ${AppConstants.FREE_CUSTOM_WATERMARK_LIMIT} 个自定义模板；解锁 Pro 可无限创建。`
                  : 'Pro 已解锁：支持无限自定义防盗水印模板与 JSON 配置备份导出。'
              )
                .fontSize(Type.caption)
                .fontColor($r('app.color.ink_secondary'))
                .layoutWeight(1)
            }
            .width('100%')
            .padding(Space.sm)
            .borderRadius(Radius.control)
            .backgroundColor($r('app.color.accent_soft'))
            .alignItems(VerticalAlign.Center)

            ForEach(this.store.watermarkPresets, (preset: WatermarkPreset) => {
              this.PresetCard(preset)
            }, (preset: WatermarkPreset): string => preset.id + '_' + preset.text)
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
