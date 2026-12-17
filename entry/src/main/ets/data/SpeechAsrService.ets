/**
 * 语音识别转文字：借用 HarmonyOS 自身的端侧语音识别能力（Core Speech Kit）。
 *
 * 官方能力出处：
 * - Core Speech Kit / speechRecognizer 开发指导
 *   https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/speechrecognizer-guide
 * - @kit.CoreSpeechKit API 参考
 *   https://developer.huawei.com/consumer/cn/doc/harmonyos-references/hms-ai-speechrecognizer
 *
 * 约束（官网原文）：仅中文普通话、仅离线模型；CreateEngineParams.online 固定为 1 表示离线；
 * startListening 后引擎直接从麦克风采集，无需应用自行写音频流；短语音模式不超过 60s。
 * 识别在设备端完成、数据不上云，个人开发者可用；不支持模拟器，真机使用。
 * 需要 ohos.permission.MICROPHONE，使用时运行时动态申请。
 */
import { speechRecognizer } from '@kit.CoreSpeechKit';
import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0000;
const TAG: string = 'SpeechAsrService';
const MICROPHONE: Permissions = 'ohos.permission.MICROPHONE' as Permissions;

/** 识别状态：idle 空闲 / listening 识别中 / done 已完成 / error 失败 */
export enum AsrState {
  IDLE = 0,
  LISTENING = 1,
  DONE = 2,
  ERROR = 3
}

/** UI 回调集合：把引擎事件转发给页面，避免服务层直接依赖页面状态 */
export interface AsrCallbacks {
  onState: (state: AsrState, text: string) => void;
  /** 说话结束（引擎自动判停或主动 finish）后回传最终整句，页面据此自动进入 AI 整理 */
  onComplete: (finalText: string) => void;
}

export class SpeechAsrService {
  private static instance: SpeechAsrService | null = null;
  private engine: speechRecognizer.SpeechRecognitionEngine | undefined = undefined;
  private sessionId: string = '';
  private callbacks: AsrCallbacks | null = null;
  private listening: boolean = false;
  /** 最近一次识别到的整句（onResult 持续替换），供 onComplete 回传最终结果 */
  private lastText: string = '';
  /** 完成回调去重：主动 finish 与引擎 onComplete 可能先后到达，只放行一次 */
  private completed: boolean = false;

  static getInstance(): SpeechAsrService {
    if (SpeechAsrService.instance === null) {
      SpeechAsrService.instance = new SpeechAsrService();
    }
    return SpeechAsrService.instance as SpeechAsrService;
  }

  isListening(): boolean {
    return this.listening;
  }

  /** 设置事件回调；首次 start 前调用即可 */
  setCallbacks(callbacks: AsrCallbacks): void {
    this.callbacks = callbacks;
  }

  /** 运行时申请麦克风权限；已授权时系统直接返回，不弹窗 */
  private async ensurePermission(context: common.Context): Promise<boolean> {
    try {
      const atManager: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
      const perms: Permissions[] = [MICROPHONE];
      const result = await atManager.requestPermissionsFromUser(context, perms);
      const grants: number[] = result.authResults;
      for (let i = 0; i < grants.length; i++) {
        if (grants[i] !== 0) {
          return false;
        }
      }
      return grants.length > 0;
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'mic permission failed: %{public}s', (err as Error).message);
      return false;
    }
  }

  /** 创建离线引擎（仅一次），设置监听器 */
  private async ensureEngine(): Promise<boolean> {
    if (this.engine !== undefined) {
      return true;
    }
    try {
      // 官方系统热词（sysGeneralLexicon）：提升待办场景高频词识别率，全程有效。
      // 每个 2~20 字符、最多 200 个（官网 d.ts 原文）。
      const hotwords: string[] = [
        '待办', '提醒', '今天', '明天', '后天', '大后天', '今晚', '上午', '下午', '晚上',
        '周一', '周二', '周三', '周四', '周五', '周六', '周日', '下周', '星期',
        '重要', '紧急', '加急', '马上', '立刻', '尽快', '截止', '截止日期',
        '开会', '会议', '报告', '提交', '回复', '联系', '采购', '领取', '上交',
        '客户', '老板', '领导', '文件', '邮件', '电话', '快递', '缴费', '预约'
      ];
      const extra: Record<string, Object> = {
        'locate': 'CN',
        'recognizerMode': 'short',
        'sysGeneralLexicon': hotwords
      };
      const params: speechRecognizer.CreateEngineParams = {
        language: 'zh-CN',
        online: 1,
        extraParams: extra
      };
      this.engine = await speechRecognizer.createEngine(params);
      const listener: speechRecognizer.RecognitionListener = {
        onStart: (sid: string, msg: string): void => {
          hilog.info(DOMAIN, TAG, 'asr onStart: %{public}s', sid);
        },
        onEvent: (sid: string, code: number, msg: string): void => {
          // 语音开始/结束事件，界面状态以 onResult / onComplete 为准
        },
        onResult: (sid: string, result: speechRecognizer.SpeechRecognitionResult): void => {
          // result.result 是截至当前的整句结果，直接替换，不累加
          this.lastText = result.result;
          this.emit(AsrState.LISTENING, result.result);
        },
        onComplete: (sid: string, msg: string): void => {
          // 短语音模式：检测到说话停顿后引擎自动判停，这里就是「说完」的时刻。
          // 页面据此自动进入 AI 整理，无需再点「完成识别」。
          this.listening = false;
          this.sessionId = '';
          this.fireComplete(this.lastText);
        },
        onError: (sid: string, code: number, msg: string): void => {
          this.listening = false;
          this.sessionId = '';
          hilog.warn(DOMAIN, TAG, 'asr onError: %{public}d %{public}s', code, msg);
          this.emit(AsrState.ERROR, '');
        }
      };
      this.engine.setListener(listener);
      return true;
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'createEngine failed: %{public}s', (err as Error).message);
      this.engine = undefined;
      return false;
    }
  }

  private emit(state: AsrState, text: string): void {
    if (this.callbacks !== null) {
      this.callbacks.onState(state, text);
    }
  }

  /** 触发一次完成回调（去重）：主动 finish 与引擎 onComplete 谁先到谁生效 */
  private fireComplete(finalText: string): void {
    if (this.completed) {
      return;
    }
    this.completed = true;
    if (this.callbacks !== null) {
      this.callbacks.onComplete(finalText);
    }
  }

  /**
   * 开始识别：申请权限 → 创建离线引擎 → 启动麦克风识别。
   * @returns 是否成功启动
   */
  async start(context: common.Context): Promise<boolean> {
    if (this.listening) {
      return true;
    }
    const granted: boolean = await this.ensurePermission(context);
    if (!granted) {
      this.emit(AsrState.ERROR, 'no-permission');
      return false;
    }
    const ready: boolean = await this.ensureEngine();
    if (!ready || this.engine === undefined) {
      this.emit(AsrState.ERROR, 'engine-failed');
      return false;
    }
    try {
      // 新一轮识别：清空上一轮的整句与完成标志
      this.lastText = '';
      this.completed = false;
      // 会话 id 只用字母、数字、下划线、连字符
      this.sessionId = 'asr_' + Date.now().toString();
      const audio: speechRecognizer.AudioInfo = {
        audioType: 'pcm',
        sampleRate: 16000,
        soundChannel: 1,
        sampleBit: 16
      };
      const extra: Record<string, Object> = {
        'recognitionMode': 0,
        'maxAudioDuration': 30000
      };
      const params: speechRecognizer.StartParams = {
        sessionId: this.sessionId,
        audioInfo: audio,
        extraParams: extra
      };
      this.engine.startListening(params);
      this.listening = true;
      this.emit(AsrState.LISTENING, '');
      return true;
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'startListening failed: %{public}s', (err as Error).message);
      this.listening = false;
      this.emit(AsrState.ERROR, '');
      return false;
    }
  }

  /**
   * 主动结束识别（手动兜底）：通知引擎收尾，并立即用当前整句触发一次完成回调。
   * 之后引擎即便再回 onComplete，也会被 completed 去重挡掉。
   */
  finish(finalText: string): void {
    if (this.engine !== undefined && this.listening && this.sessionId.length > 0) {
      try {
        this.engine.finish(this.sessionId);
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'finish failed: %{public}s', (err as Error).message);
      }
    }
    this.listening = false;
    this.sessionId = '';
    const text: string = finalText.length > 0 ? finalText : this.lastText;
    this.fireComplete(text);
  }

  /** 取消当前识别（不清空已显示文字），用于关闭面板 */
  cancel(): void {
    if (this.engine !== undefined && this.sessionId.length > 0) {
      try {
        this.engine.cancel(this.sessionId);
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'cancel failed: %{public}s', (err as Error).message);
      }
    }
    this.listening = false;
    this.sessionId = '';
  }

  /** 释放引擎；应用退出或不再使用时调用 */
  shutdown(): void {
    this.cancel();
    if (this.engine !== undefined) {
      try {
        this.engine.shutdown();
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'shutdown failed: %{public}s', (err as Error).message);
      }
      this.engine = undefined;
    }
  }
}
