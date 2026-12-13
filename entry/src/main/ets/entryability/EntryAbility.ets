import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { SettingsStore } from '../data/SettingsStore';
import { MODE_DARK, MODE_LIGHT, MODE_SYSTEM, AppSettings } from '../model/AppSettings';

const DOMAIN: number = 0x0000;
const TAG: string = 'QuadrantTodo';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'Ability onCreate');
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // 在任何 setColorMode 之前固化系统真实深浅色，供新建待办弹层匹配系统键盘配色。
    // 官方约束：应用 setColorMode 后无法再通过订阅感知系统深浅色变化，故必须提前独立保存。
    AppStorage.setOrCreate('systemColorMode', this.context.config.colorMode);
    AppStorage.setOrCreate('appearanceColorMode', this.context.config.colorMode);
    // 先把外观设置应用好，再加载页面，避免启动瞬间的浅色闪烁
    // 字号完全由 configuration.json 的 fontSizeScale:followSystem 跟随系统
    this.applyLaunchPreferences().then(() => {
      windowStage.loadContent('pages/Index', async (err) => {
        if (err.code) {
          hilog.error(DOMAIN, TAG, 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
          return;
        }
        // 沉浸式：内容延伸到状态栏与导航条，页面内按安全区避让，顶栏与状态栏背景一致
        // 状态栏图标颜色随应用 colorMode 自动适配，无需显式设置
        try {
          const win: window.Window = await windowStage.getMainWindow();
          await win.setWindowLayoutFullScreen(true);
        } catch (err2) {
          hilog.warn(DOMAIN, TAG, 'immersive layout failed: %{public}s', (err2 as Error).message);
        }
        hilog.info(DOMAIN, TAG, 'Succeeded in loading the content.');
      });
    });
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    // 应用外观状态始终跟随配置回调（自定义背景时会被 setColorMode 固定为背景明暗）
    AppStorage.setOrCreate('appearanceColorMode', newConfig.colorMode);
    // 系统真实深浅色只在应用未固定外观时刷新：一旦 setColorMode 固定，
    // 该回调携带的将是应用设定值而非系统值，此时必须保留已捕获的系统值供弹层匹配系统键盘。
    try {
      const settings: AppSettings = SettingsStore.current();
      if (settings.colorMode === MODE_SYSTEM && settings.bgCustomPath.length === 0) {
        AppStorage.setOrCreate('systemColorMode', newConfig.colorMode);
      }
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'sync systemColorMode failed: %{public}s', (err as Error).message);
    }
  }

  private async applyLaunchPreferences(): Promise<void> {
    try {
      await SettingsStore.init(this.context);
      const settings: AppSettings = SettingsStore.current();
      const mode: number = settings.colorMode;
      let target: ConfigurationConstant.ColorMode = ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
      if (mode === MODE_DARK) {
        target = ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      } else if (mode === MODE_LIGHT) {
        target = ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
      }
      this.context.getApplicationContext().setColorMode(target);
      // 字体不再在应用内干预，完全跟随系统字号（configuration.json followSystem）
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'apply launch preferences failed: %{public}s', (err as Error).message);
    }
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, TAG, 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, 'Ability onForeground');
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, 'Ability onBackground');
  }
}
