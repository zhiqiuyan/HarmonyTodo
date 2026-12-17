import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { unifiedDataChannel } from '@kit.ArkData';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { motion } from '@kit.MultimodalAwarenessKit';
import { window, KeyboardAvoidMode, curves, uiAppearance } from '@kit.ArkUI';
import { fileIo as fs } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { image } from '@kit.ImageKit';
import { QuadrantMeta, QUADRANTS, TaskItem, Q1, Q2 } from '../model/TaskItem';
import { Account } from '../model/Account';
import { dailyQuote, QuoteItem } from '../model/Quote';
import {
  AppSettings, BG_IMAGE_OPTIONS, BGI_DIAGONAL, BGI_GRID, BGI_WAVE, COLOR_MODE_OPTIONS,
  MODE_DARK, MODE_LIGHT, MODE_SYSTEM, SORT_OPTIONS, SettingOption
} from '../model/AppSettings';
import { TaskRepository } from '../data/TaskRepository';
import { AccountStore } from '../data/AccountStore';
import { SettingsStore } from '../data/SettingsStore';
import { PrefStore } from '../data/PrefStore';
import { WidgetBridge } from '../data/WidgetBridge';
import { HuaweiAuthService, HuaweiIdProfile } from '../data/HuaweiAuthService';
import { BackupService, BackupResult } from '../data/BackupService';
import { LocalCalService, LocalCalResult } from '../data/LocalCalService';
import { ReminderService } from '../data/ReminderService';
import { SmartAddService, ParsedTask } from '../data/SmartAddService';
import { SpeechAsrService, AsrState, AsrCallbacks } from '../data/SpeechAsrService';
import { DateUtil } from '../common/DateUtil';

const DOMAIN: number = 0x0000;
const TAG: string = 'QuadrantTodo';
const APP_VERSION: string = '2.0.5';
/** 首启同意标记：卸载重装导致本机数据清空后，才会再次展示协议与隐私说明 */
const KEY_AGREE_ACCEPTED: string = 'agree_accepted';
/** 全局玻璃磨砂不透明度固定 20%，不再提供设置项 */
const GLASS_ALPHA: number = 20;
  /** 元旦装饰彩灯配色：红金蓝绿循环，深浅色下均清晰 */
const NEWYEAR_BULB_COLORS: string[] = ['#FF3B30', '#FFC107', '#0A84FF', '#34C759', '#FF9500', '#FF2D55'];
/** 飘雪帧间隔 40ms；单片下落约 6 秒；总时长 40ms × 1500 = 60 秒，播完自动停止 */
const SNOW_TICK_MS: number = 40;
const SNOW_CYCLE: number = 1500;
const SNOW_FALL_FRAMES: number = 150;
/**
 * 雪花分布表：横向占比(0~1)、字号、起始延迟帧（0~300，错峰陆续出现）、最大不透明度。
 * 每片落完停一个下落后重新从顶部出现，形成持续约 60 秒的陆续飘雪；覆盖整屏宽度。
 */const SNOW_SEEDS: number[][] = [
  [0.05, 12, 0, 0.90],
  [0.14, 9, 235, 0.70],
  [0.23, 11, 100, 0.85],
  [0.31, 8, 285, 0.65],
  [0.39, 13, 45, 0.95],
  [0.47, 9, 170, 0.72],
  [0.55, 10, 20, 0.80],
  [0.63, 12, 250, 0.88],
  [0.71, 8, 135, 0.62],
  [0.79, 11, 295, 0.82],
  [0.87, 9, 65, 0.70],
  [0.94, 13, 200, 0.92],
  [0.19, 8, 115, 0.58],
  [0.68, 9, 275, 0.60]
];

/**
 * 彩灯串灯泡：坐标取自参考实现（三个挂钩 0/100/200/300，贝塞尔控制点 y=17，
 * 每段在 t=0.2/0.5/0.8 各挂一颗，共 9 颗）。
 * 第一列为横向占比（%），第二列为悬挂深度（vp，同在 0~22 的坐标空间内）。
 */
const LIGHT_BULBS: number[][] = [
  [6.67, 7.6], [16.67, 10.5], [26.67, 8.8],
  [40.00, 8.8], [50.00, 10.5], [60.00, 7.6],
  [73.33, 7.6], [83.33, 10.5], [93.33, 8.8]
];

/**
 * 彩灯铁丝：由 Canvas 按实测宽度画三段下垂曲线，控制点 y=17；
 * 灯泡的横坐标与铁丝共用同一套屏幕宽度换算，保证整条线完整贯通。
 */

/** 彩灯串配色：红金蓝绿循环 */
const LIGHT_COLORS: string[] = ['#FF3B30', '#FFC107', '#0A84FF', '#34C759'];

/** 彩灯串左右留白（vp）：灯串挂在状态栏下方、横跨整宽，两端各留一点空隙 */
const LIGHT_INSET: number = 10;


/**
 * 输入框独立成组件。
 * 之前输入框直接写在页面里，每敲一个字都会把整页（四个格子 + 全部任务卡）重绘一次，
 * 中文输入法组词时尤其卡。抽成子组件后，打字只重绘这个输入框自己。
 */
@Component
struct QuickInput {
  @Link text: string;
  @Prop placeholder: string = '';
  @Prop boxHeight: number = 32;
  @Prop fontSize: number = 12;
  @Prop boxBg: ResourceColor = Color.Transparent;
  /** 是否启用玻璃模糊；键盘同色面板传 false */
  @Prop blurEnabled: boolean = true;
  @Prop textColor: ResourceColor = $r('app.color.fg');
  @Prop hintColor: ResourceColor = $r('app.color.muted');
  @Prop topMargin: number = 0;
  @Prop inputId: string = '';
  /** 右侧叠加关闭按钮时为文字预留的空间（vp） */
  @Prop suffixSpace: number = 0;
  onCommit: () => void = () => {
  };
  onTextChange: (value: string) => void = () => {
  };

  build() {
    TextInput({ placeholder: this.placeholder, text: this.text })
      .placeholderColor(this.hintColor)
      .placeholderFont({ size: this.fontSize })
      .fontSize(this.fontSize)
      .fontColor(this.textColor)
      .height(this.boxHeight)
      .width('100%')
      .borderRadius(8)
      .padding({ left: 12, right: 12 + this.suffixSpace })
      .margin({ top: this.topMargin })
      .backgroundColor(this.boxBg)
      .backgroundBlurStyle(this.blurEnabled ? BlurStyle.Thin : BlurStyle.NONE)
      .id(this.inputId)
      .onChange((value: string) => {
        this.text = value;
        this.onTextChange(value);
      })
      .onSubmit(() => {
        this.onCommit();
      })
  }
}


@Entry
@Component
struct Index {
  /** 未完成任务全集，四个格子按象限过滤渲染 */
  @State tasks: TaskItem[] = [];
  /** 全部任务（含已完成），归类页按周统计与已完成弹窗共用此源 */
  @State allTasks: TaskItem[] = [];
  @State ready: boolean = false;
  @State completedToday: number = 0;
  /** 跨象限拖拽：当前被拖动的任务 id 与高亮的落点象限 */
  @State dragTaskId: number = 0;
  @State dropTargetQuad: number = 0;

  /** 账号与设置（账号仅作数据维度，不再提供管理界面） */
  @State account: Account = new Account();
  @State settings: AppSettings = new AppSettings();
  /** 系统深浅色实时同步：应用外观配色来源，可能被 setColorMode 固定 */
  @StorageProp('appearanceColorMode') appearanceColorMode: number = ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
  /** 系统真实深浅色：在任何 setColorMode 之前捕获，回退来源 */
  @StorageProp('systemColorMode') systemColorMode: number = ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
  /** 新建待办弹层配色的响应式来源：uiAppearance.getDarkMode() 为非响应式主动读取，
   *  且应用 setColorMode 后无法订阅系统深浅色变化；故弹层显示期间轮询写入本状态驱动即时刷新。 */
  @State sysLight: boolean = true;
  /** 系统色轮询定时器：仅弹层显示期间运行，隐藏即停避免空转耗电 */
  private sysLightTimer: number = -1;
  /** 元旦飘雪：每次播放 6 秒（150 帧 × 40ms）后自动停住 */
  @State snowPhase: number = 0;
  @State snowVisible: boolean = false;
  private snowTimer: number = -1;
  /** 彩灯闪烁相位与雪分离：雪停后彩灯继续闪，不随雪花一起静止 */
  @State lightPhase: number = 0;
  private lightTimer: number = -1;
  @State showSettings: boolean = false;

  /** 协议与隐私说明：false 时全屏展示首启页，同意前无法使用应用；设置内不再提供查看入口 */
  @State agreed: boolean = true;

  /** 设置页两级菜单：-1=一级分类列表，0=通用 1=偏好 2=同步 3=关于；默认一级 */
  @State settingsGroup: number = -1;

  /** 新建待办底部输入行：点悬浮加号浮出，随键盘上浮；编辑已有待办仍走全屏编辑器 */
  @State @Watch('onOverlayVisibleChange') showDock: boolean = false;
  /** 编辑面板 */
  @State showEditor: boolean = false;
  @State editingId: number = 0;
  @State draftTitle: string = '';
  @State draftQuadrant: number = Q1;
  @State draftDue: number = 0;
  @State draftImportant: boolean = false;
  @State draftDate: Date = new Date();
  @State showCalendar: boolean = false;
  /** 新建待办日期弹窗：DatePicker 上下滑动选择，确认前先放临时日期 */
  @State @Watch('onOverlayVisibleChange') showDatePicker: boolean = false;
  @State pickedDate: Date = new Date();
  /** 日期弹窗回写目标：false=全屏编辑页 draftDue，true=底部输入行 dockDue */
  @State datePickerForDock: boolean = false;
  /** B 方案编辑屏：当前状态（待办中 / 已完成） */
  @State draftDone: boolean = false;
  @State editingDone: boolean = false;

  /** 归类说明面板 */
  @State showRuler: boolean = false;

  /** 已完成面板 */
  @State showDone: boolean = false;
  @State doneTasks: TaskItem[] = [];

  /** 底部导航当前页签：0=时间轴 1=四象限矩阵 2=归类统计 3=设置；v3 启动默认落在四象限 */
  @State navTab: number = 1;
  /** 导航项点击弹跳：记录正在弹跳的 tab（-1=无），驱动 scale 动画 */
  @State navBounceTab: number = -1;
  /** 智感握姿：底部导航整组跟手（左手时靠左，右手 / 未识别时靠右） */
  @State handedEnabled: boolean = true;
  @State navLeft: boolean = false;
  /** 截止日系统提醒总开关（与 ReminderService 的启用状态双向同步） */
  @State reminderEnabled: boolean = true;
  private holdingHandCallback: Callback<motion.HoldingHandStatus> = (status: motion.HoldingHandStatus): void => {
    if (!this.handedEnabled) {
      return;
    }
    if (status === motion.HoldingHandStatus.LEFT_HAND_HELD) {
      this.navLeft = true;
    } else if (status === motion.HoldingHandStatus.RIGHT_HAND_HELD) {
      this.navLeft = false;
    }
  };

  /** 归类统计负载粒度：0=日 1=周 2=月（默认周） */
  @State loadGran: number = 1;

  /** 时间轴主屏：象限筛选（0=全部）与统一输入行 */
  @State timelineFilter: number = 0;
  @State timelineInput: string = '';
  /** 时间轴新建待办的排期：0=无排期（默认） */
  @State dockDue: number = 0;
  /** 新建行当前选中的象限：仅用于按钮加深反馈，不改变「有字归入/无字筛选」逻辑 */
  @State dockQuadrant: number = 0;
  /** 输入行编辑态：>0 表示正在修改该待办（复用新建行与同一套键盘交互） */
  @State dockEditId: number = 0;
  /** 编辑态保留原重要标记，避免经输入行保存时丢失 */
  @State dockEditImportant: boolean = false;
  /** 智能解析给出的象限落点（0=未由智能设置）；回车提交优先采用，不改变列表筛选 */
  @State smartTargetQuad: number = 0;
  /** 「+」长按刚触发的时刻，用于屏蔽长按松手后补发的点击；时间戳方式不会误伤下一次短按 */
  private plusLongTime: number = 0;

  /** 短按「+」的本地 AI 语音胶囊：识别完成后自动整理成结构化待办 */
  @State @Watch('onOverlayVisibleChange') showVoicePanel: boolean = false;
  /** AI 整理后的待办标题 */
  @State voiceText: string = '';
  /** 语音识别原话（整理前），仅用于面板内的对照展示 */
  @State voiceRaw: string = '';
  /** 端侧整理台三态：0=正在听 1=AI 自动整理中（标题+象限先落位）2=已整理好（四行落齐） */
  @State @Watch('onVoicePhaseChange') voicePhase: number = 0;
  /** AI 是否正在自动整理（日期/象限/重要/标题） */
  @State voiceOrganizing: boolean = false;
  /** 语音识别状态：0 空闲 1 识别中 2 已完成 3 失败 */
  @State voiceState: number = AsrState.IDLE;
  /** 语音面板提示文案（权限/引擎失败等原因） */
  @State voiceHint: string = '';
  /** 语音识别出的待办落点，确认后写入；0 表示尚未解析出象限 */
  @State voiceTargetQuad: number = 0;
  @State voiceDue: number = 0;
  @State voiceImportant: boolean = false;
  /** AI 胶囊跑马灯：由定时器每 1.6s 翻转一次，驱动流光横扫 */
  @State marqueeOn: boolean = false;
  private marqueeTimer: number = -1;
  private asr: SpeechAsrService = SpeechAsrService.getInstance();
  private asrCallbacks: AsrCallbacks = {
    onState: (state: AsrState, text: string): void => {
      this.onAsrState(state, text);
    },
    onComplete: (finalText: string): void => {
      this.onAsrComplete(finalText);
    }
  };

  /**
   * 时间线胶囊淡出：按滚动位置逐帧连续计算 opacity（0~1）。
   * 淡出区间严格落在底部导航栏那一段：胶囊中心进入导航栏顶 → 到视口底（导航栏下）线性降为 0。
   * 与背景色无关，自定义壁纸/内置底纹下效果一致。key = 任务 id，值 = 当前透明度。
   */
  @State capsuleFade: Map<number, number> = new Map();
  /** 时间线列表滚动控制器与视口几何：onDidScroll/onAreaChange 逐帧更新 */
  private timelineScroller: Scroller = new Scroller();
  private timelineScrollY: number = 0;
  private timelineListH: number = 0;

  /** 四个格子的快速输入框内容（编辑面板与兼容旧数据保留） */
  @State inputQ1: string = '';
  @State inputQ2: string = '';
  @State inputQ3: string = '';
  @State inputQ4: string = '';


  /** 华为账号与云备份 */
  @State hwNickName: string = '';
  @State hwAvatar: string = '';
  @State hwOpenId: string = '';
  @State hwBusy: boolean = false;
  @State hwError: string = '';
  @State autoBackup: boolean = true;
  @State lastBackupText: string = '';
  @State backupBusy: boolean = false;

  /** 本机日历（HarmonyOS Calendar Kit） */
  @State localCalEnabled: boolean = false;
  @State localCalLast: string = '';
  @State localCalBusy: boolean = false;
  private localCalGuard: number = 0;

  /** 沉浸式安全区避让（vp） */
  @State topInset: number = 0;
  @State bottomInset: number = 0;
  /** 全屏高度（vp）：仅在初始化、键盘未弹起时读取一次，背景层固定用它，避免键盘 RESIZE 时背景跟着上移 */
  @State fullScreenHeight: number = 0;
  /** 全屏宽度（vp）：飘雪按比例分布在整个屏幕宽度上 */
  @State screenWidth: number = 0;
  /** 软键盘是否弹起：弹起时归零底部留白，让输入行贴住键盘上沿 */
  @State keyboardVisible: boolean = false;

  private ctx: common.UIAbilityContext | undefined = undefined;
  /** 彩灯铁丝画布：按实测宽度绘制完整下垂曲线，避免 Path 组件被裁切 */
  private lightCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));

  aboutToAppear(): void {
    // 官方推荐：底部操作栏被键盘遮挡时用压缩模式，内容区高度减去键盘高度
    this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
    this.boot();
    // 智感握姿：按住握持手状态变化时整组迁移底部导航；不支持的机型保持默认布局
    try {
      if (canIUse('SystemCapability.MultimodalAwareness.Motion')) {
        motion.on('holdingHandChanged', this.holdingHandCallback);
      }
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'holdingHandChanged subscribe failed: %{public}s', (error as Error).message);
    }
  }

  aboutToDisappear(): void {
    // 停止系统深浅色轮询，避免页面销毁后定时器空转
    if (this.sysLightTimer !== -1) {
      clearInterval(this.sysLightTimer);
      this.sysLightTimer = -1;
    }
    // 停止元旦飘雪与彩灯闪烁定时器，避免页面销毁后空转
    this.stopSnowfall();
    this.syncLightTimer(false);
    // 释放语音识别引擎，避免退出后麦克风被占用
    this.asr.shutdown();
    try {
      if (canIUse('SystemCapability.MultimodalAwareness.Motion')) {
        motion.off('holdingHandChanged', this.holdingHandCallback);
      }
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'holdingHandChanged unsubscribe failed: %{public}s', (error as Error).message);
    }
  }

  /** 首启协议未确认前拦截返回键 */
  onBackPress(): boolean {
    return !this.agreed;
  }

  /* ==================== 数据 ==================== */

  private async boot(): Promise<void> {
    try {
      const context: common.UIAbilityContext =
        this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.ctx = context;
      await AccountStore.init(context);
      await SettingsStore.init(context);
      this.settings = SettingsStore.current();
      if (this.settings.newYearTheme) {
        this.startSnowfall();
      }
      this.syncLightTimer(this.settings.newYearTheme);
      await this.loadCustomBg();
      this.handedEnabled = this.settings.handedEnabled;
      if (!this.handedEnabled) {
        this.navLeft = false;
      }
      this.account = AccountStore.active();
      this.agreed = PrefStore.getBool(KEY_AGREE_ACCEPTED, false);

      const repo: TaskRepository = TaskRepository.getInstance();
      await repo.init(context);
      repo.useAccount(this.account.id);
      this.applyEffectiveColorMode();
      // 初始化弹层配色来源：系统真实深浅色（不受壁纸触发的 setColorMode 影响）
      this.syncSystemLight();
      this.refreshHuaweiState();
      // 自动备份入口已移除：关闭历史设置中残留的自动备份，避免后台继续上传
      this.autoBackup = false;
      try {
        await BackupService.setAutoEnabled(false);
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'disable auto backup failed: %{public}s', (err as Error).message);
      }
      this.refreshBackupState();
      await LocalCalService.init(context);
      this.refreshLocalCalState();
      await ReminderService.init(context);
      this.reminderEnabled = ReminderService.isEnabled();
      this.computeInsets();
      await this.reload();
      // 启动 / 回前台时按当前任务集对账一次系统提醒（静默，不弹权限框）
      ReminderService.syncAll(this.allTasks);
      this.ready = true;
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'boot failed: %{public}s', (err as Error).message);
      this.toast('初始化失败：' + (err as Error).message);
    }
  }

  /** 读取状态栏/导航条高度，内容按安全区避让，背景延伸到状态栏 */
  private async computeInsets(): Promise<void> {
    if (this.ctx === undefined) {
      return;
    }
    try {
      const win: window.Window = await window.getLastWindow(this.ctx);
      win.on('keyboardHeightChange', (height: number) => {
        const wasVisible: boolean = this.keyboardVisible;
        const nowVisible: boolean = height > 0;
        this.keyboardVisible = nowVisible;
        // 键盘由可见收起（点键盘小三角）时，输入行已失去存在意义；
        // 不关则残留半截在底部挡住主页面。用「可见→不可见」跃迁判断，
        // 避免输入法切换瞬间的 0 高度误触发。
        if (wasVisible && !nowVisible && this.showDock) {
          this.closeDock();
        }
      });
      const sysArea: window.AvoidArea =
        win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const navArea: window.AvoidArea =
        win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      this.topInset = this.getUIContext().px2vp(sysArea.topRect.height);
      this.bottomInset = this.getUIContext().px2vp(navArea.bottomRect.height);
      // 键盘未弹起时的窗口高度即全屏高度，固定给背景层使用
      this.fullScreenHeight = this.getUIContext().px2vp(win.getWindowProperties().windowRect.height);
      this.screenWidth = this.getUIContext().px2vp(win.getWindowProperties().windowRect.width);
    } catch (err) {
      this.topInset = 0;
      this.bottomInset = 0;
      this.fullScreenHeight = 0;
    }
  }

  private async reload(): Promise<void> {
    try {
      this.tasks = await TaskRepository.getInstance().listActive(this.settings.sortMode);
      this.allTasks = await TaskRepository.getInstance().listAll();
      this.completedToday = await TaskRepository.getInstance().countCompletedSince(DateUtil.todayStart());
      if (this.showDone) {
        this.loadDone();
      }
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'reload failed: %{public}s', (err as Error).message);
    }
  }

  /**
   * 任何写操作之后：只等本地库刷新（毫秒级）。
   * 卡片推送、云备份、日历同步全部延后到后台执行，
   * 否则「保存」要等好几秒（网络往返 + 卡片 IPC + 云端上传）才会有反应。
   */
  private async afterChange(): Promise<void> {
    await this.reload();
    // 系统提醒对账：让提醒集合始终等于「未完成 + 有截止日」任务集合
    ReminderService.syncAll(this.allTasks);
    // 卡片立即推送（纯本地构建，毫秒级）；网络类工作走防抖
    WidgetBridge.refreshAll(this.ctx).catch(() => {
    });
    this.scheduleSideWork();
  }

  private sideTimer: number = -1;

  /** 连续改动作业时只跑最后一次，避免每次都推卡片/备份 */
  private scheduleSideWork(): void {
    if (this.sideTimer !== -1) {
      clearTimeout(this.sideTimer);
    }
    this.sideTimer = setTimeout(() => {
      this.sideTimer = -1;
      this.runSideWork();
    }, 400);
  }

  private fmtCalTime(ms: number): string {
    const d: Date = new Date(ms);
    const p = (n: number): string => n.toString().padStart(2, '0');
    return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())} ${p(d.getHours())}:${p(d.getMinutes())}`;
  }

  /* ==================== 本机日历（系统日历） ==================== */

  private refreshLocalCalState(): void {
    this.localCalEnabled = LocalCalService.isEnabled();
    const last: number = LocalCalService.getLastSync();
    this.localCalLast = last > 0 ? this.fmtCalTime(last) : '';
  }

  /** 同步到系统日历：先要权限，再按「带截止日 + 未完成」对账 */
  private async localCalSync(showToast: boolean): Promise<void> {
    if (this.localCalBusy || this.ctx === undefined) {
      return;
    }
    this.localCalBusy = true;
    try {
      const granted: boolean = await LocalCalService.ensurePermission(this.ctx);
      if (!granted) {
        if (showToast) {
          this.toast('未获得日历权限，请在系统设置中允许「象限待办」访问日历');
        }
        return;
      }
      const tasks: TaskItem[] = await TaskRepository.getInstance().listAll();
      const result: LocalCalResult = await LocalCalService.syncNow(this.ctx, tasks);
      this.refreshLocalCalState();
      if (showToast) {
        this.toast(`已同步到系统日历：${result.summary()}`);
      }
    } catch (err) {
      if (showToast) {
        this.toast((err as Error).message);
      }
    } finally {
      this.localCalBusy = false;
    }
  }

  private async localCalToggle(on: boolean): Promise<void> {
    if (on) {
      const granted: boolean = this.ctx === undefined ? false :
        await LocalCalService.ensurePermission(this.ctx);
      if (!granted) {
        this.toast('需要日历权限才能同步，请在系统设置中允许「象限待办」访问日历');
        this.localCalEnabled = false;
        return;
      }
      await LocalCalService.setEnabled(true);
      this.localCalEnabled = true;
      await this.localCalSync(true);
      return;
    }
    await LocalCalService.setEnabled(false);
    this.refreshLocalCalState();
    this.toast('已停止自动同步，已写入的事件保留在本机日历中');
  }

  private confirmLocalCalClear(): void {
    this.getUIContext().showAlertDialog({
      title: '清除本机日历事件',
      message: '将删除「象限待办」写入系统日历的全部事件（不影响你手动创建的其他日程），是否继续？',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '清除',
        fontColor: $r('app.color.danger'),
        action: () => {
          this.doLocalCalClear();
        }
      }
    });
  }

  private async doLocalCalClear(): Promise<void> {
    if (this.ctx === undefined) {
      return;
    }
    try {
      const removed: number = await LocalCalService.clearAll(this.ctx);
      this.localCalLast = '';
      this.toast(`已清除 ${removed} 条日历事件`);
    } catch (err) {
      this.toast('清除失败：' + (err as Error).message);
    }
  }

  /** 后台自动同步：仅开关打开时执行，60s 节流，失败静默（不打扰用户） */
  private localCalAutoSync(): void {
    if (!this.localCalEnabled || this.localCalBusy || this.ctx === undefined) {
      return;
    }
    const now: number = Date.now();
    if (now - this.localCalGuard < 60000) {
      return;
    }
    this.localCalGuard = now;
    this.localCalSync(false);
  }

  private async runSideWork(): Promise<void> {
    if (this.autoBackup && this.ctx !== undefined) {
      BackupService.autoBackup(this.ctx);
    }
    this.localCalAutoSync();
  }

  /** 已完成列表与归类页共用 allTasks 数据源，按完成时间倒序取前 50 条 */
  private loadDone(): void {
    const done: TaskItem[] = [];
    for (let i = 0; i < this.allTasks.length; i++) {
      if (this.allTasks[i].completed) {
        done.push(this.allTasks[i]);
      }
    }
    done.sort((a: TaskItem, b: TaskItem) => b.updatedAt - a.updatedAt);
    this.doneTasks = done.slice(0, 50);
  }

  private openDone(): void {
    this.showDone = true;
    this.loadDone();
  }

  private async restoreTask(item: TaskItem): Promise<void> {
    try {
      await TaskRepository.getInstance().setCompleted(item.id, false);
      await this.afterChange();
    } catch (err) {
      this.toast('恢复失败：' + (err as Error).message);
    }
  }

  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 2000 });
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'toast failed: %{public}s', (err as Error).message);
    }
  }

  private tasksOf(quadrant: number): TaskItem[] {
    const result: TaskItem[] = [];
    for (let i = 0; i < this.tasks.length; i++) {
      if (this.tasks[i].quadrant === quadrant) {
        result.push(this.tasks[i]);
      }
    }
    return result;
  }

  /* ==================== 时间轴主屏 ==================== */

  /** 距今天的天数：负数=逾期，0=今天，正数=未来；未排期返回超大值排末尾 */
  private dueDays(dueAt: number): number {
    if (dueAt <= 0) {
      return 9999;
    }
    return Math.round((DateUtil.startOfDay(dueAt) - DateUtil.todayStart()) / DateUtil.DAY_MS);
  }

  /** 中文大写月份：壹月~拾贰月；未排期返回空串 */
  private monthCN(dueAt: number): string {
    if (dueAt <= 0) {
      return '';
    }
    const m: number = new Date(dueAt).getMonth() + 1;
    if (m < 1 || m > 12) {
      return '';
    }
    const CN: string[] = ['壹', '贰', '叁', '肆', '伍', '陆', '柒', '捌', '玖', '拾', '拾壹', '拾贰'];
    return CN[m - 1] + '月';
  }

  /**
   * 时间轴刻度基准宽度：取第一行月份宽度（14vp 字号，2字=28vp、3字=42vp）。
   * 首行月份左对齐铺满此宽度，其余月份、日期与竖线均以此宽度的中线居中。
   */
  private tickInnerWidth(): number {
    const tasks: TaskItem[] = this.timelineTasks();
    if (tasks.length === 0) {
      return 42;
    }
    return Math.max(this.monthCN(tasks[0].dueAt).length * 14, 28);
  }

  /** 是否为时间轴首行：仅首行月份左对齐，其余行月份跟随中线居中 */
  private isFirstTick(item: TaskItem): boolean {
    const tasks: TaskItem[] = this.timelineTasks();
    return tasks.length > 0 && tasks[0].id === item.id;
  }

  /**
   * 非首行月份文字框固定 42vp（14vp 字号下最长「拾壹月/拾贰月」），
   * 再按首行月份的中线做水平偏移，避免两字首行时三字月份被挤换行。
   */
  private tickMonthOffset(): number {
    return this.tickInnerWidth() / 2 - 21;
  }

  /** 胶囊长度（vp）：越迫近越长，未排期最短。与原型 DUE_LEN 同序。 */
  private capsuleLen(dueAt: number): number {
    const d: number = this.dueDays(dueAt);
    // 刻度列 28→44vp 容纳中文大写月份，胶囊梯度仅收紧 8vp：
    // 最大「刻度 44 + 胶囊 282」= 326vp < 内容区 328vp。
    // 最短档 182vp 仍留标题列约 88vp，不会压成竖排。
    if (d < 0) {
      return 282;
    }
    if (d === 0) {
      return 256;
    }
    if (d === 1) {
      return 230;
    }
    if (d <= 3) {
      return 204;
    }
    return 182;
  }

  /** 本周一 00:00（周一为第一天） */
  private weekMonday(): number {
    const now: Date = new Date();
    const dow: number = now.getDay(); // 0=周日
    const back: number = dow === 0 ? 6 : dow - 1;
    return DateUtil.dayOffset(-back);
  }

  /** 本周第 i 天（0=周一）的 00:00 时间戳 */
  private weekDay(i: number): number {
    return this.weekMonday() + i * DateUtil.DAY_MS;
  }

  /** 本周某天的任务数（含待办与已完成，按 dueAt 落在当天统计） */
  private weekDayCount(dayStart: number): number {
    let n: number = 0;
    for (let i = 0; i < this.allTasks.length; i++) {
      const t: TaskItem = this.allTasks[i];
      if (t.dueAt > 0 && DateUtil.startOfDay(t.dueAt) === dayStart) {
        n++;
      }
    }
    return n;
  }

  /** 本周任务列表：含待办与已完成，dueAt 落在本周内、按象限筛选后按截止日排序 */
  private weekTasks(): TaskItem[] {
    const result: TaskItem[] = [];
    const start: number = this.weekMonday();
    const end: number = start + 7 * DateUtil.DAY_MS;
    for (let i = 0; i < this.allTasks.length; i++) {
      const t: TaskItem = this.allTasks[i];
      if (t.dueAt <= 0 || t.dueAt < start || t.dueAt >= end) {
        continue;
      }
      if (this.timelineFilter !== 0 && t.quadrant !== this.timelineFilter) {
        continue;
      }
      result.push(t);
    }
    result.sort((a: TaskItem, b: TaskItem) => a.dueAt - b.dueAt);
    return result;
  }

  /** 本周待办总数（用于柱状图峰值归一） */
  private weekTotal(): number {
    let n: number = 0;
    for (let i = 0; i < 7; i++) {
      n += this.weekDayCount(this.weekDay(i));
    }
    return n;
  }

  /** 时间轴数据：未完成任务，先按象限筛选，再按截止日由近到远排序 */
  private timelineTasks(): TaskItem[] {
    const result: TaskItem[] = [];
    for (let i = 0; i < this.tasks.length; i++) {
      const item: TaskItem = this.tasks[i];
      if (item.completed) {
        continue;
      }
      if (this.timelineFilter !== 0 && item.quadrant !== this.timelineFilter) {
        continue;
      }
      result.push(item);
    }
    result.sort((a: TaskItem, b: TaskItem) => {
      const da: number = this.dueDays(a.dueAt);
      const db: number = this.dueDays(b.dueAt);
      if (da !== db) {
        return da - db;
      }
      return b.updatedAt - a.updatedAt;
    });
    return result;
  }

  /**
   * 逐帧重算时间线胶囊透明度：淡出区间严格落在底部导航栏那一段。
   * 胶囊中心进入「导航栏顶部」时 opacity=1，继续下滑到「视口底部（导航栏下方）」时 opacity=0，
   * 区间内线性插值，形成完整 0~100% 连续淡出。与背景/壁纸无关。
   */
  private recalcCapsuleFade(): void {
    const rowH: number = 80;                 // ListItem 行高（由 TimelineTick 高度 80 决定）
    const navZone: number = 74;              // 底部导航栏占用高度：56 高 + 6 margin + 安全区余量
    const listH: number = this.timelineListH;
    if (listH <= 0) {
      return;                               // 视口高度尚未就绪，保持默认不透明
    }
    const tasks: TaskItem[] = this.timelineTasks();
    const next = new Map<number, number>();
    const fadeStart: number = listH - navZone;   // 导航栏顶部：开始淡出
    for (let i = 0; i < tasks.length; i++) {
      const centerY: number = i * rowH + rowH / 2 - this.timelineScrollY;
      let alpha: number = 1;
      if (centerY > fadeStart) {
        alpha = (listH - centerY) / navZone;      // 到视口底恰好为 0，中间线性
      }
      if (alpha < 0) {
        alpha = 0;
      }
      if (alpha > 1) {
        alpha = 1;
      }
      next.set(tasks[i].id, alpha);
    }
    this.capsuleFade = next;
  }

  /** B 方案编辑屏象限按钮标签：Q1 / Q2 / Q3 / Q4 */
  private quadrantTag(quadrant: number): string {
    return 'Q' + quadrant;
  }

  /** B 方案截止日「周五」：取本周五（含今天为周五时即今天） */
  private fridayDue(): number {
    const day: number = new Date().getDay();
    const delta: number = (5 - day + 7) % 7;
    return DateUtil.dayOffset(delta);
  }

  /** 四象限色点资源 */
  private quadrantDot(quadrant: number): Resource {
    if (quadrant === 1) {
      return $r('app.color.q1_dot');
    }
    if (quadrant === 2) {
      return $r('app.color.q2_dot');
    }
    if (quadrant === 3) {
      return $r('app.color.q3_dot');
    }
    return $r('app.color.q4_dot');
  }

  /** 通用玻璃底色：取任意色值的 RGB + 固定 20% 不透明度，配合 BlurStyle.Thin 形成毛玻璃。 */
  private tintedGlass(color: Resource, alphaOverride: number = -1): string {
    let argb: number = 0xFF8A8D93;
    if (this.ctx !== undefined) {
      try {
        argb = this.ctx.resourceManager.getColorSync(color);
      } catch (err) {
        argb = 0xFF8A8D93;
      }
    }
    const r: number = (argb >> 16) & 0xFF;
    const g: number = (argb >> 8) & 0xFF;
    const b: number = argb & 0xFF;
    let alpha: number = alphaOverride >= 0 ? alphaOverride : GLASS_ALPHA;
    if (alpha < 10) {
      alpha = 10;
    }
    if (alpha > 90) {
      alpha = 90;
    }
    const aHex: string = this.hex2(Math.round(alpha * 255 / 100));
    return `#${aHex}${this.hex2(r)}${this.hex2(g)}${this.hex2(b)}`;
  }

  /** 四象限玻璃底色：象限实色 + 统一透明度 */
  private quadrantGlass(quadrant: number, alphaOverride: number = -1): string {
    return this.tintedGlass(this.quadrantDot(quadrant), alphaOverride);
  }

  /** 时间线完成按钮底色：取象限实色并加深约 25%，保持同色系但比胶囊更沉稳 */
  private quadrantDeep(quadrant: number): string {
    let argb: number = 0xFF8A8D93;
    if (this.ctx !== undefined) {
      try {
        argb = this.ctx.resourceManager.getColorSync(this.quadrantDot(quadrant));
      } catch (err) {
        argb = 0xFF8A8D93;
      }
    }
    const factor: number = 0.75;
    const r: number = Math.round(((argb >> 16) & 0xFF) * factor);
    const g: number = Math.round(((argb >> 8) & 0xFF) * factor);
    const b: number = Math.round((argb & 0xFF) * factor);
    return `#FF${this.hex2(r)}${this.hex2(g)}${this.hex2(b)}`;
  }

  /** 强调色 / 危险色按钮的同款玻璃底色 */
  private accentGlass(): string {
    return this.tintedGlass($r('app.color.accent'));
  }

  /** 当前是否浅色外观：自定义背景图按亮度判断，否则按用户设置/系统设置 */
  private isLightAppearance(): boolean {
    if (this.settings.bgCustomPath.length > 0) {
      return !this.bgImageDark;
    }
    if (this.settings.colorMode === MODE_LIGHT) {
      return true;
    }
    if (this.settings.colorMode === MODE_DARK) {
      return false;
    }
    let mode: number = this.appearanceColorMode;
    if (mode === ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET && this.ctx !== undefined &&
      this.ctx.config.colorMode !== undefined) {
      mode = this.ctx.config.colorMode;
    }
    return mode !== ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
  }

  /** 选中态底色：浅色外观用深灰实色；深色外观保持原有强调色玻璃 */
  private accentSelectedGlass(): string {
    if (this.isLightAppearance()) {
      return '#FF4A4A4A';
    }
    return this.tintedGlass($r('app.color.accent'), 45);
  }

  private quadrantSelectedGlass(quadrant: number): string {
    if (this.isLightAppearance()) {
      return '#FF4A4A4A';
    }
    return this.tintedGlass(this.quadrantDot(quadrant), 45);
  }

  /** 选中态前景：浅色外观深灰底配白字；深色外观保持原有前景 */
  private selectedTextColor(): Resource {
    return this.isLightAppearance() ? $r('app.color.on_accent') : $r('app.color.fg');
  }

  /** 非选中选项底色：浅色外观无颜色；深色外观沿用玻璃 */
  private idleChipBg(): string {
    return this.isLightAppearance() ? '#00000000' : '#33FFFFFF';
  }

  /** 系统键盘外观：读响应式状态 sysLight，确保系统深浅色切换时弹层即时重绘。
   *  sysLight 由 syncSystemLight() 从 uiAppearance.getDarkMode()（系统配置，不受应用
   *  setColorMode 影响）写入，并在弹层显示期间轮询刷新——因为应用 setColorMode 后无法
   *  订阅系统色变化，getDarkMode() 又是非响应式主动读取，必须用 @State 驱动重绘。 */
  private keyboardIsLight(): boolean {
    return this.sysLight;
  }

  /** 读取系统真实深浅色写入 sysLight；读取失败时回退到 systemColorMode / 应用 config。
   *  仅在值变化时赋值，避免无谓重绘。 */
  private syncSystemLight(): void {
    let light: boolean = true;
    try {
      light = uiAppearance.getDarkMode() === uiAppearance.DarkMode.ALWAYS_LIGHT;
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'getDarkMode failed: %{public}s', (err as Error).message);
      let mode: number = this.systemColorMode;
      if (mode === ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET && this.ctx !== undefined &&
        this.ctx.config.colorMode !== undefined) {
        mode = this.ctx.config.colorMode;
      }
      light = mode !== ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    }
    if (this.sysLight !== light) {
      this.sysLight = light;
    }
  }

  /** 弹层显隐回调：出现时立即同步一次系统色并启动轮询，全部收起时停止轮询省电。
   *  轮询是「在弹层内切换系统深浅色也能即时刷新」的关键：应用锁定 colorMode 后收不到系统变化通知。 */
  private onOverlayVisibleChange(): void {
    if (this.showDock || this.showDatePicker || this.showVoicePanel) {
      this.syncSystemLight();
      if (this.sysLightTimer === -1) {
        this.sysLightTimer = setInterval(() => {
          this.syncSystemLight();
        }, 250);
      }
    } else if (this.sysLightTimer !== -1) {
      clearInterval(this.sysLightTimer);
      this.sysLightTimer = -1;
    }
    // AI 胶囊跑马灯：仅在语音面板显示时翻转，关闭即停
    if (this.showVoicePanel && this.marqueeTimer === -1) {
      this.marqueeTimer = setInterval(() => {
        this.marqueeOn = !this.marqueeOn;
      }, 900);
    } else if (!this.showVoicePanel && this.marqueeTimer !== -1) {
      clearInterval(this.marqueeTimer);
      this.marqueeTimer = -1;
      this.marqueeOn = false;
    }
  }

  /** 整理台阶段变化：识别中/整理中才跑马灯，整理完成即停灯效 */
  private onVoicePhaseChange(): void {
    if (this.voicePhase === 2 && this.marqueeTimer !== -1) {
      clearInterval(this.marqueeTimer);
      this.marqueeTimer = -1;
      this.marqueeOn = false;
    }
  }

  /** 外观模式实际生效档位：默认跟随系统时按系统深浅色映射到浅色/深色按钮 */
  private effectiveColorMode(): number {
    if (this.settings.colorMode !== MODE_SYSTEM) {
      return this.settings.colorMode;
    }
    return this.keyboardIsLight() ? MODE_LIGHT : MODE_DARK;
  }

  /** 新建待办弹层面板：与键盘底板同色（实测浅#E3E4E6/深#242424），实色无模糊 */
  private keyboardPanelColor(): string {
    return this.keyboardIsLight() ? '#FFE3E4E6' : '#FF242424';
  }

  /** 输入框/键帽底色：与键盘按键同色（实测浅#FFFFFF/深#666666） */
  private keyboardInputColor(): string {
    return this.keyboardIsLight() ? '#FFFFFFFF' : '#FF666666';
  }

  private keyboardTextColor(): string {
    return this.keyboardIsLight() ? '#FF1A1A1C' : '#FFECECEC';
  }

  private keyboardHintColor(): string {
    return this.keyboardIsLight() ? '#FF8A8A90' : '#FF9A9AA0';
  }

  /** 未选按钮与键盘键帽同色（实测浅#FFFFFF/深#666666）；选中态单独处理 */
  private keyboardIdleColor(): string {
    return this.keyboardIsLight() ? '#FFFFFFFF' : '#FF666666';
  }

  private keyboardSelectedColor(): string {
    return this.keyboardIsLight() ? '#FF4A4A4A' : '#FF3D9BFF';
  }

  private dangerGlass(): string {
    return this.tintedGlass($r('app.color.danger'));
  }

  /** 字节转两位十六进制，用于拼 #AARRGGBB */
  private hex2(value: number): string {
    const h: string = Math.floor(value).toString(16);
    return h.length === 1 ? '0' + h : h;
  }

  /** 四象限短名（底部归类键用，避免长名在窄键中折行） */
  private quadrantShort(quadrant: number): string {
    if (quadrant === 1) {
      return '重要紧急';
    }
    if (quadrant === 2) {
      return '重要不急';
    }
    if (quadrant === 3) {
      return '次要紧急';
    }
    return '次要不急';
  }

  /** 象限强调色：Q1 红 / Q2 蓝 / Q3 橙 / Q4 灰，用于整理台字段着色 */
  private quadrantColor(quadrant: number): Resource {
    if (quadrant === 1) {
      return $r('app.color.q1_dot');
    }
    if (quadrant === 2) {
      return $r('app.color.q2_dot');
    }
    if (quadrant === 3) {
      return $r('app.color.q3_dot');
    }
    return $r('app.color.q4_dot');
  }

  /**
   * C 式输入行：有字点象限键即归入该象限；无字点键只看该象限（再点取消）。
   * 回车走 addTask 到当前筛选象限，未筛选时默认 Q2。
   */
  private async addToQuadrant(quadrant: number): Promise<boolean> {
    this.dockQuadrant = quadrant;
    this.smartTargetQuad = 0;
    const title: string = this.timelineInput.trim();
    if (title.length > 0) {
      try {
        const repo: TaskRepository = TaskRepository.getInstance();
        if (this.dockEditId > 0) {
          await repo.updateFields(this.dockEditId, title, quadrant, this.dockDue, this.dockEditImportant);
          this.toast('已保存修改');
        } else {
          await repo.insert(title, quadrant, this.dockDue, this.dockEditImportant);
          this.toast('已归入「' + this.quadrantShort(quadrant) + '」');
        }
        this.timelineInput = '';
        this.dockDue = 0;
        this.dockEditImportant = false;
        await this.afterChange();
        return true;
      } catch (err) {
        this.toast((this.dockEditId > 0 ? '保存失败：' : '添加失败：') + (err as Error).message);
        return false;
      }
    }
    this.timelineFilter = this.timelineFilter === quadrant ? 0 : quadrant;
    this.dockQuadrant = this.timelineFilter;
    this.toast(this.timelineFilter === 0 ? '显示全部象限' : '只看「' + this.quadrantShort(quadrant) + '」');
    return false;
  }

  /** 回车提交：修改态沿用原象限；新建态优先用智能落点，其次当前筛选象限，最后默认 Q2 */
  private async commitTimelineInput(): Promise<void> {
    let target: number = this.dockQuadrant;
    if (this.dockEditId === 0) {
      if (this.smartTargetQuad > 0) {
        target = this.smartTargetQuad;
      } else {
        target = this.timelineFilter !== 0 ? this.timelineFilter : 2;
      }
    }
    const ok: boolean = await this.addToQuadrant(target);
    if (ok) {
      this.closeDock();
    }
  }

  /** 收起输入行：清空草稿与编辑态、失焦收键盘 */
  private closeDock(): void {
    this.showDock = false;
    this.timelineInput = '';
    this.dockDue = 0;
    this.dockQuadrant = 0;
    this.dockEditId = 0;
    this.dockEditImportant = false;
    this.smartTargetQuad = 0;
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'clearFocus failed: %{public}s', (err as Error).message);
    }
  }

  /** 长按「+」：浮出普通文字输入行 */
  private openDock(): void {
    hilog.info(DOMAIN, TAG, 'PLTR openDock ENTER');
    this.dockEditId = 0;
    this.dockEditImportant = false;
    this.timelineInput = '';
    this.dockDue = 0;
    this.dockQuadrant = 0;
    this.smartTargetQuad = 0;
    this.navTab = 0;
    this.showDock = true;
    setTimeout(() => {
      try {
        this.getUIContext().getFocusController().requestFocus('dockTitleInput');
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'requestFocus failed: %{public}s', (err as Error).message);
      }
    }, 60);
  }

  /** 短按「+」：打开半屏语音识别面板并开始识别 */
  private async openVoicePanel(): Promise<void> {
    hilog.info(DOMAIN, TAG, 'PLTR openVoicePanel ENTER');
    this.navTab = 0;
    this.showDock = false;
    this.voiceText = '';
    this.voiceRaw = '';
    this.voicePhase = 0;
    this.voiceOrganizing = false;
    this.voiceTargetQuad = 0;
    this.voiceDue = 0;
    this.voiceImportant = false;
    this.voiceHint = '';
    this.voiceState = AsrState.IDLE;
    this.asr.setCallbacks(this.asrCallbacks);
    this.showVoicePanel = true;
    await this.startVoice();
  }

  /** 申请麦克风权限并启动端侧识别 */
  private async startVoice(): Promise<void> {
    this.voiceHint = '';
    const ctx: common.Context | undefined = this.getUIContext().getHostContext();
    if (ctx === undefined) {
      this.voiceState = AsrState.ERROR;
      this.voiceHint = '无法获取应用上下文，请稍后重试';
      return;
    }
    const ok: boolean = await this.asr.start(ctx);
    hilog.info(DOMAIN, TAG, 'PLTR startVoice result=%{public}d', ok ? 1 : 0);
    if (ok) {
      this.voiceState = AsrState.LISTENING;
      this.voiceText = '';
    }
  }

  /** 语音引擎事件回调：实时文字 / 失败（说完走 onAsrComplete） */
  private onAsrState(state: AsrState, text: string): void {
    if (state === AsrState.LISTENING) {
      this.voiceState = AsrState.LISTENING;
      // 实时上屏的是「识别原话」，整理后的干净标题要等 AI 整理阶段才落位
      this.voiceRaw = text;
    } else if (state === AsrState.ERROR) {
      this.voiceState = AsrState.ERROR;
      this.voiceHint = '识别不可用：请确认已允许麦克风权限，并在真机上使用';
    }
  }

  /**
   * 说完（引擎自动判停或手动完成）：进入 AI 自动整理三态流水线。
   * 阶段1 落「标题 + 象限」，阶段2 再落「日期 + 重要」，字段逐行落位，全程无需再点按钮。
   */
  private async onAsrComplete(finalText: string): Promise<void> {
    const raw: string = finalText.trim();
    if (raw.length === 0) {
      this.voiceState = AsrState.IDLE;
      this.voiceHint = '没听清，请再试一次';
      return;
    }
    this.voiceRaw = raw;
    this.voiceState = AsrState.LISTENING;
    this.voicePhase = 1;
    this.voiceOrganizing = true;
    let parsed: ParsedTask;
    try {
      parsed = await SmartAddService.parse(raw);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'voice parse failed: %{public}s', (err as Error).message);
      parsed = new ParsedTask();
      parsed.title = raw;
    }
    // 阶段1：标题与象限先落位，让用户先看到 AI 的核心判断
    this.voiceText = parsed.title;
    this.voiceTargetQuad = parsed.quadrant;
    // 短暂停顿后进入阶段2：日期、重要标记补齐，四行落齐
    await new Promise<void>((resolve: () => void): void => {
      setTimeout(resolve, 620);
    });
    this.voiceDue = parsed.dueAt;
    this.voiceImportant = parsed.important;
    this.voiceOrganizing = false;
    this.voicePhase = 2;
    this.voiceState = AsrState.DONE;
  }

  /** 手动兜底：点「完成识别」时主动收尾，最终仍走 onAsrComplete 同一条整理流水线 */
  private finishVoice(): void {
    this.asr.finish(this.voiceRaw);
  }

  /** 重说一次：清空结果并重新识别 */
  private async retryVoice(): Promise<void> {
    this.voiceText = '';
    this.voiceRaw = '';
    this.voicePhase = 0;
    this.voiceOrganizing = false;
    this.voiceTargetQuad = 0;
    this.voiceDue = 0;
    this.voiceImportant = false;
    this.voiceHint = '';
    this.voiceState = AsrState.IDLE;
    await this.startVoice();
  }

  /** 关闭语音面板并释放引擎 */
  private closeVoicePanel(): void {
    this.asr.cancel();
    this.showVoicePanel = false;
    this.voiceText = '';
    this.voiceRaw = '';
    this.voicePhase = 0;
    this.voiceOrganizing = false;
    this.voiceTargetQuad = 0;
    this.voiceDue = 0;
    this.voiceImportant = false;
    this.voiceState = AsrState.IDLE;
    this.voiceHint = '';
  }

  /** 确认创建：把识别并解析后的内容写入待办库 */
  private async confirmVoice(): Promise<void> {
    const title: string = this.voiceText.trim();
    if (title.length === 0) {
      this.voiceHint = '还没有识别到内容';
      return;
    }
    const target: number = this.voiceTargetQuad > 0 ? this.voiceTargetQuad : 2;
    try {
      const repo: TaskRepository = TaskRepository.getInstance();
      await repo.insert(title, target, this.voiceDue, this.voiceImportant);
      await this.afterChange();
      this.toast('已创建：' + this.quadrantShort(target));
      this.closeVoicePanel();
    } catch (err) {
      this.voiceHint = '创建失败：' + (err as Error).message;
    }
  }

  private inputOf(quadrant: number): string {
    if (quadrant === 1) {
      return this.inputQ1;
    }
    if (quadrant === 2) {
      return this.inputQ2;
    }
    if (quadrant === 3) {
      return this.inputQ3;
    }
    return this.inputQ4;
  }

  private setInput(quadrant: number, value: string): void {
    if (quadrant === 1) {
      this.inputQ1 = value;
    } else if (quadrant === 2) {
      this.inputQ2 = value;
    } else if (quadrant === 3) {
      this.inputQ3 = value;
    } else {
      this.inputQ4 = value;
    }
  }

  private quadBg(quadrant: number): Resource {
    if (quadrant === 1) {
      return $r('app.color.q1_bg');
    }
    if (quadrant === 2) {
      return $r('app.color.q2_bg');
    }
    if (quadrant === 3) {
      return $r('app.color.q3_bg');
    }
    return $r('app.color.q4_bg');
  }

  private quadrantName(quadrant: number): string {
    for (let i = 0; i < QUADRANTS.length; i++) {
      if (QUADRANTS[i].key === quadrant) {
        return QUADRANTS[i].name;
      }
    }
    return '';
  }

  /** 每日一言：与桌面卡片共用同一名言库，按当天日期轮换 */
  private quoteLine(): string {
    const q: QuoteItem = dailyQuote();
    return `${q.text} —— ${q.author}`;
  }

  /** Hero 头部日期行：月日 + 星期，使用系统日期对象格式化而非硬编码 */
  private heroDateLine(): string {
    const now: Date = new Date();
    const week: string[] = ['星期日', '星期一', '星期二', '星期三', '星期四', '星期五', '星期六'];
    return `${now.getMonth() + 1}月${now.getDate()}日 · ${week[now.getDay()]}`;
  }

  /* ==================== 设置 ==================== */

  private applyColorMode(mode: number): void {
    if (this.ctx === undefined) {
      return;
    }
    let target: ConfigurationConstant.ColorMode = ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
    if (mode === MODE_DARK) {
      target = ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    } else if (mode === MODE_LIGHT) {
      target = ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
    }
    try {
      this.ctx.getApplicationContext().setColorMode(target);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'setColorMode failed: %{public}s', (err as Error).message);
    }
  }

  /** 实际生效的外观：自定义背景图按亮度自动切换（暗图浅字、亮图黑字），否则用用户设置 */
  private applyEffectiveColorMode(): void {
    if (this.settings.bgCustomPath.length > 0) {
      this.applyColorMode(this.bgImageDark ? MODE_DARK : MODE_LIGHT);
      return;
    }
    this.applyColorMode(this.settings.colorMode);
  }

  private async saveSettings(next: AppSettings, appearanceChanged: boolean): Promise<void> {
    const previous: AppSettings = this.settings;
    this.settings = next;
    try {
      await SettingsStore.save(next);
    } catch (err) {
      this.toast('保存设置失败：' + (err as Error).message);
      return;
    }
    if (appearanceChanged) {
      this.applyEffectiveColorMode();
    }
    if (previous.sortMode !== next.sortMode) {
      await this.reload();
    }
    await WidgetBridge.refreshAll(this.ctx);
  }

  private changeSortMode(key: number): void {
    const next: AppSettings = this.settings.copy();
    next.sortMode = key;
    this.saveSettings(next, false);
  }

  private changeColorMode(key: number): void {
    const next: AppSettings = this.settings.copy();
    next.colorMode = key;
    this.saveSettings(next, true);
  }

  /** 自定义背景图解码结果：Image 直接渲染 PixelMap，规避沙盒绝对路径加载失败 */
  @State bgPixelMap: image.PixelMap | undefined = undefined;
  /** 背景图片偏高亮还是偏暗：暗图下自动切深色资源，让文字变浅 */
  @State bgImageDark: boolean = false;

  /** 页面背景纯色令牌（明暗双模式各自映射），不受背景图片影响 */
  private pageBgSolid(): Resource {
    if (this.settings.bgMode === 1) {
      return $r('app.color.bg_warm');
    }
    if (this.settings.bgMode === 2) {
      return $r('app.color.bg_cool');
    }
    if (this.settings.bgMode === 3) {
      return $r('app.color.bg_mint');
    }
    return $r('app.color.bg');
  }

  /** 页面背景色：选了背景图片时透明，让根容器上的图片透出；否则用默认背景色 */
  private pageBgColor(): Resource {
    if (this.settings.bgCustomPath.length > 0 || this.settings.bgImage > 0) {
      return $r('app.color.transparent');
    }
    return this.pageBgSolid();
  }

  private changeBgMode(key: number): void {
    const next: AppSettings = this.settings.copy();
    next.bgMode = key;
    this.saveSettings(next, false);
  }

  /**
   * 背景图片：用户自选图片优先，其次内置底纹，最后透明占位。
   * 自定义图片是应用沙盒内的绝对路径，重启后仍可读取。
   */
  /** 抽样背景图平均亮度：暗图（含透明像素按 alpha 加权）返回 true */
  private async detectBgImageDark(source: image.ImageSource): Promise<boolean> {
    try {
      const opts: image.DecodingOptions = {
        desiredSize: { width: 16, height: 16 },
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      };
      const sample: image.PixelMap = await source.createPixelMap(opts);
      const info: image.ImageInfo = await sample.getImageInfo();
      const width: number = info.size.width;
      const height: number = info.size.height;
      if (width <= 0 || height <= 0) {
        await sample.release();
        return false;
      }
      const buffer: ArrayBuffer = new ArrayBuffer(width * height * 4);
      await sample.readPixelsToBuffer(buffer);
      const bytes: Uint8Array = new Uint8Array(buffer);
      let weighted: number = 0;
      let alphaSum: number = 0;
      for (let i: number = 0; i < bytes.length; i += 4) {
        const alpha: number = bytes[i + 3] / 255;
        const lum: number = 0.2126 * bytes[i] + 0.7152 * bytes[i + 1] + 0.0722 * bytes[i + 2];
        weighted += lum * alpha;
        alphaSum += alpha;
      }
      await sample.release();
      if (alphaSum <= 0) {
        return false;
      }
      return (weighted / alphaSum) < 105;
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'detectBgImageDark failed: %{public}s', (err as Error).message);
      return false;
    }
  }

  /** 从沙盒路径解码自定义背景为 PixelMap；失败时退回内置底纹或纯色 */
  private async loadCustomBg(): Promise<void> {
    this.bgPixelMap = undefined;
    this.bgImageDark = false;
    const path: string = this.settings.bgCustomPath;
    if (path.length === 0 || !fs.accessSync(path)) {
      this.applyEffectiveColorMode();
      return;
    }
    let file: fs.File | undefined = undefined;
    try {
      file = fs.openSync(path, fs.OpenMode.READ_ONLY);
      const source: image.ImageSource = image.createImageSource(file.fd);
      this.bgPixelMap = await source.createPixelMap();
      this.bgImageDark = await this.detectBgImageDark(source);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'loadCustomBg failed: %{public}s', (err as Error).message);
    } finally {
      if (file !== undefined) {
        fs.closeSync(file.fd);
      }
      this.applyEffectiveColorMode();
    }
  }

  private hasPageBgImage(): boolean {
    return this.settings.bgCustomPath.length > 0 || this.settings.bgImage > 0;
  }

  private pageBgImage(): ResourceStr {
    if (this.settings.bgCustomPath.length > 0) {
      return this.settings.bgCustomPath;
    }
    if (this.settings.bgImage === BGI_WAVE) {
      return $r('app.media.bg_wave');
    }
    if (this.settings.bgImage === BGI_DIAGONAL) {
      return $r('app.media.bg_diagonal');
    }
    if (this.settings.bgImage === BGI_GRID) {
      return $r('app.media.bg_grid');
    }
    return $r('app.media.bg_none');
  }

  private changeBgImage(key: number): void {
    const next: AppSettings = this.settings.copy();
    next.bgImage = key;
    next.bgCustomPath = '';
    this.bgPixelMap = undefined;
    this.bgImageDark = false;
    this.saveSettings(next, false);
    this.applyEffectiveColorMode();
  }

  /** 主选项「系统内置底纹」：回到内置底纹（保留上次选中的底纹） */
  private useBuiltinBg(): void {
    const next: AppSettings = this.settings.copy();
    next.bgCustomPath = '';
    next.bgImage = next.bgImage > 0 ? next.bgImage : BG_IMAGE_OPTIONS[1].key;
    this.bgPixelMap = undefined;
    this.bgImageDark = false;
    this.saveSettings(next, true);
  }

  /** 主选项「跟随系统自动调整」开关：开启回到跟随系统，关闭保持当前外观并固定 */
  private toggleFollowSystem(isOn: boolean): void {
    const next: AppSettings = this.settings.copy();
    next.colorMode = isOn ? MODE_SYSTEM : this.effectiveColorMode();
    this.saveSettings(next, true);
  }

  /** 从系统相册选择一张图片作为页面背景：按官方示例用 fd 读取并复制到应用沙盒 */
  private async pickBgImage(): Promise<void> {
    if (this.ctx === undefined) {
      this.toast('页面尚未就绪，请稍后再试');
      return;
    }
    try {
      const options: photoAccessHelper.PhotoSelectOptions = new photoAccessHelper.PhotoSelectOptions();
      options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      options.maxSelectNumber = 1;
      const photoPicker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
      const result: photoAccessHelper.PhotoSelectResult = await photoPicker.select(options);
      if (result.photoUris.length === 0) {
        return;
      }
      const uri: string = result.photoUris[0];
      const srcFile = fs.openSync(uri, fs.OpenMode.READ_ONLY);
      let destFile: fs.File | undefined = undefined;
      try {
        const size: number = fs.statSync(srcFile.fd).size;
        if (size === 0) {
          this.toast('图片内容为空，请重新选择');
          return;
        }
        if (size > 12 * 1024 * 1024) {
          this.toast('图片过大，请选择 12MB 以内的图片');
          return;
        }
        const dir: string = `${this.ctx.filesDir}/background`;
        if (!fs.accessSync(dir)) {
          fs.mkdirSync(dir, true);
        }
        // 相册 URI 常不带扩展名，统一用 .jpg 文件名；图片组件按内容解码，不受后缀影响。
        const target: string = `${dir}/custom.jpg`;
        destFile = fs.openSync(target,
          fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
        fs.copyFileSync(srcFile.fd, destFile.fd);
        if (fs.statSync(destFile.fd).size === 0) {
          throw new Error('图片写入后为空');
        }
        const next: AppSettings = this.settings.copy();
        next.bgCustomPath = target;
        await this.saveSettings(next, false);
        await this.loadCustomBg();
        this.toast(this.bgPixelMap === undefined ? '图片已保存，但解码失败' : '背景图片已更换');
      } finally {
        if (destFile !== undefined) {
          fs.closeSync(destFile.fd);
        }
        fs.closeSync(srcFile.fd);
      }
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'pickBgImage failed: %{public}s', (err as Error).message);
      this.toast('更换背景图片失败：' + (err as Error).message);
    }
  }

  /** 恢复背景图片为「无」，回到默认纯色背景 */
  private clearBgImage(): void {
    const next: AppSettings = this.settings.copy();
    next.bgCustomPath = '';
    next.bgImage = 0;
    this.bgPixelMap = undefined;
    this.bgImageDark = false;
    this.saveSettings(next, false);
    this.applyEffectiveColorMode();
  }

  private changeDefaultQuadrant(key: number): void {
    const next: AppSettings = this.settings.copy();
    next.defaultQuadrant = key;
    this.saveSettings(next, false);
  }

  private toggleHanded(on: boolean): void {
    this.handedEnabled = on;
    if (!on) {
      this.navLeft = false;
    }
    const next: AppSettings = this.settings.copy();
    next.handedEnabled = on;
    this.saveSettings(next, false);
  }

  /**
   * 截止日系统提醒开关：开启时先申请必要的通知权限，再按当前任务集发布提醒；
   * 关闭时撤销全部已发布提醒。权限被拒时回退开关并给出明确提示。
   */
  private async toggleReminder(on: boolean): Promise<void> {
    if (on) {
      const granted: boolean = await ReminderService.ensureNotification();
      if (!granted) {
        this.reminderEnabled = false;
        this.toast('需要通知权限才能提醒，请在系统设置中允许本应用的通知');
        return;
      }
      await ReminderService.setEnabled(true);
      await ReminderService.syncAll(this.allTasks);
      this.reminderEnabled = true;
      this.toast('截止提醒已开启');
    } else {
      await ReminderService.disableAll();
      this.reminderEnabled = false;
      this.toast('截止提醒已关闭');
    }
  }

  /** 元旦主题开关：开启即播放约 60 秒陆续飘雪，之后自动停止；彩灯持续闪烁 */
  private toggleNewYear(on: boolean): void {
    const next: AppSettings = this.settings.copy();
    next.newYearTheme = on;
    this.saveSettings(next, false);
    if (on) {
      this.startSnowfall();
    } else {
      this.stopSnowfall();
    }
    this.syncLightTimer(on);
    this.toast(on ? '元旦主题已开启' : '元旦主题已关闭');
  }

  /** 播放一场约 60 秒陆续飘雪：第 1500 帧自动停表并隐藏雪花 */
  private startSnowfall(): void {
    this.stopSnowfall();
    this.snowPhase = 0;
    this.snowVisible = true;
    this.snowTimer = setInterval(() => {
      const next: number = this.snowPhase + 1;
      if (next >= SNOW_CYCLE) {
        this.snowPhase = SNOW_CYCLE;
        this.snowVisible = false;
        this.stopSnowfall();
      } else {
        this.snowPhase = next;
      }
    }, SNOW_TICK_MS);
  }

  private stopSnowfall(): void {
    if (this.snowTimer !== -1) {
      clearInterval(this.snowTimer);
      this.snowTimer = -1;
    }
  }

  /** 彩灯闪烁独立计时：主题开启期间一直运行，与飘雪是否结束无关 */
  private syncLightTimer(on: boolean): void {
    if (on) {
      if (this.lightTimer === -1) {
        this.lightTimer = setInterval(() => {
          this.lightPhase = (this.lightPhase + 1) % 20;
        }, 160);
      }
    } else if (this.lightTimer !== -1) {
      clearInterval(this.lightTimer);
      this.lightTimer = -1;
    }
  }

  /** 打开设置页 */
  private openSettings(): void {
    this.settingsGroup = -1;
    this.showSettings = true;
    this.navTab = 3;
  }

  /** 关闭设置页：底部导航高亮回到今日 */
  private closeSettings(): void {
    this.showSettings = false;
    if (this.navTab === 3) {
      this.navTab = 0;
    }
  }

  /** 一级分类名（-1 时为「设置」） */
  private settingsGroupTitle(): string {
    if (this.settingsGroup === 0) {
      return '通用';
    }
    if (this.settingsGroup === 1) {
      return '偏好';
    }
    if (this.settingsGroup === 2) {
      return '同步';
    }
    if (this.settingsGroup === 3) {
      return '关于';
    }
    return '设置';
  }

  /** 同意首启协议与隐私说明：仅记录一次接受事实，后续启动不再弹出 */
  private acceptAgreement(): void {
    this.agreed = true;
    PrefStore.put(KEY_AGREE_ACCEPTED, true).catch(() => {
    });
  }

  /** 不同意：退出应用（数据仍保留在本机，下次启动会再次询问） */
  private declineAgreement(): void {
    if (this.ctx !== undefined) {
      this.ctx.terminateSelf().catch(() => {
      });
    }
  }

  private confirmClearAll(): void {
    this.getUIContext().showAlertDialog({
      title: '清空本账号',
      message: `将删除「${this.account.name}」下的全部任务（含未完成），不可恢复。`,
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '清空',
        fontColor: $r('app.color.danger'),
        action: () => {
          this.doClearAll();
        }
      }
    });
  }

  private async doClearAll(): Promise<void> {
    try {
      const repo: TaskRepository = TaskRepository.getInstance();
      await repo.clearAll();
      await this.afterChange();
      this.toast('已清空');
    } catch (err) {
      this.toast('清空失败：' + (err as Error).message);
    }
  }

  /* ==================== 操作 ==================== */

  private async addTask(quadrant: number, raw: string): Promise<void> {
    const title: string = raw.trim();
    if (title.length === 0) {
      return;
    }
    try {
      await TaskRepository.getInstance().insert(title, quadrant, 0, false);
      this.setInput(quadrant, '');
      await this.afterChange();
    } catch (err) {
      this.toast('添加失败：' + (err as Error).message);
    }
  }

  private async toggle(item: TaskItem): Promise<void> {
    try {
      await TaskRepository.getInstance().setCompleted(item.id, !item.completed);
      await this.afterChange();
    } catch (err) {
      this.toast('更新失败：' + (err as Error).message);
    }
  }

  /* ==================== 跨象限拖拽 ==================== */

  /** 拖拽载荷前缀：区分本应用任务与其他文本，避免误接收外部拖拽 */
  private static readonly DRAG_PREFIX: string = 'quadrant-todo:task#';

  /** onDragStart：把任务 id 写入 UDMF PlainText，供象限格 onDrop 读取 */
  private dragTaskStart(event: DragEvent, task: TaskItem): void {
    const text: unifiedDataChannel.PlainText = new unifiedDataChannel.PlainText();
    text.textContent = `${Index.DRAG_PREFIX}${task.id}`;
    const data: unifiedDataChannel.UnifiedData = new unifiedDataChannel.UnifiedData(text);
    try {
      event.setData(data);
      this.dragTaskId = task.id;
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'drag setData failed: %{public}s', (err as Error).message);
    }
  }

  /** onDrop：解析载荷，把任务移动到目标象限 */
  private async dropToQuadrant(event: DragEvent, quadrant: number): Promise<void> {
    this.dropTargetQuad = 0;
    let taskId: number = 0;
    try {
      const data: unifiedDataChannel.UnifiedData = event.getData();
      const records: unifiedDataChannel.UnifiedRecord[] = data.getRecords();
      if (records.length > 0) {
        const text: unifiedDataChannel.PlainText = records[0] as unifiedDataChannel.PlainText;
        const raw: string = text.textContent ?? '';
        if (raw.startsWith(Index.DRAG_PREFIX)) {
          taskId = Number.parseInt(raw.substring(Index.DRAG_PREFIX.length));
        }
      }
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'drop getData failed: %{public}s', (err as Error).message);
    }
    if (!Number.isInteger(taskId) || taskId <= 0) {
      this.dragTaskId = 0;
      return;
    }
    const task = await TaskRepository.getInstance().findById(taskId);
    this.dragTaskId = 0;
    if (task === undefined || task.quadrant === quadrant) {
      return;
    }
    try {
      await TaskRepository.getInstance().updateFields(
        task.id, task.title, quadrant, task.dueAt, task.important);
      await this.afterChange();
      this.toast(`已移至「${this.quadrantName(quadrant)}」`);
    } catch (err) {
      this.toast('移动失败：' + (err as Error).message);
    }
  }

  /** 打开日期选择弹窗：无排期时从今天开始滑，已有日期时从该日期开始。
   *  forDock=true 表示由底部新建输入行调用，结果写回 dockDue；否则写回全屏编辑页 draftDue。 */
  private openDatePicker(forDock: boolean = false): void {
    this.datePickerForDock = forDock;
    const base: number = forDock ? this.dockDue : this.draftDue;
    this.pickedDate = base > 0 ? new Date(base) : new Date();
    this.showDatePicker = true;
  }

  /** 从时间线胶囊打开输入行编辑态：与新建共用同一套键盘上方界面 */
  private openDockEditor(item: TaskItem): void {
    this.dockEditId = item.id;
    this.dockEditImportant = item.important;
    this.timelineInput = item.title;
    this.dockDue = item.dueAt;
    this.dockQuadrant = item.quadrant;
    this.smartTargetQuad = 0;
    this.navTab = 0;
    this.showDock = true;
    setTimeout(() => {
      try {
        this.getUIContext().getFocusController().requestFocus('dockTitleInput');
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'requestFocus failed: %{public}s', (err as Error).message);
      }
    }, 60);
  }

  private openEditor(item?: TaskItem): void {
    if (item !== undefined) {
      this.editingId = item.id;
      this.draftTitle = item.title;
      this.draftQuadrant = item.quadrant;
      this.draftDue = item.dueAt;
      this.draftImportant = item.important;
      this.draftDone = item.completed;
      this.editingDone = item.completed;
      this.draftDate = new Date(item.dueAt > 0 ? item.dueAt : Date.now());
    } else {
      this.editingId = 0;
      this.draftTitle = '';
      this.draftQuadrant = this.settings.defaultQuadrant;
      this.draftDue = 0;
      this.draftImportant = false;
      this.draftDone = false;
      this.editingDone = false;
      this.draftDate = new Date();
    }
    this.showCalendar = false;
    this.showEditor = true;
  }

  private async saveDraft(): Promise<void> {
    const title: string = this.draftTitle.trim();
    if (title.length === 0) {
      this.toast('标题不能为空');
      return;
    }
    const id: number = this.editingId;
    const quadrant: number = this.draftQuadrant;
    const due: number = this.draftDue;
    const important: boolean = this.draftImportant;
    // 先收面板，手感上「点了就存」，写库在后面几毫秒完成
    this.showEditor = false;
    const repo: TaskRepository = TaskRepository.getInstance();
    try {
      if (id > 0) {
        await repo.updateFields(id, title, quadrant, due, important);
        if (this.draftDone !== this.editingDone) {
          await repo.setCompleted(id, this.draftDone);
        }
      } else {
        const newId: number = await repo.insert(title, quadrant, due, important);
        if (this.draftDone) {
          await repo.setCompleted(newId, true);
        }
      }
      await this.afterChange();
    } catch (err) {
      this.toast('保存失败：' + (err as Error).message);
    }
  }

  private confirmDelete(id: number, title: string): void {
    this.getUIContext().showAlertDialog({
      title: '删除任务',
      message: `确定删除「${title}」？删除后不可恢复。`,
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: $r('app.color.danger'),
        action: () => {
          this.doDelete(id);
        }
      }
    });
  }

  private async doDelete(id: number): Promise<void> {
    try {
      await TaskRepository.getInstance().remove(id);
      this.showEditor = false;
      await this.afterChange();
    } catch (err) {
      this.toast('删除失败：' + (err as Error).message);
    }
  }

  private confirmClearCompleted(): void {
    if (this.completedToday === 0) {
      this.toast('暂无可清理的已完成任务');
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '清理已完成',
      message: '将永久删除全部已完成任务，是否继续？',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '清理',
        fontColor: $r('app.color.danger'),
        action: () => {
          this.doClearCompleted();
        }
      }
    });
  }

  private async doClearCompleted(): Promise<void> {
    try {
      const repo: TaskRepository = TaskRepository.getInstance();
      await repo.clearCompleted();
      await this.afterChange();
      this.toast('已清理');
    } catch (err) {
      this.toast('清理失败：' + (err as Error).message);
    }
  }

  /** 截止日期快捷项：offsetDays < 0 代表「清除」 */
  private isDuePicked(offsetDays: number): boolean {
    if (offsetDays < 0) {
      return this.draftDue === 0;
    }
    if (this.draftDue <= 0) {
      return false;
    }
    return DateUtil.startOfDay(this.draftDue) === DateUtil.dayOffset(offsetDays);
  }

  /* ==================== 华为账号 ==================== */

  private refreshHuaweiState(): void {
    const profile: HuaweiIdProfile | undefined = HuaweiAuthService.stored();
    if (profile !== undefined) {
      this.hwOpenId = profile.openId;
      this.hwNickName = profile.nickName;
      this.hwAvatar = profile.avatarUri;
    } else {
      this.hwOpenId = '';
      this.hwNickName = '';
      this.hwAvatar = '';
    }
  }

  private async hwLogin(): Promise<void> {
    if (this.hwBusy) {
      return;
    }
    if (this.ctx === undefined) {
      this.hwError = '界面上下文未就绪，请稍后再试';
      return;
    }
    this.hwBusy = true;
    this.hwError = '';
    try {
      const profile: HuaweiIdProfile = await HuaweiAuthService.login(this.ctx);
      this.refreshHuaweiState();
      this.refreshBackupState();
      this.toast(profile.nickName.length > 0 ? `已登录：${profile.nickName}` : '华为账号已登录');
    } catch (err) {
      this.hwError = (err as Error).message;
      await this.showHwErrorDialog();
    } finally {
      this.hwBusy = false;
    }
  }

  /** 登录失败要能看懂原因：错误码 + 缺哪一步配置，而不是一闪而过的提示 */
  private async showHwErrorDialog(): Promise<void> {
    let extra: string = '';
    const configured: boolean = await HuaweiAuthService.clientIdConfigured();
    if (!configured) {
      extra = '\n\n另：module.json5 里的 client_id 还是空的。需要在 AppGallery Connect 创建应用、开通「账号服务」，' +
        '把 Client ID 填进 client_id 后重新打包安装。';
    }
    const code: number = HuaweiAuthService.lastCode;
    const codeText: string = code === 0 ? '' : `（错误码 ${code}）`;
    this.getUIContext().showAlertDialog({
      title: '华为账号登录失败',
      message: `${this.hwError}${codeText}${extra}`,
      autoCancel: true,
      confirm: {
        value: '知道了',
        action: () => {
        }
      }
    });
  }

  private async hwLogout(): Promise<void> {
    try {
      if (this.ctx !== undefined) {
        await HuaweiAuthService.logout(this.ctx);
      }
      this.refreshHuaweiState();
      this.refreshBackupState();
      this.hwError = '';
      this.toast('已退出华为账号');
    } catch (err) {
      this.toast((err as Error).message);
    }
  }

  /* ==================== 云备份 ==================== */

  private refreshBackupState(): void {
    this.lastBackupText = BackupService.lastBackupText();
  }

  private async runAutoBackup(): Promise<void> {
    if (this.ctx === undefined) {
      return;
    }
    await BackupService.autoBackup(this.ctx);
    this.refreshBackupState();
  }

  private async doBackupNow(): Promise<void> {
    if (this.backupBusy || this.ctx === undefined) {
      return;
    }
    this.backupBusy = true;
    try {
      const result: BackupResult = await BackupService.backup(this.ctx);
      this.refreshBackupState();
      this.toast(result.message);
    } finally {
      this.backupBusy = false;
    }
  }

  private async doRestore(): Promise<void> {
    if (this.backupBusy || this.ctx === undefined) {
      return;
    }
    this.backupBusy = true;
    try {
      const result: BackupResult = await BackupService.restore(this.ctx);
      if (result.ok) {
        await this.afterChange();
      }
      this.toast(result.message);
    } finally {
      this.backupBusy = false;
    }
  }

  /** 导出到本地文件：不依赖华为账号 */
  private async doExportFile(): Promise<void> {
    if (this.backupBusy || this.ctx === undefined) {
      return;
    }
    this.backupBusy = true;
    try {
      const result: BackupResult = await BackupService.exportToFile(this.ctx);
      this.toast(result.message);
    } finally {
      this.backupBusy = false;
    }
  }

  /** 从本地文件恢复 */
  private async doImportFile(): Promise<void> {
    if (this.backupBusy || this.ctx === undefined) {
      return;
    }
    this.backupBusy = true;
    try {
      const result: BackupResult = await BackupService.importFromFile(this.ctx);
      if (result.ok) {
        await this.afterChange();
      }
      this.toast(result.message);
    } finally {
      this.backupBusy = false;
    }
  }

  private async toggleAutoBackup(on: boolean): Promise<void> {
    this.autoBackup = on;
    try {
      await BackupService.setAutoEnabled(on);
    } catch (err) {
      this.toast('保存失败：' + (err as Error).message);
    }
  }

  /* ==================== 视图 ==================== */

  /**
   * v3 时间线页头：仅「时间线」标题 + 每日一言，统计胶囊已按要求移除。
   */
  @Builder
  Header() {
    Column() {
      Text('时间线')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.fg'))
        .width('100%')
        .padding({ left: 16, right: 16, top: 10, bottom: 4 })

      Text(this.quoteLine())
        .fontSize(11)
        .fontColor($r('app.color.muted'))
        .width('100%')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .padding({ left: 16, right: 16, bottom: 8 })
    }
    .width('100%')
    .flexShrink(0)
  }

  @Builder
  Board() {
    Column({ space: 0 }) {
      Column() {
        // 首张卡片（象限统计条）与元旦装饰同处一个 Stack：装饰先绘制 → 在卡片下层，被卡片盖住下半身
        Stack({ alignContent: Alignment.TopStart }) {
          if (this.settings.newYearTheme) {
            // 挂件贴在卡片上沿；先绘制 → 在卡片底层
            this.DecorTimeline()
          }
          Row({ space: 6 }) {
            ForEach(QUADRANTS, (meta: QuadrantMeta, index: number) => {
              this.QuadStatCell(meta)
            }, (meta: QuadrantMeta) => `quadstat-${meta.key}`)
          }
          .width('100%')
          .margin({ top: 8, bottom: 16 })
        }
        .width('100%')

        Column() {
          Text('时间线 · ' + (this.timelineFilter === 0
            ? '全部象限' : this.quadrantShort(this.timelineFilter)))
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.fg'))
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        // 上宽下窄，接近黄金比例（24:15≈1.6）
        .margin({ top: 24, bottom: 15 })

        if (this.timelineTasks().length === 0) {
          Column() {
            Text(this.timelineFilter === 0 ? '暂无待办' : '这个象限暂时没有待办')
              .fontSize(12)
              .fontColor($r('app.color.muted'))
              .textAlign(TextAlign.Center)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          // 按滚动位置逐帧计算每个胶囊透明度：淡出区间严格落在底部导航栏那一段，
          // 中心从导航栏顶部到视口底线性 1→0，连续无跳变。与背景/壁纸无关。
          List({ space: 0, scroller: this.timelineScroller }) {
            ForEach(this.timelineTasks(), (item: TaskItem) => {
              ListItem() {
                Row() {
                  this.TimelineTick(item)
                  Row() {
                    this.TimelineCapsule(item)
                  }
                  .layoutWeight(1)
                  .align(Alignment.Start)
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)
              }
              .opacity(this.capsuleFade.get(item.id) ?? 1)
            }, (item: TaskItem) => `tl-${item.id}-${item.updatedAt}`)
          }
          .width('100%')
          .height('100%')
          .scrollBar(BarState.Off)
          .layoutWeight(1)
          .onDidScroll((_scrollOffset: number, scrollState: ScrollState) => {
            // 注意：回调的 scrollOffset 是本帧增量，累计偏移须从 scroller 读取。
            this.timelineScrollY = this.timelineScroller.currentOffset().yOffset;
            this.recalcCapsuleFade();
          })
          .onAreaChange((oldValue: Area, newValue: Area) => {
            this.timelineListH = Number(newValue.height);
            this.recalcCapsuleFade();
          })
        }
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 16, right: 16, bottom: 8 })
    }
    .width('100%')
    .layoutWeight(1)
  }

  /** 顶部四象限统计条：点击筛选，与底部归类键共用筛选状态 */
  @Builder
  QuadStatCell(meta: QuadrantMeta) {
    Button() {
      Column() {
        Text('Q' + meta.key)
          .fontSize(12)
          .fontWeight(FontWeight.Bolder)
          .fontColor(this.quadrantDot(meta.key))
        Text(this.tasksOf(meta.key).length.toString())
          .fontSize(20)
          .fontWeight(FontWeight.Bolder)
          .fontColor(this.quadrantDot(meta.key))
          .margin({ top: 2 })
        Text(meta.name)
          .fontSize(12)
          .fontColor(this.quadrantDot(meta.key))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .layoutWeight(1)
    .height(64)
    .padding({ left: 6, right: 6, top: 8, bottom: 8 })
    .backgroundColor(this.quadrantGlass(meta.key))
    .backgroundBlurStyle(BlurStyle.Thin)
    .border({
      width: this.timelineFilter === meta.key ? 2 : 0,
      color: this.quadrantDot(meta.key)
    })
    .borderRadius(12)
    .onClick(() => {
      this.timelineFilter = this.timelineFilter === meta.key ? 0 : meta.key;
    })
  }

  /** 时间轴刻度：中文大写月份 + 日期号（或「未」）挂在线上；竖线逐行相接形成连续刻度轴 */
  @Builder
  TimelineTick(item: TaskItem) {
    Column() {
      // 所有月份统一居中于同一条中心线；首行文字铺满基准宽度，视觉上仍与其他模块左对齐
      Text(this.monthCN(item.dueAt))
        .fontSize(14)
        .fontColor($r('app.color.fg'))
        .width(this.isFirstTick(item) ? this.tickInnerWidth() : 42)
        .height(22)
        .textAlign(TextAlign.Center)
        .offset({ x: this.isFirstTick(item) ? 0 : this.tickMonthOffset(), y: 0 })

      // 日期 + 竖线：宽度统一取第一行月份宽度 → 中心线固定，不随各行月份字数变化
      Column() {
        Text(item.dueAt > 0 ? new Date(item.dueAt).getDate().toString() : '未')
          .fontSize(14)
          .fontColor($r('app.color.fg'))
          .width('100%')
          .height(22)
          .textAlign(TextAlign.Center)
        Column()
          .width(1)
          .layoutWeight(1)
          .backgroundColor($r('app.color.fg'))
      }
      .width(this.tickInnerWidth())
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Center)
    }
    .width(44)
    .height(80)
    .alignItems(HorizontalAlign.Start)
  }

  /** 时间轴胶囊：文本区与完成按钮分列，宽度随标题自适应且不超过左右等边距 */
  @Builder
  TimelineCapsule(item: TaskItem) {
    Row({ space: 8 }) {
      Stack() {
        if (DateUtil.isOverdue(item.dueAt)) {
          Text('!')
            .fontSize(10)
            .fontWeight(FontWeight.Bolder)
            .fontColor($r('app.color.on_accent'))
        }
      }
      .width(18)
      .height(18)
      .borderRadius(9)
      .backgroundColor(DateUtil.isOverdue(item.dueAt)
        ? $r('app.color.danger') : this.quadrantDot(item.quadrant))
      .flexShrink(0)

      Column({ space: 2 }) {
        Text(item.title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.fg'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: 240 })
          .flexShrink(1)
        Text(this.quadrantShort(item.quadrant) + ' · ' +
          (item.dueAt > 0 ? DateUtil.dueLabel(item.dueAt) : '未排期'))
          .fontSize(10)
          .fontColor(this.quadrantDot(item.quadrant))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: 240 })
          .flexShrink(1)
      }
      .constraintSize({ maxWidth: 240 })
      .alignItems(HorizontalAlign.Start)
      .flexShrink(1)
      .clip(true)
      .padding({ right: 4 })

      Button() {
        SymbolGlyph($r('sys.symbol.checkmark'))
          .fontSize(18)
          .fontColor([$r('app.color.on_accent')])
      }
      .width(40)
      .height(40)
      .borderRadius(20)
      .backgroundColor(this.quadrantDeep(item.quadrant))
      .margin({ left: 8 })
      .flexShrink(0)
      .onClick(() => {
        this.toggle(item);
      })
    }
    .width('auto')
    .constraintSize({ maxWidth: '100%' })
    .height(72)
    .padding({ left: 14, right: 14, top: 8, bottom: 8 })
    .backgroundColor(this.quadrantGlass(item.quadrant))
    .backgroundBlurStyle(BlurStyle.Thin)
    .borderRadius(36)
    .shadow({ radius: 12, color: $r('app.color.shadow'), offsetX: 0, offsetY: 4 })
    .onClick(() => {
      this.openDockEditor(item);
    })
  }

  /** 底部 C 式输入行：有字点键归入，无字点键筛选 */
  @Builder
  TimelineDock() {
    Column() {
      // 输入框占满整行、左右边距相等；关闭按钮叠加在输入框右端内部
      Stack({ alignContent: Alignment.End }) {
        QuickInput({
          text: $timelineInput,
          placeholder: this.dockEditId > 0 ? '修改待办，回车保存…' : '记下要做的事，回车归位…',
          boxHeight: 40,
          fontSize: 14,
          boxBg: this.keyboardInputColor(),
          blurEnabled: false,
          textColor: this.keyboardTextColor(),
          hintColor: this.keyboardHintColor(),
          inputId: 'dockTitleInput',
          suffixSpace: 28,
          onCommit: () => {
            this.commitTimelineInput();
          }
        })
        .width('100%')

        Row({ space: 2 }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([this.keyboardHintColor()])
            .onClick(() => {
              this.closeDock();
            })
        }
        .height(40)
        .padding({ left: 6, right: 12 })
        .justifyContent(FlexAlign.Center)
      }
      .width('100%')

      // 四个象限键与时间键同处一行；时间键固定文案「时间」，选中日期后再以小字提示
      Row({ space: 6 }) {
        ForEach(QUADRANTS, (meta: QuadrantMeta) => {
          Text(this.quadrantShort(meta.key))
            .fontSize(11)
            .fontWeight(this.dockQuadrant === meta.key ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.dockQuadrant === meta.key
              ? $r('app.color.on_accent') : this.keyboardTextColor())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .height(40)
            .borderRadius(20)
            .backgroundColor(this.dockQuadrant === meta.key
              ? this.quadrantDot(meta.key) : this.keyboardIdleColor())
            .onClick(() => {
              this.addToQuadrant(meta.key);
            })
        }, (meta: QuadrantMeta) => `qkey-${meta.key}`)

        Column({ space: 0 }) {
          Text('时间')
            .fontSize(11)
            .fontWeight(this.dockDue === 0 ? FontWeight.Normal : FontWeight.Medium)
            .fontColor(this.dockDue !== 0 ? $r('app.color.on_accent') : this.keyboardTextColor())
            .maxLines(1)
          if (this.dockDue !== 0) {
            Text(DateUtil.dueLabel(this.dockDue))
              .fontSize(9)
              .fontColor($r('app.color.on_accent'))
              .opacity(0.85)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .layoutWeight(1)
        .height(40)
        .justifyContent(FlexAlign.Center)
        .borderRadius(20)
        .backgroundColor(this.dockDue !== 0 ? this.keyboardSelectedColor() : this.keyboardIdleColor())
        .onClick(() => {
          this.openDatePicker(true);
        })
      }
      .width('100%')
      .margin({ top: 8 })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 8 })
    .backgroundColor(this.keyboardPanelColor())
    .borderRadius({ topLeft: 24, topRight: 24 })
    .shadow({ radius: 18, color: $r('app.color.shadow'), offsetX: 0, offsetY: -4 })
  }

  /** 底部导航栏：时间 / 象限 / 统计 / 设置 四页签胶囊 + 圆形加号同栏。
   *  智感握姿决定加号在左或在右（左手→左，右手/未识别→右），四页签胶囊始终等宽铺满中间。 */
  @Builder
  BottomNav() {
    if (!this.keyboardVisible) {
      Row({ space: 8 }) {
        if (this.handedEnabled && this.navLeft) {
          this.NavPlus()
          this.NavCapsule()
        } else {
          this.NavCapsule()
          this.NavPlus()
        }
      }
      .width('100%')
      .height(56)
      .padding({ left: 16, right: 16 })
      .margin({ bottom: 6 })
      .flexShrink(0)
    }
  }

  /** 四页签胶囊：四个按钮等宽铺满 */
  @Builder
  NavCapsule() {
    Row() {
      this.NavItem(0, '时间线', $r('sys.symbol.clock'))
      this.NavItem(1, '象限待办', $r('sys.symbol.square_grid_2x2'))
      this.NavItem(2, '待办统计', $r('sys.symbol.checkmark_circle'))
      this.NavItem(3, '设置', $r('sys.symbol.gearshape'))
    }
    .layoutWeight(1)
    .height(56)
    .padding({ left: 4, right: 4 })
    .backgroundColor($r('app.color.glass'))
    .backgroundBlurStyle(BlurStyle.Thin)
    .borderRadius(28)
    .shadow({ radius: 18, color: $r('app.color.shadow'), offsetX: 0, offsetY: 6 })
  }

  /** 导航栏内正圆新增按钮：随握持手切换左右，Spring 位移动画；点击浮出键盘上方的输入行 */
  @Builder
  NavPlus() {
    Column() {
      SymbolGlyph($r('sys.symbol.plus'))
        .fontSize(24)
        .fontColor([$r('app.color.on_accent')])
    }
    .width(56)
    .height(56)
    .borderRadius(28)
    .backgroundColor($r('app.color.accent'))
    .shadow({ radius: 12, color: $r('app.color.shadow'), offsetX: 0, offsetY: 4 })
    .justifyContent(FlexAlign.Center)
    .animation({ duration: 300, curve: curves.springMotion() })
    // 短按走 onClick（抬手触发，语义可靠）：直接弹半屏语音识别界面。
    .onClick(() => {
      const dt: number = Date.now() - this.plusLongTime;
      hilog.info(DOMAIN, TAG, 'PLTR navplus onClick dt=%{public}d', dt);
      // 长按松手后系统会补发一次点击，用时间戳屏蔽，避免又弹语音面板
      if (dt < 700) {
        hilog.info(DOMAIN, TAG, 'PLTR navplus onClick SUPPRESSED');
        return;
      }
      this.openVoicePanel();
    })
    // 长按走官方手势，阈值 600ms：普通文字输入行。
    .gesture(
      LongPressGesture({ duration: 600, repeat: false })
        .onAction((event: GestureEvent) => {
          hilog.info(DOMAIN, TAG, 'PLTR navplus LONGPRESS fire');
          this.plusLongTime = Date.now();
          this.openDock();
        })
    )
  }

  @Builder
  NavItem(tab: number, label: string, icon: Resource) {
    Column({ space: 2 }) {
      SymbolGlyph(icon)
        .fontSize(20)
        .fontColor([this.navTab === tab ? $r('app.color.accent') : $r('app.color.muted')])
      Text(label)
        .fontSize(10)
        .fontWeight(this.navTab === tab ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.navTab === tab ? $r('app.color.accent') : $r('app.color.muted'))
    }
    .layoutWeight(1)
    .height('100%')
    .justifyContent(FlexAlign.Center)
    // 图标+文字整体随点击缩放，Spring 曲线产生回弹手感
    .scale({ x: this.navBounceTab === tab ? 0.86 : 1.0, y: this.navBounceTab === tab ? 0.86 : 1.0 })
    .animation({ duration: 300, curve: curves.springMotion() })
    .onClick(() => {
      // 点击弹跳：先置缩小态，短暂延时后回弹
      this.navBounceTab = tab;
      setTimeout(() => {
        this.navBounceTab = -1;
      }, 120);
      // 编辑页/已完成面板打开时，先关闭覆盖层再切页
      if (this.showEditor) {
        this.showEditor = false;
      }
      if (this.showDone) {
        this.showDone = false;
      }
      if (this.showDock) {
        this.closeDock();
      }
      this.navTab = tab;
      if (tab === 3) {
        this.openSettings();
      }
    })
  }

  /**
   * v3 四象限页：与桌面 6×4 卡片（Widget6x4）同款。
   * 页头 + 卡片顶栏（每日一言）+ 2×2 粉彩格 + 更新时间。
   */
  @Builder
  MatrixPage() {
    Column() {
      // 页头：仅标题（副标题、待办/已完成统计已按要求移除）
      Text('四象限')
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.fg'))
        .width('100%')
        .padding({ left: 16, right: 16, top: 10, bottom: 6 })

      // 卡片顶栏：每日一言（已完成统计入口已按要求移除）
      Text(this.quoteLine())
        .fontSize(11)
        .fontColor($r('app.color.muted'))
        .width('100%')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .padding({ left: 16, right: 16, bottom: 7 })

      // 2×2 粉彩格：与桌面卡片 Cell 同款（全名 + 数量 / 任务行 / 空态）
      Stack({ alignContent: Alignment.TopStart }) {
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            this.MatrixCard(QUADRANTS[0])
            this.MatrixCard(QUADRANTS[1])
          }
          .width('100%')
          .layoutWeight(1)
          Row({ space: 8 }) {
            this.MatrixCard(QUADRANTS[2])
            this.MatrixCard(QUADRANTS[3])
          }
          .width('100%')
          .layoutWeight(1)
        }
        .width('100%')
        .height('100%')
        .padding({ left: 16, right: 16, bottom: 4 })
      }
      .width('100%')
      .layoutWeight(1)

      // 卡片底栏：更新时间（同桌面卡片底部）
      Text(this.heroDateLine() + ' 更新')
        .fontSize(9)
        .fontColor($r('app.color.muted'))
        .opacity(0.7)
        .width('100%')
        .textAlign(TextAlign.End)
        .padding({ left: 16, right: 16, bottom: 8 })
    }
    .width('100%')
    .layoutWeight(1)
  }

  /** v3 矩阵单格：与时间线胶囊同款玻璃磨砂 + 象限全名 + 数量 + 任务行 */
  @Builder
  MatrixCard(meta: QuadrantMeta) {
    Column() {
      Row() {
        Text(meta.name)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.fg'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(this.tasksOf(meta.key).length.toString())
          .fontSize(10)
          .fontColor($r('app.color.muted'))
          .margin({ left: 4 })
      }
      .width('100%')

      Column({ space: 5 }) {
        ForEach(this.tasksOf(meta.key).slice(0, 2), (item: TaskItem) => {
          Row({ space: 4 }) {
            Stack() {
              if (DateUtil.isOverdue(item.dueAt) || item.important) {
                Text('!')
                  .fontSize(9)
                  .fontWeight(FontWeight.Bolder)
                  .fontColor(this.quadrantDot(meta.key))
              }
            }
            .width(12)
            .height(12)
            .borderRadius(6)
            .border({ width: 1.5, color: this.quadrantDot(meta.key) })
            .margin({ top: 2 })
            .onClick(() => {
              this.toggle(item);
            })

            Text(item.title)
              .fontSize(12)
              .lineHeight(15)
              .fontColor($r('app.color.fg'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Clip })
              .layoutWeight(1)
              .onClick(() => {
                this.openDockEditor(item);
              })

            if (item.dueAt > 0) {
              Text(DateUtil.dueLabel(item.dueAt))
                .fontSize(9)
                .fontColor(DateUtil.isOverdue(item.dueAt)
                  ? $r('app.color.danger') : $r('app.color.muted'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: 52 })
                .flexShrink(0)
                .margin({ top: 2 })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
          .draggable(true)
          .onDragStart((event: DragEvent) => {
            this.dragTaskStart(event, item);
          })
        }, (item: TaskItem) => `mtx-${item.id}-${item.updatedAt}`)
      }
      .width('100%')
      .margin({ top: 6 })
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .layoutWeight(1)
    .constraintSize({ minHeight: 0 })
    .padding(9)
    .backgroundColor(this.quadrantGlass(meta.key))
    .backgroundBlurStyle(BlurStyle.Thin)
    .borderRadius(16)
    .border({
      width: this.dropTargetQuad === meta.key ? 2 : 0,
      color: this.quadrantDot(meta.key)
    })
    .shadow({ radius: 12, color: $r('app.color.shadow'), offsetX: 0, offsetY: 4 })
    .onDragEnter(() => {
      if (this.dragTaskId > 0) {
        this.dropTargetQuad = meta.key;
      }
    })
    .onDragLeave(() => {
      if (this.dropTargetQuad === meta.key) {
        this.dropTargetQuad = 0;
      }
    })
    .onDrop((event: DragEvent) => {
      this.dropToQuadrant(event, meta.key);
    })
    .onClick(() => {
      if (this.dropTargetQuad === meta.key) {
        return;
      }
      this.timelineFilter = meta.key;
      this.navTab = 0;
    })
  }

  /** 归类页：本周负载柱状图 + 象限筛选 + 本周待办列表（B 方案第 3 屏） */
  /** 归类统计：负载粒度切换（日 / 周 / 月），沿用系统分段控件范式 */
  @Builder
  LoadSeg() {
    Row({ space: 4 }) {
      ForEach(['日', '周', '月'], (label: string, index: number) => {
        Text(label)
          .fontSize(12)
          .fontColor(this.loadGran === index ? this.selectedTextColor() : $r('app.color.muted'))
          .fontWeight(this.loadGran === index ? FontWeight.Medium : FontWeight.Normal)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 6, bottom: 6 })
          .backgroundColor(this.loadGran === index ? this.accentSelectedGlass() : $r('app.color.transparent'))
          .backgroundBlurStyle(BlurStyle.Thin)
          .borderRadius(8)
          .layoutWeight(1)
          .onClick(() => {
            this.loadGran = index;
          })
      }, (label: string, index: number) => `load-${label}-${index}`)
    }
    .width('100%')
    .padding(3)
    .backgroundColor($r('app.color.glass'))
    .backgroundBlurStyle(BlurStyle.Thin)
    .borderRadius(10)
    .margin({ top: 8 })
  }

  /** 归类页待办右滑操作：与卡片等高的正圆形删除键（56vp，无描边），走既有确认删除流程 */
  @Builder
  WeekSwipeActions(item: TaskItem) {
    Row() {
      Button() {
        SymbolGlyph($r('sys.symbol.ohos_trash'))
          .fontSize(24)
          .fontColor([$r('app.color.danger')])
      }
      .width(56)
      .height(56)
      .borderRadius(28)
      .backgroundColor(this.dangerGlass())
      .backgroundBlurStyle(BlurStyle.Thin)
      .onClick(() => {
        this.confirmDelete(item.id, item.title);
      })
    }
    .padding({ left: 6, right: 6 })
  }

  @Builder
  WeekPage() {
    Column() {
      Row() {
        Column() {
          Text('归类统计')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.fg'))
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Text(this.loadRangeText())
          .fontSize(12)
          .fontColor($r('app.color.muted'))
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .backgroundColor($r('app.color.glass'))
          .backgroundBlurStyle(BlurStyle.Thin)
          .borderRadius(16)
      }
      .width('100%')
      .padding({ top: 12, bottom: 14 })

      // v3 负载卡片：标题 + 日/周/月分段 + 柱状图 + 标签
      Stack({ alignContent: Alignment.TopStart }) {
        Column() {
          Row() {
            Text(this.loadGran === 0 ? '日负载' : (this.loadGran === 2 ? '月负载' : '周负载'))
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.fg'))
          }
          .width('100%')

          this.LoadSeg()

          Row({ space: 8 }) {
            ForEach(this.loadLabels(), (label: string, i: number) => {
              Column() {
                Column()
                  .width(20)
                  .height(this.loadBarHeight(i))
                  .borderRadius(6)
                  .backgroundColor(this.isLoadPeak(i)
                    ? $r('app.color.accent') : $r('app.color.accent_soft'))
                Text(label)
                  .fontSize(9)
                  .fontColor(this.isLoadPeak(i)
                    ? $r('app.color.accent') : $r('app.color.muted'))
                  .margin({ top: 6 })
              }
              .layoutWeight(1)
              .height('100%')
              .justifyContent(FlexAlign.End)
            }, (label: string, i: number) => `loadbar-${label}-${i}`)
          }
          .width('100%')
          .height(110)
          .margin({ top: 14 })
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 14, bottom: 14 })
        .backgroundColor($r('app.color.glass'))
        .backgroundBlurStyle(BlurStyle.Thin)
        .borderRadius(14)
        .shadow({ radius: 8, color: $r('app.color.shadow'), offsetX: 0, offsetY: 2 })
        .margin({ bottom: 18 })
      }
      .width('100%')

      Text('按象限筛选')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.fg'))
        .width('100%')
        .margin({ top: 8, bottom: 16 })

      Flex({ wrap: FlexWrap.Wrap }) {
        Text('全部')
          .fontSize(12)
          .fontColor(this.timelineFilter === 0
            ? this.selectedTextColor() : $r('app.color.fg'))
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .backgroundColor(this.timelineFilter === 0
            ? this.accentSelectedGlass() : this.idleChipBg())
          .backgroundBlurStyle(BlurStyle.Thin)
          .borderRadius(12)
          .margin({ right: 8, bottom: 12 })
          .onClick(() => {
            this.timelineFilter = 0;
          })
        ForEach(QUADRANTS, (meta: QuadrantMeta) => {
          Text(this.quadrantShort(meta.key))
            .fontSize(12)
            .fontColor(this.timelineFilter === meta.key
              ? this.selectedTextColor() : this.quadrantDot(meta.key))
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .backgroundColor(this.timelineFilter === meta.key
              ? this.quadrantSelectedGlass(meta.key) : this.idleChipBg())
            .backgroundBlurStyle(BlurStyle.Thin)
            .borderRadius(12)
            .margin({ right: 8, bottom: 12 })
            .onClick(() => {
              this.timelineFilter = meta.key;
            })
        }, (meta: QuadrantMeta) => `weekfilter-${meta.key}`)
      }
      .width('100%')

      if (this.weekTasks().length === 0) {
        Text('该范围本周暂无待办')
          .fontSize(12)
          .fontColor($r('app.color.muted'))
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 24 })
      } else {
        List({ space: 10 }) {
          ForEach(this.weekTasks(), (item: TaskItem) => {
            ListItem() {
              Row({ space: 10 }) {
                Column()
                  .width(4)
                  .height(34)
                  .borderRadius(2)
                  .backgroundColor(this.quadrantDot(item.quadrant))
                Column({ space: 2 }) {
                  Text(item.title)
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.fg'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .decoration(item.completed
                      ? { type: TextDecorationType.LineThrough, color: $r('app.color.muted') }
                      : { type: TextDecorationType.None, color: $r('app.color.fg') })
                  Text((item.completed ? '已完成 · ' : '') + this.quadrantShort(item.quadrant)
                    + ' · ' + DateUtil.dueLabel(item.dueAt))
                    .fontSize(12)
                    .fontColor($r('app.color.muted'))
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .padding({ top: 11, bottom: 11 })
              .backgroundColor($r('app.color.glass'))
              .backgroundBlurStyle(BlurStyle.Thin)
              .borderRadius(12)
            }
            .swipeAction({
              end: () => {
                this.WeekSwipeActions(item);
              }
            })
            .onClick(() => {
              this.openDockEditor(item);
            })
          }, (item: TaskItem) => `weektask-${item.id}-${item.updatedAt}`)
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 16, right: 16 })
  }

  /** 本周柱状图某天柱高：按本周最大值归一，最小 6vp */
  private dayBarHeight(i: number): number {
    const n: number = this.weekDayCount(this.weekDay(i));
    if (n <= 0) {
      return 6;
    }
    let max: number = 1;
    for (let k = 0; k < 7; k++) {
      const c: number = this.weekDayCount(this.weekDay(k));
      if (c > max) {
        max = c;
      }
    }
    return 6 + Math.round(n / max * 60);
  }

  private isTodayColumn(i: number): boolean {
    return DateUtil.startOfDay(this.weekDay(i)) === DateUtil.todayStart();
  }

  /** 负载粒度标签：日=时段，周=星期，月=四周 */
  private loadLabels(): string[] {
    if (this.loadGran === 0) {
      return ['早', '上午', '午', '下午', '晚', '夜'];
    }
    if (this.loadGran === 2) {
      return ['第1周', '第2周', '第3周', '第4周'];
    }
    return ['一', '二', '三', '四', '五', '六', '日'];
  }

  /** 按当前粒度统计待办数（含已完成，按 dueAt 归档） */
  private loadCounts(): number[] {
    const counts: number[] = [];
    if (this.loadGran === 0) {
      const buckets: number[] = [0, 0, 0, 0, 0, 0];
      for (let i = 0; i < this.allTasks.length; i++) {
        const t: TaskItem = this.allTasks[i];
        if (t.dueAt <= 0) {
          continue;
        }
        const hour: number = new Date(t.dueAt).getHours();
        let idx: number = 5;
        if (hour < 6) {
          idx = 0;
        } else if (hour < 12) {
          idx = 1;
        } else if (hour < 14) {
          idx = 2;
        } else if (hour < 18) {
          idx = 3;
        } else if (hour < 22) {
          idx = 4;
        }
        buckets[idx]++;
      }
      return buckets;
    }
    if (this.loadGran === 2) {
      const weeks: number[] = [0, 0, 0, 0];
      const now: Date = new Date();
      const year: number = now.getFullYear();
      const month: number = now.getMonth();
      for (let i = 0; i < this.allTasks.length; i++) {
        const t: TaskItem = this.allTasks[i];
        if (t.dueAt <= 0) {
          continue;
        }
        const d: Date = new Date(t.dueAt);
        if (d.getFullYear() === year && d.getMonth() === month) {
          const idx: number = Math.min(3, Math.floor((d.getDate() - 1) / 7));
          weeks[idx]++;
        }
      }
      return weeks;
    }
    for (let i = 0; i < 7; i++) {
      counts[i] = this.weekDayCount(this.weekDay(i));
    }
    return counts;
  }

  private loadBarHeight(i: number): number {
    const counts: number[] = this.loadCounts();
    const n: number = i < counts.length ? counts[i] : 0;
    let max: number = 1;
    for (let k = 0; k < counts.length; k++) {
      if (counts[k] > max) {
        max = counts[k];
      }
    }
    return 6 + Math.round(n / max * 60);
  }

  private isLoadPeak(i: number): boolean {
    const counts: number[] = this.loadCounts();
    let max: number = 0;
    for (let k = 0; k < counts.length; k++) {
      if (counts[k] > max) {
        max = counts[k];
      }
    }
    return max > 0 && i < counts.length && counts[i] === max;
  }

  private loadRangeText(): string {
    const counts: number[] = this.loadCounts();
    let total: number = 0;
    for (let i = 0; i < counts.length; i++) {
      total += counts[i];
    }
    const period: string = this.loadGran === 0 ? '今日' : (this.loadGran === 2 ? '本月' : '本周');
    return period + ' ' + total + ' 件';
  }

  @Builder
  TaskCard(item: TaskItem) {
    Row() {
      Stack() {
        if (item.completed) {
          Text('✓')
            .fontSize(11)
            .fontColor($r('app.color.on_accent'))
        }
      }
      .width(18)
      .height(18)
      .borderRadius(9)
      .backgroundColor(item.completed ? $r('app.color.accent') : $r('app.color.transparent'))
      .border({
        width: 1.5,
        color: item.completed ? $r('app.color.accent') : $r('app.color.border')
      })
      .margin({ top: 1 })
      .onClick(() => {
        this.toggle(item);
      })

      Column() {
        Text(item.title)
          .fontSize(13)
          .fontColor(item.completed ? $r('app.color.muted') : $r('app.color.fg'))
          .decoration({
            type: item.completed ? TextDecorationType.LineThrough : TextDecorationType.None,
            color: $r('app.color.muted')
          })
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        if (item.dueAt > 0 || item.important) {
          Row() {
            if (item.important) {
              Text('★')
                .fontSize(10)
                .fontColor($r('app.color.danger'))
                .margin({ right: 3 })
            }
            if (item.dueAt > 0) {
              Text(DateUtil.dueLabel(item.dueAt))
                .fontSize(10)
                .fontColor(DateUtil.isOverdue(item.dueAt) ? $r('app.color.danger') : $r('app.color.muted'))
            }
          }
          .margin({ top: 2 })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: 6 })
    }
    .width('100%')
    .padding({ left: 7, right: 7, top: 6, bottom: 6 })
    .backgroundColor($r('app.color.glass'))
    .backgroundBlurStyle(BlurStyle.Thin)
    .borderRadius(8)
    .border({ width: 0.5, color: $r('app.color.border') })
    .onClick(() => {
      this.openDockEditor(item);
    })
    .gesture(
      LongPressGesture({ repeat: false })
        .onAction(() => {
          this.confirmDelete(item.id, item.title);
        })
    )
  }

  @Builder
  DueChip(label: string, offsetDays: number) {
    Text(label)
      .fontSize(12)
      .fontColor(this.isDuePicked(offsetDays)
        ? this.selectedTextColor() : $r('app.color.fg'))
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .backgroundColor(this.isDuePicked(offsetDays)
        ? this.accentSelectedGlass() : this.idleChipBg())
      .backgroundBlurStyle(BlurStyle.Thin)
      .borderRadius(12)
      .margin({ right: 8, bottom: 8 })
      .onClick(() => {
        this.draftDue = offsetDays < 0 ? 0 : DateUtil.dayOffset(offsetDays);
        if (offsetDays >= 0) {
          this.draftDate = new Date(this.draftDue);
        }
        this.showCalendar = false;
      })
  }

  @Builder
  EditorPanel() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.scrim'))
        .onClick(() => {
          this.showEditor = false;
        })

      Column() {
        Row() {
          Text(this.editingId > 0 ? '编辑任务' : '新建任务')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.fg'))
          Blank()
          Text('✕')
            .fontSize(16)
            .fontColor($r('app.color.muted'))
            .padding(6)
            .onClick(() => {
              this.showEditor = false;
            })
        }
        .width('100%')

        QuickInput({
          text: $draftTitle,
          placeholder: '要做什么？',
          boxHeight: 44,
          fontSize: 15,
          boxBg: $r('app.color.glass'),
          topMargin: 12,
          onCommit: () => {
            this.saveDraft();
          }
        })

        if (this.editingId > 0) {
          Text('移动到其它象限')
            .fontSize(12)
            .fontColor($r('app.color.muted'))
            .width('100%')
            .margin({ top: 16 })

          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(QUADRANTS, (meta: QuadrantMeta) => {
              Text(meta.name)
                .fontSize(12)
                .fontColor(this.draftQuadrant === meta.key
                  ? this.selectedTextColor() : $r('app.color.fg'))
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                .backgroundColor(this.draftQuadrant === meta.key
                  ? this.quadrantSelectedGlass(meta.key) : this.idleChipBg())
                .backgroundBlurStyle(BlurStyle.Thin)
                .borderRadius(12)
                .margin({ right: 8, top: 8 })
                .onClick(() => {
                  this.draftQuadrant = meta.key;
                })
            }, (meta: QuadrantMeta) => `pick-${meta.key}`)
          }
          .width('100%')
        } else {
          Text(`将放入「${this.quadrantName(this.draftQuadrant)}」`)
            .fontSize(12)
            .fontColor($r('app.color.muted'))
            .width('100%')
            .margin({ top: 14 })
        }

        Row() {
          Text('截止日期')
            .fontSize(12)
            .fontColor($r('app.color.muted'))
            .layoutWeight(1)
          Text(this.draftDue > 0 ? DateUtil.dueLabel(this.draftDue) : '未设置')
            .fontSize(12)
            .fontColor(DateUtil.isOverdue(this.draftDue) ? $r('app.color.danger') : $r('app.color.fg'))
        }
        .width('100%')
        .margin({ top: 16 })

        Flex({ wrap: FlexWrap.Wrap }) {
          this.DueChip('今天', 0)
          this.DueChip('明天', 1)
          this.DueChip('后天', 2)
          this.DueChip('清除', -1)
          Text(this.showCalendar ? '收起日历' : '选日期')
            .fontSize(12)
            .fontColor($r('app.color.accent'))
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .backgroundColor($r('app.color.glass'))
            .backgroundBlurStyle(BlurStyle.Thin)
            .border({ width: 1, color: $r('app.color.border') })
            .borderRadius(12)
            .margin({ right: 8, bottom: 8 })
            .onClick(() => {
              this.showCalendar = !this.showCalendar;
            })
        }
        .width('100%')
        .margin({ top: 8 })

        if (this.showCalendar) {
          CalendarPicker({ hintRadius: 12, selected: this.draftDate })
            .width('100%')
            .onChange((value: Date) => {
              this.draftDate = value;
              this.draftDue = DateUtil.startOfDay(value.getTime());
            })
        }

        Row() {
          Text('标记为重要')
            .fontSize(13)
            .fontColor($r('app.color.fg'))
            .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.draftImportant })
            .selectedColor($r('app.color.accent'))
            .onChange((isOn: boolean) => {
              this.draftImportant = isOn;
            })
        }
        .width('100%')
        .margin({ top: 14 })

        Row({ space: 10 }) {
          if (this.editingId > 0) {
            Button() {
              Text('删除')
                .fontSize(14)
                .fontColor($r('app.color.danger'))
            }
            .layoutWeight(1)
            .constraintSize({ minHeight: 44 })
            .backgroundColor($r('app.color.glass'))
            .backgroundBlurStyle(BlurStyle.Thin)
            .onClick(() => {
              this.confirmDelete(this.editingId, this.draftTitle);
            })
          }
          Button() {
            Text(this.editingId > 0 ? '保存' : '添加')
              .fontSize(14)
              .fontColor(this.selectedTextColor())
          }
          .layoutWeight(1)
          .constraintSize({ minHeight: 44 })
          .backgroundColor(this.accentSelectedGlass())
          .backgroundBlurStyle(BlurStyle.Thin)
          .onClick(() => {
            this.saveDraft();
          })
        }
        .width('100%')
        .margin({ top: 18 })
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 18, bottom: 22 })
      .backgroundColor($r('app.color.glass'))
      .backgroundBlurStyle(BlurStyle.Thin)
      .borderRadius({ topLeft: 20, topRight: 20 })
      .constraintSize({ maxHeight: '92%' })
    }
    .width('100%')
    .height('100%')
  }

  /** 全屏待办任务编辑页（＋ 入口，参考 B 方案编辑屏） */
  /**
   * B 方案屏幕 2「任务编辑」：顶栏 编辑/时间轴 + 右侧「编辑任务」，
   * 标题 / 象限 / 截止日 / 当前状态分组，底部保存 + 删除，底部两个 tab。
   */
  /** 编辑 / 新建底部操作栏：与悬浮导航栏同构（56vp 胶囊 + 独立 56vp 正圆，无光感） */
  @Builder
  EditorActionBar() {
    if (!this.keyboardVisible) {
      Row({ space: 12 }) {
        Row() {
          if (this.editingId > 0) {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(20)
                .fontColor([this.selectedTextColor()])
              Text('保存变更')
                .fontSize(10)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.selectedTextColor())
            }
            .width('100%')
            .height('100%')
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              this.saveDraft();
            })
          } else {
            Text('取消')
              .fontSize(12)
              .fontColor($r('app.color.muted'))
              .width('100%')
              .textAlign(TextAlign.Center)
              .onClick(() => {
                this.showEditor = false;
              })
          }
        }
        .layoutWeight(1)
        .height(56)
        .padding({ left: 4, right: 4 })
        .backgroundColor(this.editingId > 0 ? this.accentSelectedGlass() : $r('app.color.glass'))
        .backgroundBlurStyle(BlurStyle.Thin)
        .borderRadius(28)
        .border({ width: 1, color: $r('app.color.border') })
        .shadow({ radius: 18, color: $r('app.color.shadow'), offsetX: 0, offsetY: 6 })

        Column({ space: 2 }) {
          if (this.editingId > 0) {
            SymbolGlyph($r('sys.symbol.ohos_trash'))
              .fontSize(20)
              .fontColor([$r('app.color.danger')])
            Text('删除')
              .fontSize(10)
              .fontColor($r('app.color.danger'))
              .onClick(() => {
                this.confirmDelete(this.editingId, this.draftTitle);
              })
          } else {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(20)
              .fontColor([this.selectedTextColor()])
            Text('创建')
              .fontSize(10)
              .fontColor(this.selectedTextColor())
              .onClick(() => {
                this.saveDraft();
              })
          }
        }
        .width(56)
        .height(56)
        .borderRadius(28)
        .backgroundColor(this.editingId > 0 ? this.dangerGlass() : this.accentSelectedGlass())
        .backgroundBlurStyle(BlurStyle.Thin)
        .border({ width: this.editingId > 0 ? 1 : 0, color: $r('app.color.danger') })
        .justifyContent(FlexAlign.Center)
      }
      .width('100%')
      .height(56)
      .padding({ left: 12, right: 12 })
      .margin({ bottom: 6 })
      .flexShrink(0)
    }
  }

  @Builder
  FullTaskEditor() {
    Column() {
      // v3 页头：简洁单标题「编辑待办 / 新建待办」+ 关闭入口
      Row() {
        Text(this.editingId > 0 ? '编辑待办' : '新建待办')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.fg'))
        Blank()
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize(18)
          .fontColor([$r('app.color.muted')])
          .padding(6)
          .onClick(() => {
            this.showEditor = false;
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 6, bottom: 6 })
      .flexShrink(0)

      Scroll() {
        Column() {
          // v3 任务内容：label + 大输入框
          Text('任务内容')
            .fontSize(11)
            .fontColor($r('app.color.muted'))
            .width('100%')
            .margin({ top: 8, bottom: 6 })
          QuickInput({
            text: $draftTitle,
            placeholder: '记下要做的事…',
            boxHeight: 52,
            fontSize: 14,
            boxBg: $r('app.color.glass'),
            inputId: 'draftTitleInput',
            onCommit: () => {
              this.saveDraft();
            }
          })

          // v3 所属象限：四字标签，选中态用象限色
          Text('所属象限')
            .fontSize(11)
            .fontColor($r('app.color.muted'))
            .width('100%')
            .margin({ top: 18, bottom: 6 })
          Row({ space: 6 }) {
            ForEach(QUADRANTS, (meta: QuadrantMeta) => {
              Row() {
                Row()
                  .width(6)
                  .height(6)
                  .borderRadius(3)
                  .backgroundColor(this.quadrantDot(meta.key))
                  .margin({ right: 4 })
                Text(this.quadrantShort(meta.key))
                  .fontSize(12)
                  .fontColor(this.quadrantDot(meta.key))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .layoutWeight(1)
              .height(40)
              .justifyContent(FlexAlign.Center)
              .borderRadius(20)
              .border({ width: 1, color: this.quadrantDot(meta.key) })
              .backgroundColor(this.draftQuadrant === meta.key
                ? this.quadrantGlass(meta.key) : $r('app.color.transparent'))
              .backgroundBlurStyle(BlurStyle.Thin)
              .onClick(() => {
                this.draftQuadrant = meta.key;
                this.draftImportant = meta.key === Q1 || meta.key === Q2;
              })
            }, (meta: QuadrantMeta) => `bq-${meta.key}`)
          }
          .width('100%')

          // 截止日：单按钮，点击弹出官方 DatePicker 上下滑动选择
          Text('截止日')
            .fontSize(11)
            .fontColor($r('app.color.muted'))
            .width('100%')
            .margin({ top: 18, bottom: 6 })
          Row() {
            Column({ space: 2 }) {
              Text(this.draftDue === 0 ? '无排期' : DateUtil.dueLabel(this.draftDue))
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.fg'))
              Text('点击选择日期')
                .fontSize(10)
                .fontColor($r('app.color.muted'))
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(16)
              .fontColor([$r('app.color.muted')])
          }
          .width('100%')
          .height(56)
          .padding({ left: 14, right: 14 })
          .backgroundColor($r('app.color.glass'))
          .backgroundBlurStyle(BlurStyle.Thin)
          .border({ width: 1, color: $r('app.color.border') })
          .borderRadius(14)
          .onClick(() => {
            this.openDatePicker();
          })

          // 当前状态：整宽按钮，点此切换完成状态
          Text('当前状态')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.muted'))
            .width('100%')
            .margin({ top: 20, bottom: 8 })
          Text(this.draftDone ? '已完成 · 点此恢复为待办' : '待办中 · 点此标记完成')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.draftDone ? $r('app.color.accent') : $r('app.color.fg'))
            .width('100%')
            .height(46)
            .textAlign(TextAlign.Center)
            .backgroundColor(this.draftDone ? this.accentGlass() : $r('app.color.glass'))
            .backgroundBlurStyle(BlurStyle.Thin)
            .border({ width: 1, color: $r('app.color.border') })
            .borderRadius(10)
            .onClick(() => {
              this.draftDone = !this.draftDone;
            })

          // 保存 / 删除已移至底部悬浮操作栏，避免与底部导航重复占位
        }
        .width('100%')
        .padding({ left: 18, right: 18, top: 2, bottom: 18 })
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .align(Alignment.Top)

      // 底部操作栏：与悬浮导航栏同构的胶囊 + 独立正圆
      this.EditorActionBar()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.pageBgColor())
  }

  @Builder
  EditorDueChip(label: string, dueAt: number) {
    Text(label)
      .fontSize(11)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.isDraftDuePicked(dueAt) ? $r('app.color.accent') : $r('app.color.muted'))
      .height(36)
      .layoutWeight(1)
      .textAlign(TextAlign.Center)
      .backgroundColor(this.isDraftDuePicked(dueAt) ? this.accentGlass() : $r('app.color.glass'))
      .backgroundBlurStyle(BlurStyle.Thin)
      .border({
        width: 1,
        color: this.isDraftDuePicked(dueAt) ? $r('app.color.accent') : $r('app.color.border')
      })
      .borderRadius(18)
      .onClick(() => {
        this.draftDue = dueAt;
      })
  }

  /** 编辑页日期胶囊选中判定：无排期按 0 精确匹配，其余按当天零点比较 */
  private isDraftDuePicked(dueAt: number): boolean {
    if (dueAt === 0) {
      return this.draftDue === 0;
    }
    return this.draftDue > 0 && DateUtil.startOfDay(this.draftDue) === dueAt;
  }

  /** 官方 DatePicker 弹层：年/月/日上下滑动选择，底部确定与清除无排期 */
  @Builder
  DatePickerSheet() {
    if (this.showDatePicker) {
      Stack({ alignContent: Alignment.Bottom }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor($r('app.color.scrim'))
          .onClick(() => {
            this.showDatePicker = false;
          })

        Column() {
          Row() {
            Text('取消')
              .fontSize(14)
              .fontColor(this.keyboardHintColor())
              .padding({ top: 8, bottom: 8, right: 12 })
              .onClick(() => {
                this.showDatePicker = false;
              })
            Blank()
            Text('选择截止日')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.keyboardTextColor())
            Blank()
            Text('确定')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.accent'))
              .padding({ top: 8, bottom: 8, left: 12 })
              .onClick(() => {
                const day: number = DateUtil.startOfDay(this.pickedDate.getTime());
                if (this.datePickerForDock) {
                  this.dockDue = day;
                } else {
                  this.draftDue = day;
                }
                this.showDatePicker = false;
              })
          }
          .width('100%')
          .padding({ left: 18, right: 18, top: 8, bottom: 4 })

          DatePicker({ selected: this.pickedDate })
            .width('100%')
            .height(220)
            .onDateChange((value: Date) => {
              this.pickedDate = new Date(value.getTime());
            })

          Row() {
            Text('清除 · 无排期')
              .fontSize(14)
              .fontColor($r('app.color.danger'))
              .width('100%')
              .height(44)
              .textAlign(TextAlign.Center)
              .backgroundColor(this.keyboardIdleColor())
              .border({ width: 1, color: $r('app.color.border') })
              .borderRadius(12)
              .onClick(() => {
                if (this.datePickerForDock) {
                  this.dockDue = 0;
                } else {
                  this.draftDue = 0;
                }
                this.showDatePicker = false;
              })
          }
          .width('100%')
          .padding({ left: 18, right: 18, top: 4, bottom: 20 })
        }
        .width('100%')
        .backgroundColor(this.keyboardPanelColor())
        .borderRadius({ topLeft: 20, topRight: 20 })
      }
      .width('100%')
      .height('100%')
    }
  }

  @Builder
  RulerSection(title: string, body: string) {
    Column({ space: 4 }) {
      Text(title)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.fg'))
      Text(body)
        .fontSize(12)
        .fontColor($r('app.color.muted'))
        .lineHeight(19)
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  @Builder
  RulerPanel() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.scrim'))
        .onClick(() => {
          this.showRuler = false;
        })

      Column() {
        Row() {
          Text('归类说明')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.fg'))
          Blank()
          Text('✕')
            .fontSize(16)
            .fontColor($r('app.color.muted'))
            .padding(6)
            .onClick(() => {
              this.showRuler = false;
            })
        }
        .width('100%')

        Scroll() {
          Column({ space: 14 }) {
            this.RulerSection('重要',
              '会影响钱、岗位、口碑、健康、长期可积累技能的，一律算重要。判断标准是「半年后还重不重要」，而不是「现在有没有人催」。')
            this.RulerSection('不重要',
              '可代劳、可拒绝、对上面几项几乎无影响的事务性琐事。这类事做得再漂亮，也不会改变你的处境。')
            this.RulerSection('紧急',
              '有硬性截止时间，或者再拖下去会真的出问题（罚款、误机、关系破裂、身体报警）。')
            this.RulerSection('不紧急',
              '没有硬截止，但拖久了会让「重要不紧急」变成「重要紧急」。这是大多数人长期焦虑的真正来源。')

            Column({ space: 8 }) {
              Text('四格怎么用')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.fg'))
              ForEach(QUADRANTS, (meta: QuadrantMeta) => {
                Row() {
                  Text(meta.name)
                    .fontSize(12)
                    .fontColor($r('app.color.fg'))
                    .width(88)
                  Text(meta.hint)
                    .fontSize(12)
                    .fontColor($r('app.color.muted'))
                    .layoutWeight(1)
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)
              }, (meta: QuadrantMeta) => `rule-${meta.key}`)
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')

            Text('口诀：上午啃「重要不紧急」；中午到下午清「重要紧急」；碎片时间批量处理「紧急不重要」；第四格只在闲时碰。')
              .fontSize(12)
              .fontColor($r('app.color.muted'))
              .lineHeight(19)
              .width('100%')
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding({ top: 12 })
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)

        Row({ space: 10 }) {
          Text('清理已完成')
            .fontSize(12)
            .fontColor($r('app.color.danger'))
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .backgroundColor($r('app.color.glass'))
            .backgroundBlurStyle(BlurStyle.Thin)
            .border({ width: 1, color: $r('app.color.border') })
            .borderRadius(12)
            .onClick(() => {
              this.confirmClearCompleted();
            })
          Text('桌面卡片')
            .fontSize(12)
            .fontColor($r('app.color.accent'))
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .backgroundColor($r('app.color.glass'))
            .backgroundBlurStyle(BlurStyle.Thin)
            .border({ width: 1, color: $r('app.color.border') })
            .borderRadius(12)
            .onClick(() => {
              this.showRuler = false;
              this.openSettings();
            })
        }
        .width('100%')
        .margin({ top: 12 })
      }
      .width('100%')
      .height('62%')
      .padding({ left: 18, right: 18, top: 18, bottom: 22 })
      .backgroundColor($r('app.color.glass'))
      .backgroundBlurStyle(BlurStyle.Thin)
      .borderRadius({ topLeft: 20, topRight: 20 })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  DonePanel() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.scrim'))
        .onClick(() => {
          this.showDone = false;
        })

      Column() {
        Row() {
          Text('已完成')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.fg'))
          Text(` ${this.doneTasks.length} 项`)
            .fontSize(12)
            .fontColor($r('app.color.muted'))
            .layoutWeight(1)
          Text('✕')
            .fontSize(16)
            .fontColor($r('app.color.muted'))
            .padding(6)
            .onClick(() => {
              this.showDone = false;
            })
        }
        .width('100%')

        if (this.doneTasks.length === 0) {
          Column() {
            Text('还没有已完成的任务')
              .fontSize(12)
              .fontColor($r('app.color.muted'))
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: 0 }) {
            ForEach(this.doneTasks, (item: TaskItem) => {
              ListItem() {
                Row() {
                  Text(item.title)
                    .fontSize(13)
                    .fontColor($r('app.color.muted'))
                    .decoration({ type: TextDecorationType.LineThrough, color: $r('app.color.muted') })
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)

                  Text('恢复')
                    .fontSize(11)
                    .fontColor($r('app.color.accent'))
                    .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                    .backgroundColor($r('app.color.glass'))
                    .backgroundBlurStyle(BlurStyle.Thin)
                    .border({ width: 1, color: $r('app.color.border') })
                    .borderRadius(10)
                    .onClick(() => {
                      this.restoreTask(item);
                    })

                  Text('删除')
                    .fontSize(11)
                    .fontColor($r('app.color.danger'))
                    .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                    .backgroundColor($r('app.color.glass'))
                    .backgroundBlurStyle(BlurStyle.Thin)
                    .border({ width: 1, color: $r('app.color.border') })
                    .borderRadius(10)
                    .margin({ left: 6 })
                    .onClick(() => {
                      this.confirmDelete(item.id, item.title);
                    })
                }
                .width('100%')
                .padding({ top: 9, bottom: 9 })
                .border({ width: { bottom: 0.5 }, color: $r('app.color.border') })
              }
            }, (item: TaskItem) => `done-${item.id}-${item.updatedAt}`)
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .padding({ top: 6 })
        }
      }
      .width('100%')
      .height('62%')
      .padding({ left: 18, right: 18, top: 18, bottom: 22 })
      .backgroundColor($r('app.color.glass'))
      .backgroundBlurStyle(BlurStyle.Thin)
      .borderRadius({ topLeft: 20, topRight: 20 })
    }
    .width('100%')
    .height('100%')
  }

  /** 短按「+」的本地 AI 语音胶囊：HarmonyOS 端侧识别，说的话直接解析成待办 */
  @Builder
  VoicePanel() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.scrim'))
        .onClick(() => {
          this.closeVoicePanel();
        })

      Column() {
        // 华为 HarmonyOS 独有的本地 AI 标志（真机官方标识）
        Row() {
          Row() {
            Image($r('app.media.harmony_white'))
              .width(14)
              .height(14)
              .objectFit(ImageFit.Contain)
          }
          .width(22)
          .height(22)
          .borderRadius(6)
          .backgroundColor($r('app.color.accent'))
          .justifyContent(FlexAlign.Center)
          Text('HarmonyOS 本地 AI')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.fg'))
            .margin({ left: 7 })
          Text('端侧识别 · 不上传')
            .fontSize(11)
            .fontColor($r('app.color.muted'))
            .layoutWeight(1)
            .margin({ left: 8 })
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(14)
            .fontColor([$r('app.color.muted')])
            .padding(4)
            .onClick(() => {
              this.closeVoicePanel();
            })
        }
        .width('100%')
        .margin({ bottom: 12 })

        // 三段进度条：阶段0亮1段、阶段1亮2段、阶段2全亮；识别/整理期间跑马灯流光横扫
        Stack() {
          Row({ space: 4 }) {
            Row()
              .layoutWeight(1)
              .height(3)
              .borderRadius(2)
              .backgroundColor($r('app.color.accent'))
            Row()
              .layoutWeight(1)
              .height(3)
              .borderRadius(2)
              .backgroundColor(this.voicePhase >= 1 ? $r('app.color.accent') : $r('app.color.border'))
            Row()
              .layoutWeight(1)
              .height(3)
              .borderRadius(2)
              .backgroundColor(this.voicePhase >= 2 ? $r('app.color.accent') : $r('app.color.border'))
          }
          .width('100%')
          if (this.voicePhase < 2) {
            Row()
              .width('28%')
              .height(3)
              .borderRadius(2)
              .linearGradient({
                angle: 0,
                colors: [['#00FFFFFF', 0], ['#FFFFFFFF', 0.5], ['#00FFFFFF', 1]]
              })
              .translate({ x: this.marqueeOn ? 260 : -80 })
              .animation({ duration: 900, curve: Curve.EaseInOut })
          }
        }
        .width('100%')
        .height(3)
        .clip(true)
        .margin({ bottom: 12 })

        // 状态行：圆点 + 三态文案（正在听 / AI 正在自动整理 / 已整理好）
        Row({ space: 8 }) {
          Row()
            .width(7)
            .height(7)
            .borderRadius(4)
            .backgroundColor($r('app.color.accent'))
          Text(this.voicePhase === 0
            ? '正在听，说出你要做的事…'
            : (this.voicePhase === 1 ? 'AI 正在自动整理…' : '已整理好，确认后创建'))
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.fg'))
            .layoutWeight(1)
          if (this.voiceOrganizing) {
            Text('整理中')
              .fontSize(11)
              .fontColor($r('app.color.accent'))
          }
        }
        .width('100%')
        .margin({ bottom: 10 })

        if (this.voiceState === AsrState.ERROR) {
          Text(this.voiceHint.length > 0 ? this.voiceHint : '识别不可用')
            .fontSize(13)
            .fontColor($r('app.color.danger'))
            .textAlign(TextAlign.Center)
            .width('100%')
            .padding(8)
        } else {
          // 前后对照：识别原话（整理前）
          Column({ space: 4 }) {
            Text('识别原话')
              .fontSize(12)
              .fontColor($r('app.color.muted'))
              .letterSpacing(1)
            Text(this.voiceRaw.length > 0 ? this.voiceRaw : '例如：明天下午交报告，重要紧急')
              .fontSize(13)
              .fontColor($r('app.color.muted'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
              .lineHeight(19)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ top: 9, bottom: 9 })
          .border({ width: { top: 0.5 }, color: $r('app.color.border') })

          // 字段逐行落位：阶段1落标题+象限，阶段2再落日期+重要
          Column() {
            if (this.voicePhase >= 1) {
              Row() {
                Text('待办标题')
                  .fontSize(12)
                  .fontColor($r('app.color.muted'))
                Text(this.voiceText)
                  .fontSize(17)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.fg'))
                  .layoutWeight(1)
                  .textAlign(TextAlign.End)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .width('100%')
              .padding({ top: 7, bottom: 7 })
              .border({ width: { bottom: 0.5 }, color: $r('app.color.border') })

              Row() {
                Text('归入象限')
                  .fontSize(12)
                  .fontColor($r('app.color.muted'))
                Text(this.voiceTargetQuad > 0
                  ? this.quadrantShort(this.voiceTargetQuad) + ' · Q' + this.voiceTargetQuad
                  : '重要不急 · Q2')
                  .fontSize(13)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.quadrantColor(this.voiceTargetQuad))
                  .layoutWeight(1)
                  .textAlign(TextAlign.End)
              }
              .width('100%')
              .padding({ top: 7, bottom: 7 })
              .border({ width: { bottom: 0.5 }, color: $r('app.color.border') })
            }

            if (this.voicePhase >= 2) {
              Row() {
                Text('截止日期')
                  .fontSize(12)
                  .fontColor($r('app.color.muted'))
                Text(this.voiceDue > 0 ? DateUtil.dueLabel(this.voiceDue) : '未设置')
                  .fontSize(13)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.fg'))
                  .layoutWeight(1)
                  .textAlign(TextAlign.End)
              }
              .width('100%')
              .padding({ top: 7, bottom: 7 })
              .border({ width: { bottom: 0.5 }, color: $r('app.color.border') })

              Row() {
                Text('重要标记')
                  .fontSize(12)
                  .fontColor($r('app.color.muted'))
                Text(this.voiceImportant ? '已标记' : '未标记')
                  .fontSize(13)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.voiceImportant ? $r('app.color.danger') : $r('app.color.fg'))
                  .layoutWeight(1)
                  .textAlign(TextAlign.End)
              }
              .width('100%')
              .padding({ top: 7, bottom: 7 })
            }
          }
          .width('100%')
          .border({ width: { top: 0.5 }, color: $r('app.color.border') })
        }

        // 主操作按钮：阶段0 完成识别（手动兜底）/ 阶段1 整理中禁用 / 阶段2 重说+创建
        Row({ space: 8 }) {
          if (this.voicePhase === 0) {
            Text(this.asr.isListening() ? '说完点这里' : '开始说话')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.on_accent'))
              .height(40)
              .width('100%')
              .textAlign(TextAlign.Center)
              .backgroundColor($r('app.color.accent'))
              .borderRadius(20)
              .onClick(() => {
                this.finishVoice();
              })
          } else if (this.voicePhase === 1) {
            Text('AI 正在自动整理…')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.accent'))
              .height(40)
              .width('100%')
              .textAlign(TextAlign.Center)
              .backgroundColor($r('app.color.accent_soft'))
              .borderRadius(20)
          } else {
            Text('重新说')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.fg'))
              .height(40)
              .width('32%')
              .textAlign(TextAlign.Center)
              .backgroundColor($r('app.color.glass'))
              .border({ width: 0.5, color: $r('app.color.border') })
              .borderRadius(20)
              .onClick(() => {
                this.retryVoice();
              })
            Text('创建待办')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.on_accent'))
              .height(40)
              .layoutWeight(1)
              .textAlign(TextAlign.Center)
              .backgroundColor($r('app.color.accent'))
              .borderRadius(20)
              .onClick(() => {
                this.confirmVoice();
              })
          }
        }
        .width('100%')
        .margin({ top: 12 })
      }
      .width('92%')
      .padding({ left: 16, right: 16, top: 12, bottom: 14 })
      .backgroundColor($r('app.color.glass'))
      .backgroundBlurStyle(BlurStyle.Thin)
      .borderRadius(28)
      .shadow({ radius: 18, color: $r('app.color.shadow'), offsetX: 0, offsetY: 6 })
      // 紧贴底部导航栏上方，不再占用半屏
      .margin({ bottom: 72 })
    }
    .width('100%')
    .height('100%')
  }

  /** 设置分组标题：灰色小字，位于卡片外（参考系统设置风格） */
  @Builder
  GroupTitle(text: string) {
    Text(text)
      .fontSize(12)
      .fontColor($r('app.color.muted'))
      .width('100%')
      .margin({ top: 18, bottom: 8 })
  }

  /** 设置卡片内的行分隔线 */
  @Builder
  RowDivider() {
    Divider()
      .strokeWidth(0.5)
      .color($r('app.color.border'))
  }

  /** 设置页操作按钮底色：实色，不启用玻璃模糊 */
  private settingsChipBg(): string {
    return this.isLightAppearance() ? '#FFF2F2F4' : '#FF3A3A3C';
  }

  /** 设置选项 chip：单字为正圆形（40×40），多字为胶囊 */
  @Builder
  OptChip(label: string, selected: boolean) {
    Text(label)
      .fontSize(12)
      .fontColor(selected ? $r('app.color.on_accent') : $r('app.color.fg'))
      .fontWeight(selected ? FontWeight.Medium : FontWeight.Normal)
      .height(40)
      .width(label.length <= 1 ? 40 : undefined)
      .padding(label.length <= 1 ? 0 : { left: 14, right: 14 })
      .textAlign(TextAlign.Center)
      .backgroundColor(selected ? $r('app.color.accent') : $r('app.color.transparent'))
      .borderRadius(20)
  }

  /** 设置页统一操作按钮：同底色同字号（11），危险操作用红字 */
  @Builder
  Chip(label: string, onTap: () => void, danger: boolean) {
    Text(label)
      .fontSize(12)
      .fontColor(danger ? $r('app.color.danger') : $r('app.color.fg'))
      .height(40)
      .padding({ left: 16, right: 16 })
      .textAlign(TextAlign.Center)
      .backgroundColor(this.settingsChipBg())
      .borderRadius(20)
      .onClick(() => {
        onTap();
      })
  }

  @Builder
  HintText(text: string) {
    Text(text)
      .fontSize(10)
      .fontColor($r('app.color.muted'))
      .width('100%')
      .margin({ top: 4 })
  }

  /** 协议/隐私正文段落：标题与正文等宽左对齐，避免文字错位 */
  @Builder
  AgreementSection(title: string, body: string) {
    Column({ space: 8 }) {
      Text(title)
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.fg'))
        .width('100%')
        .textAlign(TextAlign.Start)
      Text(body)
        .fontSize(13)
        .lineHeight(22)
        .fontColor($r('app.color.fg'))
        .width('100%')
        .textAlign(TextAlign.Start)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /** 首启全屏展示用户协议与隐私说明；同意后设置内不再提供查看入口 */
  @Builder
  AgreementPanel() {
    Stack({ alignContent: Alignment.Center }) {
      Column() {
        Text('用户协议与隐私说明')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.fg'))
          .width('100%')
          .textAlign(TextAlign.Start)
        Text('请完整阅读用户协议与隐私说明')
          .fontSize(12)
          .fontColor($r('app.color.muted'))
          .width('100%')
          .textAlign(TextAlign.Start)
          .margin({ top: 4 })

        Scroll() {
          Column({ space: 16 }) {
            Text('在使用 象限待办（下称「本软件」）之前，请仔细阅读并充分理解用户协议与隐私说明。点击「同意并继续」即视为您已阅读、理解并接受全部内容；如不同意，请点击「不同意并退出」，停止使用本软件。')
              .fontSize(13)
              .lineHeight(22)
              .fontColor($r('app.color.fg'))
              .width('100%')
              .textAlign(TextAlign.Start)

            this.AgreementSection('一、软件性质与知识产权',
              '本软件由作者独立开发，源码通过 GitHub（仓库 quadrant-todo）公开，供学习研究与非商业使用；软件的界面设计、图标、文档等内容归作者所有。请在遵循仓库附带许可的前提下使用与分发，不得去除或篡改本软件的版权与来源声明后再分发，不得将本软件用于任何违法违规用途。')

            this.AgreementSection('二、数据与隐私',
              '任务数据默认仅保存在本机数据库中，本软件不会在后台上传您的任何数据。仅当您主动开启「本机日历」功能时，相关数据才会写入系统日历，且可随时在设置中关闭。卸载本软件即清除全部本地数据。')

            this.AgreementSection('三、第三方服务',
              '华为账号仅用于标识本机数据归属；系统日历等功能依赖相应第三方提供的服务，其可用性、准确性与安全性由服务提供方负责，作者对第三方服务的变更或中断不承担责任。')

            this.AgreementSection('四、隐私说明',
              '本应用仅在本机保存您创建的任务、分类与设置，不上传任务内容到任何服务器。除您主动开启的本机日历功能外，本应用不访问其他云服务，也不收集通讯录、位置、相册等非必要信息。')

            this.AgreementSection('五、数据存储与备份',
              '任务数据默认保存在本机数据库（RDB）。设置中的「导出到文件」「从文件恢复」通过系统文件选择器完成，备份文件仅存于您选择的位置；您清除应用数据或卸载应用时，全部本地数据将一并删除。')

            this.AgreementSection('六、免责声明',
              '本软件按「现状」提供，不作出任何形式的担保。因系统故障、误操作、卸载重装或其他原因导致的任务数据丢失或损坏，作者不承担责任；重要数据请通过「导出到文件」定期自行备份。本软件写入系统日历功能在具体设备上的实际表现以真机为准。')

            this.AgreementSection('七、展示方式',
              '本协议与隐私说明仅在首次安装启动时展示一次，点击「同意并继续」后不再重复弹出。卸载应用或清除应用数据后重新安装，将再次展示。')
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 2, right: 2, top: 10, bottom: 10 })
        }
        .layoutWeight(1)
        .scrollBar(BarState.Auto)
        .align(Alignment.Top)
        .margin({ top: 14 })

        Button() {
          Text('同意并继续')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.selectedTextColor())
        }
        .width('100%')
        .height(44)
        .backgroundColor(this.accentSelectedGlass())
        .backgroundBlurStyle(BlurStyle.Thin)
        .onClick(() => {
          this.acceptAgreement();
        })

        Button() {
          Text('不同意并退出')
            .fontSize(15)
            .fontColor($r('app.color.fg'))
        }
        .width('100%')
        .height(44)
        .backgroundColor($r('app.color.glass'))
        .backgroundBlurStyle(BlurStyle.Thin)
        .margin({ top: 10 })
        .onClick(() => {
          this.declineAgreement();
        })
      }
      .width('100%')
      .height('100%')
      .padding(20)
      .backgroundColor($r('app.color.card'))
      .borderRadius(0)
      .shadow({ radius: 24, color: $r('app.color.shadow'), offsetX: 0, offsetY: 8 })
    }
    .width('100%')
    .height('100%')
  }

  /** 设置独立页（四页签第 4 页）：全屏显示，页头 + 分组滚动内容 */
  /** 设置一级分类菜单 */
  @Builder
  SettingsGroupMenu() {
    Column({ space: 12 }) {
      this.SettingsGroupRow(0, '通用', $r('sys.symbol.gearshape'))
      this.SettingsGroupRow(1, '偏好', $r('sys.symbol.square_grid_2x2'))
      this.SettingsGroupRow(2, '同步', $r('sys.symbol.checkmark_circle'))
      this.SettingsGroupRow(3, '关于', $r('sys.symbol.clock'))
    }
    .width('100%')
    .padding({ top: 8 })
  }

  /** 一级分类单行：仅图标 + 名称（副描述已按要求移除） */
  @Builder
  SettingsGroupRow(group: number, title: string, icon: Resource) {
    Row() {
      SymbolGlyph(icon)
        .fontSize(22)
        .fontColor([$r('app.color.fg')])
        .margin({ right: 14 })
      Text(title)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.fg'))
        .layoutWeight(1)
      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(16)
        .fontColor([$r('app.color.muted')])
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 16, bottom: 16 })
    .backgroundColor($r('app.color.glass'))
    .backgroundBlurStyle(BlurStyle.Thin)
    .borderRadius(16)
    .shadow({ radius: 12, color: $r('app.color.shadow'), offsetX: 0, offsetY: 4 })
    .onClick(() => {
      this.settingsGroup = group;
    })
  }

  @Builder
  SettingsView() {
      Column() {
        Row({ space: 8 }) {
          if (this.settingsGroup >= 0) {
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(22)
              .fontColor([$r('app.color.fg')])
              .rotate({ angle: 180 })
              .padding({ left: 16 })
              .onClick(() => {
                this.settingsGroup = -1;
              })
          }
          Text(this.settingsGroupTitle())
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.fg'))
            .layoutWeight(1)
            .padding({ left: 0 })
        }
        .width('100%')
        .padding({ top: 16, bottom: 8 })

        Scroll() {
          Column() {
            if (this.settingsGroup === -1) {
              this.SettingsGroupMenu()
            }

            if (this.settingsGroup === 0) {
            /* ==================== 通用：背景与外观 / 字号 ==================== */
            this.GroupTitle('通用')
            Column() {
              Text('背景与外观')
                .fontSize(14)
                .fontColor($r('app.color.fg'))
                .width('100%')
              Flex({ wrap: FlexWrap.Wrap }) {
                // 主选项 1：系统内置底纹
                Row() {
                  this.OptChip('系统内置底纹', this.settings.bgCustomPath.length === 0)
                }
                .onClick(() => {
                  this.useBuiltinBg();
                })
                .margin({ right: 8, top: 8 })
                // 主选项 2：自定义图片
                Row() {
                  this.OptChip('自定义图片', this.settings.bgCustomPath.length > 0)
                }
                .onClick(() => {
                  this.pickBgImage();
                })
                .margin({ right: 8, top: 8 })
                // 主选项 3：跟随系统自动调整开关
                Row({ space: 8 }) {
                  Text('跟随系统自动调整')
                    .fontSize(12)
                    .fontColor($r('app.color.fg'))
                  Toggle({ type: ToggleType.Switch, isOn: this.settings.colorMode === MODE_SYSTEM })
                    .onChange((isOn: boolean) => {
                      this.toggleFollowSystem(isOn);
                    })
                }
                .height(40)
                .padding({ left: 14, right: 14 })
                .borderRadius(20)
                .margin({ right: 8, top: 8 })
              }
              .width('100%')

              if (this.settings.bgCustomPath.length === 0) {
                Flex({ wrap: FlexWrap.Wrap }) {
                  ForEach(BG_IMAGE_OPTIONS, (opt: SettingOption) => {
                    Row() {
                      this.OptChip(opt.label, this.settings.bgImage === opt.key)
                    }
                    .onClick(() => {
                      this.changeBgImage(opt.key);
                    })
                    .margin({ right: 8, top: 8 })
                  }, (opt: SettingOption) => `bgi-${opt.key}-${this.settings.bgImage === opt.key ? 1 : 0}`)
                }
                .width('100%')
                .margin({ top: 8 })
              } else {
                Row({ space: 8 }) {
                  this.Chip('从相册选择图片…', () => {
                    this.pickBgImage();
                  }, false)
                  this.Chip('恢复默认背景', () => {
                    this.clearBgImage();
                  }, false)
                }
                .width('100%')
                .margin({ top: 8 })
              }

              if (this.settings.colorMode !== MODE_SYSTEM) {
                Flex({ wrap: FlexWrap.Wrap }) {
                  ForEach(COLOR_MODE_OPTIONS, (opt: SettingOption) => {
                    Row() {
                      this.OptChip(opt.label, this.settings.colorMode === opt.key)
                    }
                    .onClick(() => {
                      this.changeColorMode(opt.key);
                    })
                    .margin({ right: 8, top: 8 })
                  }, (opt: SettingOption) => `color-${opt.key}-${this.settings.colorMode === opt.key ? 1 : 0}`)
                }
                .width('100%')
                .margin({ top: 8 })
              }
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 16, bottom: 16 })
            .backgroundColor($r('app.color.glass'))
            .backgroundBlurStyle(BlurStyle.Thin)
            .borderRadius(16)
            .shadow({ radius: 12, color: $r('app.color.shadow'), offsetX: 0, offsetY: 4 })
            .alignItems(HorizontalAlign.Start)

            this.GroupTitle('节日装饰')
            Column() {
              Row() {
                Column({ space: 4 }) {
                  Text('元旦主题')
                    .fontSize(14)
                    .fontColor($r('app.color.fg'))
                  Text('开启后四个页面顶部显示彩灯与「2027」新年装饰')
                    .fontSize(10)
                    .fontColor($r('app.color.muted'))
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                Toggle({ type: ToggleType.Switch, isOn: this.settings.newYearTheme })
                  .selectedColor($r('app.color.danger'))
                  .onChange((isOn: boolean) => {
                    this.toggleNewYear(isOn);
                  })
              }
              .width('100%')
              .padding({ top: 10, bottom: 10 })

            }
            .width('100%')
            .padding({ left: 14, right: 14 })
            .backgroundColor($r('app.color.glass'))
            .backgroundBlurStyle(BlurStyle.Thin)
            .borderRadius(16)
            .shadow({ radius: 12, color: $r('app.color.shadow'), offsetX: 0, offsetY: 4 })
            .alignItems(HorizontalAlign.Start)

            }

            if (this.settingsGroup === 1) {
            /* ==================== 偏好：排序 / 默认象限 / 握姿 / 卡片 / 恢复 ==================== */
            this.GroupTitle('偏好')
            Column() {
              Text('任务排序')
                .fontSize(14)
                .fontColor($r('app.color.fg'))
                .width('100%')
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(SORT_OPTIONS, (opt: SettingOption) => {
                  Row() {
                    this.OptChip(opt.label, this.settings.sortMode === opt.key)
                  }
                  .onClick(() => {
                    this.changeSortMode(opt.key);
                  })
                  .margin({ right: 8, top: 8 })
                }, (opt: SettingOption) => `sort-${opt.key}-${this.settings.sortMode === opt.key ? 1 : 0}`)
              }
              .width('100%')
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 14, bottom: 14 })
            .backgroundColor($r('app.color.glass'))
            .backgroundBlurStyle(BlurStyle.Thin)
            .borderRadius(16)
            .shadow({ radius: 12, color: $r('app.color.shadow'), offsetX: 0, offsetY: 4 })
            .alignItems(HorizontalAlign.Start)

            this.GroupTitle('新建默认象限')
            Column() {
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(QUADRANTS, (meta: QuadrantMeta) => {
                  Row() {
                    this.OptChip(meta.name, this.settings.defaultQuadrant === meta.key)
                  }
                  .onClick(() => {
                    this.changeDefaultQuadrant(meta.key);
                  })
                  .margin({ right: 8, top: 4 })
                }, (meta: QuadrantMeta) => `dq-${meta.key}-${this.settings.defaultQuadrant === meta.key ? 1 : 0}`)
              }
              .width('100%')
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 14 })
            .backgroundColor($r('app.color.glass'))
            .backgroundBlurStyle(BlurStyle.Thin)
            .borderRadius(16)
            .shadow({ radius: 12, color: $r('app.color.shadow'), offsetX: 0, offsetY: 4 })
            .alignItems(HorizontalAlign.Start)

            this.GroupTitle('通知提醒')
            Column() {
              Row() {
                Column({ space: 4 }) {
                  Text('截止日提醒')
                    .fontSize(14)
                    .fontColor($r('app.color.fg'))
                  Text('有截止日的待办在当天 09:00 弹出系统通知')
                    .fontSize(10)
                    .fontColor($r('app.color.muted'))
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                Toggle({ type: ToggleType.Switch, isOn: this.reminderEnabled })
                  .selectedColor($r('app.color.accent'))
                  .onChange((isOn: boolean) => {
                    this.toggleReminder(isOn);
                  })
              }
              .width('100%')
              .padding({ top: 10, bottom: 10 })
              this.HintText('开启需授权「发布提醒」与系统通知，关闭后不再推送')
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .backgroundColor($r('app.color.glass'))
            .backgroundBlurStyle(BlurStyle.Thin)
            .borderRadius(16)
            .shadow({ radius: 12, color: $r('app.color.shadow'), offsetX: 0, offsetY: 4 })
            .alignItems(HorizontalAlign.Start)

            this.GroupTitle('智感握姿')
            Column() {
              Row() {
                Column({ space: 4 }) {
                  Text('新增按钮跟随握持手')
                    .fontSize(14)
                    .fontColor($r('app.color.fg'))
                  Text('左手握持时「+」靠左，右手握持时靠右')
                    .fontSize(10)
                    .fontColor($r('app.color.muted'))
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                Toggle({ type: ToggleType.Switch, isOn: this.handedEnabled })
                  .selectedColor($r('app.color.accent'))
                  .onChange((isOn: boolean) => {
                    this.toggleHanded(isOn);
                  })
              }
              .width('100%')
              .padding({ top: 10, bottom: 10 })
            }
            .width('100%')
            .padding({ left: 14, right: 14 })
            .backgroundColor($r('app.color.glass'))
            .backgroundBlurStyle(BlurStyle.Thin)
            .borderRadius(16)
            .shadow({ radius: 12, color: $r('app.color.shadow'), offsetX: 0, offsetY: 4 })
            .alignItems(HorizontalAlign.Start)

            this.GroupTitle('数据恢复')
            Column() {
              Row() {
                Column({ space: 4 }) {
                  Text('可恢复任务')
                    .fontSize(14)
                    .fontColor($r('app.color.fg'))
                  Text('误完成的待办在这里找回')
                    .fontSize(11)
                    .fontColor($r('app.color.muted'))
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                Text('查看')
                  .fontSize(11)
                  .fontColor($r('app.color.accent'))
                  .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                  .border({ width: 1, color: $r('app.color.border') })
                  .borderRadius(8)
                  .onClick(() => {
                    this.openDone();
                  })
              }
              .width('100%')
              .padding({ top: 13, bottom: 13 })
            }
            .width('100%')
            .padding({ left: 14, right: 14 })
            .backgroundColor($r('app.color.glass'))
            .backgroundBlurStyle(BlurStyle.Thin)
            .borderRadius(16)
            .shadow({ radius: 12, color: $r('app.color.shadow'), offsetX: 0, offsetY: 4 })
            .alignItems(HorizontalAlign.Start)
            }

            if (this.settingsGroup === 2) {
            /* ==================== 同步（备份 / 本机日历 / 清理） ==================== */
            this.GroupTitle('同步 · 文件备份')
            Column() {
              Row({ space: 8 }) {
                this.Chip(this.backupBusy ? '处理中…' : '导出到文件', () => {
                  this.doExportFile();
                }, false)
                this.Chip('从文件恢复', () => {
                  this.doImportFile();
                }, false)
              }
              .width('100%')
              .padding({ top: 12, bottom: 12 })
              Text('导出/导入走系统文件选择器，备份文件保存在本机')
                .fontSize(10)
                .fontColor($r('app.color.muted'))
                .width('100%')
                .padding({ top: 10, bottom: 12 })
            }
            .width('100%')
            .padding({ left: 14, right: 14 })
            .backgroundColor($r('app.color.glass'))
            .backgroundBlurStyle(BlurStyle.Thin)
            .borderRadius(16)
            .shadow({ radius: 12, color: $r('app.color.shadow'), offsetX: 0, offsetY: 4 })
            .alignItems(HorizontalAlign.Start)

            /* ==================== 本机日历（归入同步组） ==================== */
            Row().width('100%').height(8)
            Column() {
              Row() {
                Column() {
                  Text('写入本机日历')
                    .fontSize(14)
                    .fontColor($r('app.color.fg'))
                  Text(this.localCalEnabled ?
                    (this.localCalLast.length > 0 ? `上次同步：${this.localCalLast}` : '等待首次同步')
                    : '带截止日的待办写成全天事件')
                    .fontSize(10)
                    .fontColor($r('app.color.muted'))
                    .margin({ top: 2 })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: this.localCalEnabled })
                  .selectedColor($r('app.color.accent'))
                  .onChange((isOn: boolean) => {
                    this.localCalToggle(isOn);
                  })
              }
              .width('100%')
              .padding({ top: 13, bottom: 13 })

              if (this.localCalEnabled) {
                this.RowDivider()
                Row({ space: 8 }) {
                  this.Chip(this.localCalBusy ? '同步中…' : '立即同步', () => {
                    this.localCalSync(true);
                  }, false)
                  this.Chip('清除事件', () => {
                    this.confirmLocalCalClear();
                  }, true)
                }
                .width('100%')
                .padding({ top: 12, bottom: 12 })
              }
              this.RowDivider()
              Text('带截止日、未完成的任务会以「全天事件」写入系统默认日历账户，完成后自动移除。只操作本应用创建的事件，不会改动你手动添加的日程；首次同步需授予日历读写权限。')
                .fontSize(10)
                .fontColor($r('app.color.muted'))
                .width('100%')
                .padding({ top: 10, bottom: 12 })
            }
            .width('100%')
            .padding({ left: 14, right: 14 })
            .backgroundColor($r('app.color.glass'))
            .backgroundBlurStyle(BlurStyle.Thin)
            .borderRadius(16)
            .shadow({ radius: 12, color: $r('app.color.shadow'), offsetX: 0, offsetY: 4 })
            .alignItems(HorizontalAlign.Start)


            /* ==================== 数据清理（归入同步组） ==================== */
            Row().width('100%').height(8)
            Column() {
              Row({ space: 10 }) {
                this.Chip('清理已完成', () => {
                  this.confirmClearCompleted();
                }, false)
                this.Chip('清空本账号', () => {
                  this.confirmClearAll();
                }, true)
              }
              .width('100%')
              .padding({ top: 12, bottom: 12 })
            }
            .width('100%')
            .padding({ left: 14, right: 14 })
            .backgroundColor($r('app.color.glass'))
            .backgroundBlurStyle(BlurStyle.Thin)
            .borderRadius(16)
            .shadow({ radius: 12, color: $r('app.color.shadow'), offsetX: 0, offsetY: 4 })
            .alignItems(HorizontalAlign.Start)
            }

            if (this.settingsGroup === 3) {
            /* ==================== 关于 ==================== */
            this.GroupTitle('关于')
            Column() {
              /* 版本信息常驻展示，不再折叠 */
              Row() {
                Text('象限待办')
                  .fontSize(14)
                  .fontColor($r('app.color.fg'))
                  .layoutWeight(1)
                Text(`v${APP_VERSION}`)
                  .fontSize(12)
                  .fontColor($r('app.color.muted'))
              }
              .width('100%')
              .padding({ top: 13, bottom: 13 })

              this.RowDivider()

                Row() {
                  Text('应用')
                    .fontSize(14)
                    .fontColor($r('app.color.fg'))
                    .layoutWeight(1)
                  Text('象限待办')
                    .fontSize(12)
                    .fontColor($r('app.color.muted'))
                }
                .width('100%')
                .padding({ top: 13, bottom: 13 })

                this.RowDivider()

                Row() {
                  Text('系统要求')
                    .fontSize(14)
                    .fontColor($r('app.color.fg'))
                    .layoutWeight(1)
                  Text('HarmonyOS 6.0（API 20）+')
                    .fontSize(12)
                    .fontColor($r('app.color.muted'))
                }
                .width('100%')
                .padding({ top: 13, bottom: 13 })

                this.RowDivider()

                Row() {
                  Text('仓库')
                    .fontSize(14)
                    .fontColor($r('app.color.fg'))
                    .layoutWeight(1)
                  Text('github.com/zhiqiuyan/HarmonyTodo')
                    .fontSize(11)
                    .fontColor($r('app.color.muted'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .width('100%')
                .padding({ top: 13, bottom: 13 })
            }
            .width('100%')
            .padding({ left: 14, right: 14 })
            .backgroundColor($r('app.color.glass'))
            .backgroundBlurStyle(BlurStyle.Thin)
            .borderRadius(16)
            .shadow({ radius: 12, color: $r('app.color.shadow'), offsetX: 0, offsetY: 4 })
            .alignItems(HorizontalAlign.Start)
            }

            Text('')
              .width('100%')
              .height(10)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 16, right: 16, bottom: 8 })
      .backgroundColor(this.pageBgColor())
  }

  /**
   * 卡通糖霜雪人：白身红围巾黑礼帽，轻微摇摆。s 为总高，可复用任意尺寸。
   */
  @Builder
  GlyphSnowman(s: number) {
    Stack() {
      Circle({ width: s * 0.64, height: s * 0.64 })
        .fill('#FFFFFF')
        .stroke('#DDE2E9')
        .strokeWidth(1)
        .offset({ y: s * 0.18 })
      Circle({ width: s * 0.46, height: s * 0.46 })
        .fill('#FFFFFF')
        .stroke('#DDE2E9')
        .strokeWidth(1)
        .offset({ y: -s * 0.14 })
      Row()
        .width(s * 0.54)
        .height(s * 0.07)
        .backgroundColor('#2B2F36')
        .borderRadius(s * 0.035)
        .offset({ y: -s * 0.355 })
      Row()
        .width(s * 0.34)
        .height(s * 0.17)
        .backgroundColor('#2B2F36')
        .borderRadius(s * 0.03)
        .offset({ y: -s * 0.46 })
      Circle({ width: s * 0.07, height: s * 0.07 })
        .fill('#2B2F36')
        .offset({ x: -s * 0.09, y: -s * 0.17 })
      Circle({ width: s * 0.07, height: s * 0.07 })
        .fill('#2B2F36')
        .offset({ x: s * 0.09, y: -s * 0.17 })
      Path()
        .commands(`M0 0 L${s * 0.17} ${s * 0.05} L0 ${s * 0.1} Z`)
        .fill('#F5A623')
        .offset({ y: -s * 0.08 })
      Row()
        .width(s * 0.5)
        .height(s * 0.09)
        .backgroundColor('#E8352C')
        .borderRadius(s * 0.045)
        .offset({ y: s * 0.03 })
      Circle({ width: s * 0.06, height: s * 0.06 })
        .fill('#8B5E3C')
        .offset({ y: s * 0.21 })
      Circle({ width: s * 0.06, height: s * 0.06 })
        .fill('#8B5E3C')
        .offset({ y: s * 0.34 })
    }
    .width(s)
    .height(s * 1.1)
    .rotate({ angle: this.snowPhase % 68 < 34 ? -4 : 4, centerX: s / 2, centerY: s * 0.55 })
    .animation({ duration: 1800, curve: Curve.EaseInOut })
  }

  /** 卡通姜饼屋：棕色糖霜屋身、白雪屋顶、暖黄窗，轻微晃动 */
  @Builder
  GlyphGingerHouse(s: number) {
    Stack() {
      Row()
        .width(s * 0.72)
        .height(s * 0.5)
        .backgroundColor('#C98B5A')
        .borderRadius(s * 0.05)
        .offset({ y: s * 0.16 })
      Path()
        .commands(`M0 ${s * 0.26} L${s * 0.45} 0 L${s * 0.9} ${s * 0.26} Z`)
        .fill('#FFFFFF')
        .stroke('#E4E8EE')
        .strokeWidth(1)
        .offset({ y: -s * 0.08 })
      Row()
        .width(s * 0.16)
        .height(s * 0.22)
        .backgroundColor('#7B4B2A')
        .borderRadius({ topLeft: s * 0.07, topRight: s * 0.07 })
        .offset({ y: s * 0.3 })
      Circle({ width: s * 0.11, height: s * 0.11 })
        .fill('#FFE08A')
        .offset({ x: -s * 0.18, y: s * 0.12 })
      Circle({ width: s * 0.11, height: s * 0.11 })
        .fill('#FFE08A')
        .offset({ x: s * 0.18, y: s * 0.12 })
    }
    .width(s)
    .height(s * 0.8)
    .rotate({ angle: this.snowPhase % 76 < 38 ? -3 : 3, centerX: s / 2, centerY: s * 0.45 })
    .animation({ duration: 2000, curve: Curve.EaseInOut })
  }

  /** 卡通冬青：三片绿叶 + 红果，轻轻摆动 */
  @Builder
  GlyphHolly(s: number) {
    Stack() {
      Ellipse({ width: s * 0.52, height: s * 0.22 })
        .fill('#2E7D32')
        .rotate({ angle: -38 })
        .offset({ x: -s * 0.16, y: -s * 0.04 })
      Ellipse({ width: s * 0.52, height: s * 0.22 })
        .fill('#2E7D32')
        .rotate({ angle: 38 })
        .offset({ x: s * 0.16, y: -s * 0.04 })
      Ellipse({ width: s * 0.48, height: s * 0.2 })
        .fill('#388E3C')
        .offset({ y: s * 0.1 })
      Circle({ width: s * 0.17, height: s * 0.17 })
        .fill('#E8352C')
        .offset({ x: -s * 0.11, y: s * 0.08 })
      Circle({ width: s * 0.17, height: s * 0.17 })
        .fill('#E8352C')
        .offset({ x: s * 0.11, y: s * 0.08 })
      Circle({ width: s * 0.15, height: s * 0.15 })
        .fill('#D32F2F')
        .offset({ y: -s * 0.05 })
    }
    .width(s)
    .height(s)
    .rotate({ angle: this.snowPhase % 64 < 32 ? -6 : 6, centerX: s / 2, centerY: s * 0.2 })
    .animation({ duration: 1600, curve: Curve.EaseInOut })
  }

  /** 卡通挂球：金盖红球，轻微摆动 */
  @Builder
  GlyphBauble(s: number) {
    Column({ space: 0 }) {
      Row()
        .width(1)
        .height(s * 0.18)
        .backgroundColor('#B9BDC4')
      Row()
        .width(s * 0.24)
        .height(s * 0.06)
        .backgroundColor('#F5C518')
        .borderRadius(s * 0.02)
      Stack() {
        Circle({ width: s * 0.6, height: s * 0.6 })
          .fill('#E8352C')
          .stroke('#C6281F')
          .strokeWidth(1)
        Circle({ width: s * 0.12, height: s * 0.12 })
          .fill('#FFFFFF')
          .opacity(0.55)
          .offset({ x: -s * 0.14, y: -s * 0.14 })
      }
      .width(s * 0.6)
      .height(s * 0.6)
    }
    .alignItems(HorizontalAlign.Center)
    .rotate({ angle: this.snowPhase % 72 < 36 ? -5 : 5, centerX: s * 0.3, centerY: 0 })
    .animation({ duration: 1900, curve: Curve.EaseInOut })
  }

  /**
   * 单片雪花在本轮下落中的进度（0~1），-1 表示尚未开始或处于空窗期（不显示）。
   * delay 让各片错峰出现；落完一轮后留一段空窗再重头下，形成陆陆续续的持续飘雪。
   */
  private snowT(delay: number): number {
    // 各片速度略有差异（周期 130~170 帧），避免整齐划一
    const fall: number = SNOW_FALL_FRAMES + (delay % 41) - 20;
    const cycle: number = fall + 90; // 下落后空窗约 3.6 秒
    const p: number = this.snowPhase - delay;
    if (p < 0) {
      return -1;
    }
    const within: number = p % cycle;
    if (within >= fall) {
      return -1;
    }
    return within / fall;
  }

  /** 雪花纵向位置：每轮从屏幕上方 20vp 落到屏幕下方 20vp；未开始时藏于屏外 */
  private snowY(delay: number): number {
    const h: number = this.fullScreenHeight > 0 ? this.fullScreenHeight : 800;
    const t: number = this.snowT(delay);
    if (t < 0) {
      return -40;
    }
    return t * (h + 40) - 20;
  }

  /** 雪花横向位置：按屏宽比例分布，轻微飘摆，不会飘出边界 */
  private snowX(pct: number, delay: number): number {
    const w: number = this.screenWidth > 0 ? this.screenWidth : 360;
    const sway: number = 3 * Math.sin(this.snowPhase * 0.06 + delay * 0.13);
    return Math.max(0, Math.min(w - 12, w * pct + sway));
  }

  /** 雪花不透明度：每轮上下两端淡入淡出；尚未开始或空窗期完全透明 */
  private snowOpacity(delay: number, maxOpacity: number): number {
    const t: number = this.snowT(delay);
    if (t < 0) {
      return 0;
    }
    const edge: number = Math.min(t, 1 - t) / 0.12;
    return maxOpacity * Math.max(0, Math.min(1, edge));
  }

  /** 全屏飘雪：铺满整个屏幕宽度与高度，独立浮层不占布局空间、不拦截触摸 */
  @Builder
  SnowLayer() {
    Stack({ alignContent: Alignment.TopStart }) {
      ForEach(SNOW_SEEDS, (seed: number[], idx: number) => {
        Text('❄')
          .fontSize(seed[1])
          .fontColor('#8EC9FF')
          .position({ x: this.snowX(seed[0], seed[2]), y: this.snowY(seed[2]) })
          .opacity(this.snowOpacity(seed[2], seed[3]))
      }, (seed: number[], idx: number) => `snow-${idx}`)
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.None)
  }

  /** 彩灯闪烁：独立 160ms 相位，错开明灭；雪停后仍继续闪 */
  private lightAlpha(i: number): number {
    return Math.floor((this.lightPhase + i * 3) / 4) % 2 === 0 ? 1 : 0.45;
  }

  /** 彩灯串横向可用宽度：整屏减去两端留白 */
  private lightWidth(): number {
    return (this.screenWidth > 0 ? this.screenWidth : 360) - LIGHT_INSET * 2;
  }

  /** 灯泡横向中心：按占比换算成 vp（整宽铺开） */
  private lightX(pct: number): number {
    return LIGHT_INSET + this.lightWidth() * pct / 100;
  }

  /**
   * 铁丝：用 Canvas 按实测宽度画三段二次贝塞尔下垂线。
   * 之前用 Path 组件时坐标空间 / 组件尺寸不一致，真机上只显示一段；Canvas 直接按 vp 坐标落笔，
   * 两端与灯泡位置用同一套 screenWidth 计算，整条线完整贯通。
   */
  private drawLightWire(w: number): void {
    if (w <= LIGHT_INSET * 2) {
      return;
    }
    const c: CanvasRenderingContext2D = this.lightCtx;
    c.clearRect(0, 0, w, 24);
    const left: number = LIGHT_INSET;
    const seg: number = (w - LIGHT_INSET * 2) / 3;
    c.beginPath();
    c.moveTo(left, 3);
    c.quadraticCurveTo(left + seg * 0.5, 17, left + seg, 5);
    c.quadraticCurveTo(left + seg * 1.5, 17, left + seg * 2, 3);
    c.quadraticCurveTo(left + seg * 2.5, 17, left + seg * 3, 5);
    c.strokeStyle = '#9BA1A9';
    c.lineWidth = 1.6;
    c.stroke();
  }

  /**
   * 彩灯串：一条下垂铁丝 + 9 颗灯泡，横跨整宽挂在状态栏下方（页头之前）。
   * 作为独立浮层挂在外层 Stack：不占布局、不改变任何页面的排布；命中测试透传，不挡点击。
   */
  @Builder
  DecorLights() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 铁丝：Canvas 按实测宽度绘制，三段曲线首尾相接，不会再缺一段
      Canvas(this.lightCtx)
        .width('100%')
        .height(24)
        .onReady(() => {
          this.drawLightWire(this.screenWidth);
        })
        .onAreaChange((_: Area, newValue: Area) => {
          this.drawLightWire(Number(newValue.width));
        })

      ForEach(LIGHT_BULBS, (b: number[], idx: number) => {
        // 灯泡：三层同心圆做光晕（不用 shadow，避免出现外接方框），最内层是玻璃泡 + 高光
        Stack({ alignContent: Alignment.TopStart }) {
          Circle({ width: 15, height: 15 })
            .fill(LIGHT_COLORS[idx % 4])
            .opacity(0.12 * this.lightAlpha(idx))
          Circle({ width: 12, height: 12 })
            .fill(LIGHT_COLORS[idx % 4])
            .opacity(0.2 * this.lightAlpha(idx))
            .margin({ left: 1.5, top: 1.5 })
          Circle({ width: 9, height: 9 })
            .fill(LIGHT_COLORS[idx % 4])
            .opacity(this.lightAlpha(idx))
            .margin({ left: 3, top: 3 })
          Circle({ width: 2.4, height: 2.4 })
            .fill('#FFFFFF')
            .opacity(0.8)
            .margin({ left: 5, top: 4.6 })
        }
        .width(15)
        .height(15)
        .position({ x: this.lightX(b[0]) - 7.5, y: b[1] - 3 })
      }, (b: number[], idx: number) => `light-${idx}`)
    }
    .width('100%')
    .height(24)
    .hitTestBehavior(HitTestMode.None)
  }

  /**
   * 时间线页元旦装饰：雪人 + 冬青从首张卡片（四象限统计条）的上沿探出。
   * 三条硬约束：
   * 1) 绝不占空间——容器高度固定 88vp，与「卡片 64 + 上下留白」完全一致，Stack 尺寸仍由卡片决定，
   *    卡片位置、列表高度、胶囊滚动位置都不受影响（之前用 height('100%') 把 Stack 撑满，挤掉了列表）；
   * 2) 在卡片底层——作为 Stack 的第一个子节点先绘制，下半身被卡片压住，上半身从卡片上沿露出来；
   * 3) 不拦截触摸——hitTestBehavior 透传，点击照常落到卡片上。
   * offset.y 为负即「往上顶」：值越小露在卡片上沿之外的部分越多。
   */
  @Builder
  DecorTimeline() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Column() {
        this.GlyphSnowman(40)
      }
      .margin({ right: 14 })
      .offset({ y: -18 })

      Column() {
        this.GlyphHolly(24)
      }
      .margin({ right: 70 })
      .offset({ y: -12 })
    }
    .width('100%')
    .height(88)
    .hitTestBehavior(HitTestMode.None)
  }

  build() {
    // 外层只放背景：不设 inset padding，并扩展到上下安全区，避免状态栏/底部导航条留白。
    Stack({ alignContent: Alignment.TopStart }) {
      // 沙盒绝对路径在 backgroundImage 中不可靠，改用 Image 组件铺底（内置底纹同样走这条路径）。
      if (this.bgPixelMap !== undefined) {
        Image(this.bgPixelMap)
          .width('100%')
          .height(this.fullScreenHeight > 0 ? this.fullScreenHeight : '100%')
          .objectFit(ImageFit.Cover)
          .draggable(false)
      } else if (this.settings.bgCustomPath.length === 0 && this.settings.bgImage > 0) {
        Image(this.pageBgImage())
          .width('100%')
          .height(this.fullScreenHeight > 0 ? this.fullScreenHeight : '100%')
          .objectFit(ImageFit.Cover)
          .draggable(false)
      }
      // 元旦主题：全屏飘雪浮层，放在内容层之下 → 雪花从胶囊、导航栏的玻璃后方飘过，
      // 不占布局空间、不拦截触摸（内容层背景已改为透明，底色统一由最外层铺）
      if (this.settings.newYearTheme && this.snowVisible) {
        this.SnowLayer()
      }

      Stack({ alignContent: Alignment.BottomStart }) {
      Column() {
        if (this.navTab === 0) {
          // 今日：时间轴（新建入口改为底部悬浮加号）
          this.Header()
          if (this.ready) {
            this.Board()
          } else {
            Column() {
              LoadingProgress()
                .width(30)
                .height(30)
                .color($r('app.color.accent'))
            }
            .width('100%')
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
          }
        } else if (this.navTab === 1) {
          // 四象限矩阵
          this.MatrixPage()
        } else if (this.navTab === 2) {
          // 归类：本周负载
          this.WeekPage()
        } else {
          // 设置：独立页
          this.SettingsView()
        }
        if (this.navTab !== 0) {
          this.BottomNav()
        }
      }
      .width('100%')
      .height('100%')

      // 时间线页：导航栏作为底层浮层，列表视口向下延伸，胶囊滚到导航栏背后才淡出消失。
      if (this.navTab === 0) {
        Column() {
          this.BottomNav()
        }
        .width('100%')
      }

      // 新建输入行：贴底浮层，键盘弹起时随键盘上浮（RESIZE 模式）
      if (this.showDock) {
        this.TimelineDock()
      }

      if (this.showEditor) {
        this.FullTaskEditor()
      }

      if (this.showRuler) {
        this.RulerPanel()
      }

      if (this.showDone) {
        this.DonePanel()
      }

      if (this.showVoicePanel) {
        this.VoicePanel()
      }

      if (!this.agreed) {
        this.AgreementPanel()
      }
      }
      .width('100%')
      .height('100%')
      // 键盘弹起时移除 BOTTOM 扩展：否则内容被延伸到键盘区域，
      // 抵消 RESIZE 压缩，导致底部归类键落到键盘下方被遮挡。
      .expandSafeArea([SafeAreaType.SYSTEM],
        this.keyboardVisible ? [SafeAreaEdge.TOP] : [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .padding({ top: this.topInset, bottom: this.keyboardVisible ? 0 : this.bottomInset })

      // 元旦彩灯串：独立浮层直接挂在状态栏下方、页头之上（三个内容页通用）。
      // 不占布局空间、不改动任何页面排布；命中透传，点击照常落到下面的内容上。
      if (this.settings.newYearTheme && this.navTab !== 3 && !this.showEditor && this.agreed) {
        Column() {
          this.DecorLights()
        }
        .width('100%')
        .margin({ top: this.topInset - 6 })
        .hitTestBehavior(HitTestMode.None)
      }

      this.DatePickerSheet()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.pageBgColor())
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
