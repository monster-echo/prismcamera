import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { display, window } from '@kit.ArkUI';
import { Colors } from '../common/Colors';
import { CamStore } from '../services/CamStore';

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | null = null;

  private density(): number {
    try {
      const d = display.getDefaultDisplaySync();
      return d.densityPixels > 0 ? d.densityPixels : 3;
    } catch (_e) {
      return 3;
    }
  }

  private syncWindowMetrics(win: window.Window): void {
    try {
      const dens = this.density();
      const rect = win.getWindowProperties().windowRect;
      let topVp = 0;
      let bottomVp = 0;
      try {
        topVp = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect.height / dens;
      } catch (_e) {}
      try {
        bottomVp = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR).bottomRect.height / dens;
      } catch (_e) {}
      if (bottomVp <= 0) {
        try {
          bottomVp = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).bottomRect.height / dens;
        } catch (_e) {}
      }
      CamStore.get().updateWindowLayout(rect.width / dens, topVp, bottomVp);
    } catch (_e) {}
  }

  onCreate(_want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    CamStore.get().init(this.context);
  }

  onForeground(): void {
    CamStore.get().onAppForeground();
  }

  onBackground(): void {
    CamStore.get().onAppBackground();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.getMainWindow().then((win: window.Window) => {
      this.mainWindow = win;
      try {
        win.setWindowKeepScreenOn(true);
      } catch (_e) {}
      try {
        win.setWindowSystemBarProperties({
          statusBarColor: Colors.transparent,
          statusBarContentColor: Colors.white,
          navigationBarColor: Colors.transparent,
          navigationBarContentColor: Colors.white
        });
      } catch (_e) {}

      this.syncWindowMetrics(win);
      win.on('windowSizeChange', () => {
        if (this.mainWindow) {
          this.syncWindowMetrics(this.mainWindow);
        }
      });
    }).catch((): void => {});

    windowStage.loadContent('pages/Index', (): void => {});
  }

  onDestroy(): void {
    CamStore.get().shutdown();
  }
}
