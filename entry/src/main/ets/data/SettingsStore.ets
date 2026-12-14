import { common } from '@kit.AbilityKit';
import { AppSettings, BGI_DIAGONAL, BGI_GRID, BGI_NONE, BGI_WAVE, MODE_SYSTEM, SORT_CREATED } from '../model/AppSettings';
import { PrefStore } from './PrefStore';

const KEY_DEFAULT_QUADRANT: string = 'set_default_quadrant';
const KEY_SORT_MODE: string = 'set_sort_mode';
const KEY_COLOR_MODE: string = 'set_color_mode';
const KEY_SHOW_DONE: string = 'set_show_completed_today';
const KEY_WIDGET_LINES: string = 'set_widget_lines';
const KEY_BG_MODE: string = 'set_bg_mode';
const KEY_BG_IMAGE: string = 'set_bg_image';
const KEY_BG_CUSTOM: string = 'set_bg_custom_path';
const KEY_HANDED: string = 'set_handed_enabled';
const KEY_CAPSULE_ALPHA: string = 'set_capsule_alpha';
const KEY_NEWYEAR_THEME: string = 'set_newyear_theme';

/** 设置仓储：一次读入内存，改动即落盘并保持内存同步 */
export class SettingsStore {
  private static settings: AppSettings = new AppSettings();
  private static loaded: boolean = false;

  static async init(context: common.Context): Promise<void> {
    if (SettingsStore.loaded) {
      return;
    }
    await PrefStore.init(context);
    const next: AppSettings = new AppSettings();
    const quadrant: number = PrefStore.getNumber(KEY_DEFAULT_QUADRANT, 1);
    next.defaultQuadrant = quadrant >= 1 && quadrant <= 4 ? quadrant : 1;
    const sortMode: number = PrefStore.getNumber(KEY_SORT_MODE, SORT_CREATED);
    next.sortMode = sortMode >= 0 && sortMode <= 2 ? sortMode : SORT_CREATED;
    const colorMode: number = PrefStore.getNumber(KEY_COLOR_MODE, MODE_SYSTEM);
    next.colorMode = colorMode >= 0 && colorMode <= 2 ? colorMode : MODE_SYSTEM;
    next.showCompletedToday = PrefStore.getBool(KEY_SHOW_DONE, true);
    const lines: number = PrefStore.getNumber(KEY_WIDGET_LINES, 3);
    next.widgetLines = lines >= 1 && lines <= 8 ? lines : 3;
    const bgMode: number = PrefStore.getNumber(KEY_BG_MODE, 0);
    next.bgMode = bgMode >= 0 && bgMode <= 3 ? bgMode : 0;
    const bgImage: number = PrefStore.getNumber(KEY_BG_IMAGE, BGI_NONE);
    // 旧版纸纹/星点/方格等已下线，历史值统一回落到「无」；网格(key=2)保留为发丝网格
    next.bgImage = bgImage === BGI_WAVE || bgImage === BGI_DIAGONAL || bgImage === BGI_GRID ? bgImage : BGI_NONE;
    next.bgCustomPath = PrefStore.getString(KEY_BG_CUSTOM, '');
    next.handedEnabled = PrefStore.getBool(KEY_HANDED, true);
    const capsuleAlpha: number = PrefStore.getNumber(KEY_CAPSULE_ALPHA, 30);
    next.capsuleAlpha = capsuleAlpha >= 10 && capsuleAlpha <= 90 ? capsuleAlpha : 30;
    next.newYearTheme = PrefStore.getBool(KEY_NEWYEAR_THEME, false);
    SettingsStore.settings = next;
    SettingsStore.loaded = true;
  }

  static current(): AppSettings {
    return SettingsStore.settings.copy();
  }

  static async save(next: AppSettings): Promise<void> {
    SettingsStore.settings = next.copy();
    await PrefStore.put(KEY_DEFAULT_QUADRANT, next.defaultQuadrant);
    await PrefStore.put(KEY_SORT_MODE, next.sortMode);
    await PrefStore.put(KEY_COLOR_MODE, next.colorMode);
    await PrefStore.put(KEY_SHOW_DONE, next.showCompletedToday);
    await PrefStore.put(KEY_WIDGET_LINES, next.widgetLines);
    await PrefStore.put(KEY_BG_MODE, next.bgMode);
    await PrefStore.put(KEY_BG_IMAGE, next.bgImage);
    await PrefStore.put(KEY_BG_CUSTOM, next.bgCustomPath);
    await PrefStore.put(KEY_HANDED, next.handedEnabled);
    await PrefStore.put(KEY_CAPSULE_ALPHA, next.capsuleAlpha);
    await PrefStore.put(KEY_NEWYEAR_THEME, next.newYearTheme);
  }
}
