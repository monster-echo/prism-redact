import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { display, window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { VaultStore } from '../services/VaultStore';

const TAG: string = 'EntryAbility';

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | null = null;

  private readDensity(): number {
    try {
      const d: display.Display = display.getDefaultDisplaySync();
      return d.densityPixels > 0 ? d.densityPixels : 3;
    } catch (_e) {
      return 3;
    }
  }

  private syncWindowMetrics(win: window.Window): void {
    try {
      const density: number = this.readDensity();
      const rect: window.Rect = win.getWindowProperties().windowRect;
      let topSafeVp: number = 0;
      let bottomSafeVp: number = 0;

      try {
        topSafeVp = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect.height / density;
      } catch (_e) {}

      try {
        bottomSafeVp =
          win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR).bottomRect.height / density;
      } catch (_e) {}

      if (bottomSafeVp <= 0) {
        try {
          bottomSafeVp =
            win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).bottomRect.height / density;
        } catch (_e) {}
      }

      VaultStore.getInstance().updateWindowLayout(
        rect.width / density,
        rect.height / density,
        topSafeVp,
        bottomSafeVp
      );
    } catch (_e) {}
  }

  onCreate(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    const store: VaultStore = VaultStore.getInstance();
    const isDark: boolean = this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    store.updateDarkMode(isDark);
    store.handleIncomingWant(want);
    store.init(this.context).catch((e: Error): void => {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'VaultStore init error: %{public}s', e.message);
    });
  }

  onNewWant(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    VaultStore.getInstance().handleIncomingWant(want);
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    if (newConfig && newConfig.colorMode !== undefined) {
      const isDark: boolean = newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      VaultStore.getInstance().updateDarkMode(isDark);
    }
  }

  onForeground(): void {
    VaultStore.getInstance().onAppForeground();
  }

  onBackground(): void {
    VaultStore.getInstance().onAppBackground();
  }

  private bindWindowStage(windowStage: window.WindowStage): void {
    const store: VaultStore = VaultStore.getInstance();
    windowStage.getMainWindow().then((win: window.Window): void => {
      this.mainWindow = win;
      store.setMainWindow(win);
      store.syncStatusBar(windowStage);
      this.syncWindowMetrics(win);
      try {
        win.on('windowSizeChange', (): void => {
          if (this.mainWindow) {
            this.syncWindowMetrics(this.mainWindow);
          }
        });
        win.on('avoidAreaChange', (): void => {
          if (this.mainWindow) {
            this.syncWindowMetrics(this.mainWindow);
          }
        });
      } catch (_e) {}
    }).catch((): void => {});

    windowStage.loadContent('pages/Index', (err): void => {
      if (err && err.code) {
        hilog.error(AppConstants.HILOG_DOMAIN, TAG, 'loadContent failed code=%{public}d', err.code);
      }
    });
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    this.bindWindowStage(windowStage);
  }

  onWindowStageRestore(windowStage: window.WindowStage): void {
    this.bindWindowStage(windowStage);
  }

  onWindowStageDestroy(): void {
    if (this.mainWindow) {
      try {
        this.mainWindow.off('windowSizeChange');
        this.mainWindow.off('avoidAreaChange');
      } catch (_e) {}
      this.mainWindow = null;
      VaultStore.getInstance().setMainWindow(null);
    }
  }
}
