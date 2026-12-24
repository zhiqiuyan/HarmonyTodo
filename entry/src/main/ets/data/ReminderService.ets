import { reminderAgentManager } from '@kit.BackgroundTasksKit';
import { notificationManager } from '@kit.NotificationKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { preferences } from '@kit.ArkData';
import { TaskItem } from '../model/TaskItem';

const DOMAIN: number = 0x0000;
const TAG: string = 'QuadrantTodoReminder';

const PREF_NAME: string = 'quadrant_todo_reminder';
/** 提醒映射表（序列化为 JSON 数组存储） */
const KEY_MAP: string = 'reminder_map';
/** 提醒总开关 */
const KEY_ENABLED: string = 'reminder_enabled';
/** 截止日提醒时间：当天 09:00 */
const REMIND_HOUR: number = 9;
const REMIND_MINUTE: number = 0;

/**
 * 单条提醒映射：taskId + 系统提醒 id + 发布时的截止日。
 * 用数组而非 Record，规避 ArkTS 的索引签名与 delete 限制。
 */
class ReminderEntry {
  taskId: number = 0;
  reminderId: number = 0;
  dueAt: number = 0;

  constructor(taskId: number, reminderId: number, dueAt: number) {
    this.taskId = taskId;
    this.reminderId = reminderId;
    this.dueAt = dueAt;
  }
}

/**
 * 截止日系统提醒（reminderAgentManager）。
 *
 * 设计：
 * - 每条「未完成 + 有截止日」任务发布一条 REMINDER_TYPE_CALENDAR 提醒，时间 = 截止日 09:00；
 * - notificationId = taskId，保证同一任务重复发布时系统覆盖旧的、不产生多条；
 * - preferences 记录 taskId → reminderId，用于精确 cancel（完成 / 删除 / 改期 / 关闭）；
 * - 对账式同步：syncAll() 让系统提醒集合始终等于「需提醒任务集合」。
 *
 * 官方出处（本地 DevEco SDK 类型声明，均 @since ≤ 20，兼容工程 API 20）：
 * - @ohos.reminderAgentManager.d.ts：publishReminder(req): Promise<number> @since 9，
 *   cancelReminder(id): Promise<void> @since 9，ReminderRequestCalendar @since 9，
 *   LocalDateTime{year,month,day,hour,minute,second} @since 9；
 * - 权限 ohos.permission.PUBLISH_AGENT_REMINDER，发布前须 requestEnableNotification。
 */
export class ReminderService {
  private static store: preferences.Preferences | undefined = undefined;
  private static enabled: boolean = true;
  private static loaded: boolean = false;

  static async init(context: common.Context): Promise<void> {
    if (ReminderService.loaded) {
      return;
    }
    try {
      const options: preferences.Options = { name: PREF_NAME };
      ReminderService.store = await preferences.getPreferences(context, options);
      ReminderService.enabled = ReminderService.store.getSync(KEY_ENABLED, true) as boolean;
      ReminderService.loaded = true;
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'init failed: %{public}s', (err as Error).message);
    }
  }

  static isEnabled(): boolean {
    return ReminderService.enabled;
  }

  static async setEnabled(on: boolean): Promise<void> {
    ReminderService.enabled = on;
    try {
      await ReminderService.store?.put(KEY_ENABLED, on);
      await ReminderService.store?.flush();
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'setEnabled failed: %{public}s', (err as Error).message);
    }
  }

  private static loadMap(): ReminderEntry[] {
    try {
      const raw: preferences.ValueType | undefined = ReminderService.store?.getSync(KEY_MAP, '[]');
      if (typeof raw === 'string' && raw.length > 0) {
        return JSON.parse(raw) as ReminderEntry[];
      }
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'loadMap failed: %{public}s', (err as Error).message);
    }
    return [];
  }

  private static async saveMap(list: ReminderEntry[]): Promise<void> {
    try {
      await ReminderService.store?.put(KEY_MAP, JSON.stringify(list));
      await ReminderService.store?.flush();
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'saveMap failed: %{public}s', (err as Error).message);
    }
  }

  private static findEntry(list: ReminderEntry[], taskId: number): ReminderEntry | undefined {
    for (let i = 0; i < list.length; i++) {
      if (list[i].taskId === taskId) {
        return list[i];
      }
    }
    return undefined;
  }

  private static removeEntry(list: ReminderEntry[], taskId: number): void {
    for (let i = list.length - 1; i >= 0; i--) {
      if (list[i].taskId === taskId) {
        list.splice(i, 1);
      }
    }
  }

  /** 请求通知权限（发布提醒的前置条件），失败不阻断其他功能 */
  static async ensureNotification(): Promise<boolean> {
    try {
      const enabled: boolean = await notificationManager.isNotificationEnabled();
      if (enabled) {
        return true;
      }
      await notificationManager.requestEnableNotification();
      return await notificationManager.isNotificationEnabled();
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'ensureNotification failed: %{public}s', (err as Error).message);
      return false;
    }
  }

  /** 构造日历型提醒：截止日 09:00，点击跳转到应用 */
  private static buildRequest(task: TaskItem): reminderAgentManager.ReminderRequestCalendar {
    const d: Date = new Date(task.dueAt);
    const request: reminderAgentManager.ReminderRequestCalendar = {
      reminderType: reminderAgentManager.ReminderType.REMINDER_TYPE_CALENDAR,
      dateTime: {
        year: d.getFullYear(),
        month: d.getMonth() + 1,
        day: d.getDate(),
        hour: REMIND_HOUR,
        minute: REMIND_MINUTE,
        second: 0
      },
      title: '象限待办 · 截止提醒',
      content: task.title,
      // taskId 派生 notificationId：同一任务重复发布时系统覆盖旧的，避免多条提醒
      notificationId: task.id,
      ringDuration: 5,
      snoozeTimes: 0,
      tapDismissed: true,
      wantAgent: {
        pkgName: 'com.zhiqiuyan.todo',
        abilityName: 'EntryAbility'
      }
    };
    return request;
  }

  /** 发布或更新一条提醒，返回系统提醒 id（失败返回 0） */
  static async publish(task: TaskItem): Promise<number> {
    if (!ReminderService.enabled || task.dueAt <= 0 || task.completed) {
      return 0;
    }
    const granted: boolean = await ReminderService.ensureNotification();
    if (!granted) {
      return 0;
    }
    try {
      const id: number = await reminderAgentManager.publishReminder(ReminderService.buildRequest(task));
      const list: ReminderEntry[] = ReminderService.loadMap();
      ReminderService.removeEntry(list, task.id);
      list.push(new ReminderEntry(task.id, id, task.dueAt));
      await ReminderService.saveMap(list);
      return id;
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'publish task %{public}d failed: %{public}s',
        task.id, (err as Error).message);
      return 0;
    }
  }

  /** 取消指定任务的提醒（完成 / 删除 / 关闭时） */
  static async cancel(taskId: number): Promise<void> {
    const list: ReminderEntry[] = ReminderService.loadMap();
    const entry: ReminderEntry | undefined = ReminderService.findEntry(list, taskId);
    if (entry === undefined) {
      return;
    }
    try {
      await reminderAgentManager.cancelReminder(entry.reminderId);
    } catch (err) {
      // 提醒已过期或已被系统清理：视为已取消
      hilog.info(DOMAIN, TAG, 'cancel reminder %{public}d: %{public}s',
        entry.reminderId, (err as Error).message);
    }
    ReminderService.removeEntry(list, taskId);
    await ReminderService.saveMap(list);
  }

  /**
   * 全量对账：让系统提醒集合等于「未完成 + 有截止日」任务集合。
   * - 新任务（无映射）→ 发布；
   * - 截止日变更 → 取消旧的并重发覆盖；
   * - 已完成 / 已删除 / 已清空截止日 → 取消。
   */
  static async syncAll(tasks: TaskItem[]): Promise<void> {
    if (!ReminderService.loaded) {
      return;
    }
    const list: ReminderEntry[] = ReminderService.loadMap();
    const need: TaskItem[] = [];
    for (let i = 0; i < tasks.length; i++) {
      const t: TaskItem = tasks[i];
      if (t.dueAt > 0 && !t.completed) {
        need.push(t);
      }
    }
    const needIds: Set<number> = new Set<number>();
    for (let i = 0; i < need.length; i++) {
      needIds.add(need[i].id);
    }
    // 取消：已完成 / 已删除 / 已清空截止日 / 关闭总开关
    for (let i = list.length - 1; i >= 0; i--) {
      const entry: ReminderEntry = list[i];
      if (!ReminderService.enabled || !needIds.has(entry.taskId)) {
        try {
          await reminderAgentManager.cancelReminder(entry.reminderId);
        } catch (err) {
          hilog.info(DOMAIN, TAG, 'cancel stale reminder failed: %{public}s', (err as Error).message);
        }
        list.splice(i, 1);
      }
    }
    await ReminderService.saveMap(list);
    if (!ReminderService.enabled) {
      return;
    }
    // 发布：需提醒但尚无映射、或截止日已变更的任务
    for (let i = 0; i < need.length; i++) {
      const task: TaskItem = need[i];
      const entry: ReminderEntry | undefined = ReminderService.findEntry(list, task.id);
      if (entry === undefined) {
        await ReminderService.publish(task);
      } else if (entry.dueAt !== task.dueAt) {
        try {
          await reminderAgentManager.cancelReminder(entry.reminderId);
        } catch (err) {
          hilog.info(DOMAIN, TAG, 'cancel outdated reminder failed: %{public}s', (err as Error).message);
        }
        ReminderService.removeEntry(list, task.id);
        await ReminderService.saveMap(list);
        await ReminderService.publish(task);
      }
    }
  }

  /** 关闭总开关：取消全部提醒 */
  static async disableAll(): Promise<void> {
    await ReminderService.setEnabled(false);
    await ReminderService.syncAll([]);
  }
}
