/**
 * 应用设置：全部为设备级偏好，落 preferences。
 * 每一项都在界面上有实际效果，不做纯装饰。
 */

/** 排序模式 */
export const SORT_CREATED: number = 0;
export const SORT_DUE: number = 1;
export const SORT_IMPORTANT: number = 2;

/** 外观模式，映射 ConfigurationConstant.ColorMode */
export const MODE_SYSTEM: number = 0;
export const MODE_LIGHT: number = 1;
export const MODE_DARK: number = 2;

/** 页面背景色：0 默认浅灰 / 1 暖米 / 2 冷蓝 / 3 薄荷 */
export const BG_DEFAULT: number = 0;
export const BG_WARM: number = 1;
export const BG_COOL: number = 2;
export const BG_MINT: number = 3;

/** 内置底纹：0 无（纯色）/ 2 发丝网格 / 3 柔波 / 5 斜纹。三种底纹各自独立、互不混合。 */
export const BGI_NONE: number = 0;
export const BGI_GRID: number = 2;
export const BGI_WAVE: number = 3;
export const BGI_DIAGONAL: number = 5;

export class AppSettings {
  /** 新建任务默认落入的象限 */
  defaultQuadrant: number = 1;
  /** 任务排序：0 最新创建 / 1 截止优先 / 2 重要优先 */
  sortMode: number = SORT_CREATED;
  /** 外观：0 跟随系统 / 1 浅色 / 2 深色 */
  colorMode: number = MODE_SYSTEM;
  /** 顶栏是否显示「今日完成」计数 */
  showCompletedToday: boolean = true;
  /** 大卡片（6*4）显示的清单条数 */
  widgetLines: number = 3;
  /** 页面背景：0 默认 / 1 暖米 / 2 冷蓝 / 3 薄荷 */
  bgMode: number = BG_DEFAULT;
  /** 内置底纹：0 无（用纯色）/ 2 发丝网格 / 3 柔波 / 5 斜纹 */
  bgImage: number = BGI_NONE;
  /** 用户自选背景图片路径（应用沙盒内），非空时优先于内置底图 */
  bgCustomPath: string = '';
  /** 智感握姿：底部新增按钮跟随握持手左右切换 */
  handedEnabled: boolean = true;
  /** 时间线胶囊不透明度：10-90（百分比），越低越透，配合玻璃模糊 */
  capsuleAlpha: number = 30;
  /** 元旦主题：开启后四个页签顶部显示彩灯/雪花/2027 装饰 */
  newYearTheme: boolean = false;

  copy(): AppSettings {
    const next: AppSettings = new AppSettings();
    next.defaultQuadrant = this.defaultQuadrant;
    next.sortMode = this.sortMode;
    next.colorMode = this.colorMode;
    next.showCompletedToday = this.showCompletedToday;
    next.widgetLines = this.widgetLines;
    next.bgMode = this.bgMode;
    next.bgImage = this.bgImage;
    next.bgCustomPath = this.bgCustomPath;
    next.handedEnabled = this.handedEnabled;
    next.capsuleAlpha = this.capsuleAlpha;
    next.newYearTheme = this.newYearTheme;
    return next;
  }
}

/** 选项元数据，供设置面板渲染胶囊按钮 */
export class SettingOption {
  key: number;
  label: string;

  constructor(key: number, label: string) {
    this.key = key;
    this.label = label;
  }
}

export const SORT_OPTIONS: SettingOption[] = [
  new SettingOption(SORT_CREATED, '最新创建'),
  new SettingOption(SORT_DUE, '截止优先'),
  new SettingOption(SORT_IMPORTANT, '重要优先')
];

export const COLOR_MODE_OPTIONS: SettingOption[] = [
  new SettingOption(MODE_LIGHT, '浅色'),
  new SettingOption(MODE_DARK, '深色')
];

export const WIDGET_LINE_OPTIONS: SettingOption[] = [
  new SettingOption(2, '2 条'),
  new SettingOption(3, '3 条'),
  new SettingOption(5, '5 条')
];

export const BG_MODE_OPTIONS: SettingOption[] = [
  new SettingOption(BG_DEFAULT, '默认'),
  new SettingOption(BG_WARM, '暖米'),
  new SettingOption(BG_COOL, '冷蓝'),
  new SettingOption(BG_MINT, '薄荷')
];

/** 内置底纹选项：三种独立纹理，仅作页面基底不承载语义、互不叠加 */
export const BG_IMAGE_OPTIONS: SettingOption[] = [
  new SettingOption(BGI_NONE, '无'),
  new SettingOption(BGI_WAVE, '柔波'),
  new SettingOption(BGI_DIAGONAL, '斜纹'),
  new SettingOption(BGI_GRID, '发丝网格')
];
