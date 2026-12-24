/**
 * 一句话创建待办：把自然语言解析成结构化待办字段。
 *
 * 官方能力出处：
 * - Natural Language Kit / 实体抽取 textProcessing.getEntity
 *   https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/natural-language-getentity/
 * - @kit.NaturalLanguageKit API 参考（Entity.text / Entity.charOffset / EntityType.DATETIME）
 *   https://developer.huawei.com/consumer/cn/doc/harmonyos-references/natural-language-text-processing-api
 *
 * 约束（官方原文）：仅中国境内、不支持模拟器、文本不超过 1000 字符、个人开发者可用且无需权限。
 * 因此这里只依赖 d.ts 明确给出的 text / charOffset / type 三个字段；
 * jsonObject 的内部结构官网未公开，不写入代码。AI 不可用时全部走本地确定性规则兜底。
 */
import { textProcessing, EntityType } from '@kit.NaturalLanguageKit';
import { DateUtil } from '../common/DateUtil';
import { Q1, Q2, Q3 } from '../model/TaskItem';

/** 解析结果。字段与 TaskRepository.insert 的参数一一对应。 */
export class ParsedTask {
  title: string = '';
  quadrant: number = Q2;
  dueAt: number = 0;
  important: boolean = false;
  /** 是否识别到明确日期 */
  hasDate: boolean = false;
  /** 文本中是否出现明确的「重要/紧急」信号；为 false 时由调用方回落到用户设置的默认象限 */
  hasQuadrantSignal: boolean = false;
  /** 识别来源：ai=官方实体抽取命中；local=本地规则兜底 */
  source: string = 'local';
}

/** 待剔除的时间片段（按原句字符位置） */
class Hit {
  start: number = 0;
  len: number = 0;
}

/** 中文星期字到数字的映射；周日按 7 处理 */
function weekdayOf(ch: string): number {
  if (ch === '一' || ch === '1') {
    return 1;
  }
  if (ch === '二' || ch === '2') {
    return 2;
  }
  if (ch === '三' || ch === '3') {
    return 3;
  }
  if (ch === '四' || ch === '4') {
    return 4;
  }
  if (ch === '五' || ch === '5') {
    return 5;
  }
  if (ch === '六' || ch === '6') {
    return 6;
  }
  return 7;
}

export class SmartAddService {
  /** 主入口：解析一句话，任何异常都不外抛，保证新建流程不被 AI 阻断。 */
  static async parse(raw: string): Promise<ParsedTask> {
    const result: ParsedTask = new ParsedTask();
    const text: string = raw.trim();
    if (text.length === 0) {
      return result;
    }

    // 1) 官方实体抽取：只取日期时间，拿到原文与字符位置
    const hits: Hit[] = [];
    let recognized: string = '';
    try {
      const entities: textProcessing.Entity[] = await textProcessing.getEntity(
        text, { entityTypes: [EntityType.DATETIME] });
      for (let i = 0; i < entities.length; i++) {
        const e: textProcessing.Entity = entities[i];
        if (e.type !== EntityType.DATETIME || e.text.length === 0) {
          continue;
        }
        const hit: Hit = new Hit();
        hit.start = e.charOffset;
        hit.len = e.text.length;
        hits.push(hit);
        if (recognized.length === 0) {
          const d: number = SmartAddService.dueFromText(e.text);
          if (d > 0) {
            recognized = e.text;
            result.dueAt = d;
          }
        }
      }
      if (hits.length > 0) {
        result.source = 'ai';
      }
    } catch (err) {
      // 境外 / 服务异常 / 模拟器：静默降级到本地规则
      hits.length = 0;
    }

    // 2) 本地兜底：AI 未给出日期时，扫描整句识别常见中文日期。
    //    同时记录日期片段位置，供标题剔除——否则本地识别的日期会残留在标题里。
    if (result.dueAt === 0) {
      result.dueAt = SmartAddService.dueFromText(text);
      if (result.dueAt > 0) {
        recognized = '';
        const localHit: Hit = SmartAddService.localDateHit(text);
        if (localHit.len > 0) {
          hits.push(localHit);
        }
      }
    }
    result.hasDate = result.dueAt > 0;

    // 3) 标题：剔除时间片段；若 AI 命中但换算失败，则按实体原文长度兜底剔除
    let clean: string = text;
    if (recognized.length > 0) {
      const idx: number = clean.indexOf(recognized);
      if (idx >= 0) {
        clean = clean.substring(0, idx) + clean.substring(idx + recognized.length);
      }
    } else {
      hits.sort((a: Hit, b: Hit) => b.start - a.start);
      for (let i = 0; i < hits.length; i++) {
        const h: Hit = hits[i];
        if (h.start >= 0 && h.start + h.len <= clean.length) {
          clean = clean.substring(0, h.start) + clean.substring(h.start + h.len);
        }
      }
    }
    result.title = SmartAddService.cleanTitle(clean, text);

    // 4) 象限与重要标记：收紧关键词，避免"客户/老板"等主体词、单字"急"造成误判。
    //    判据：重要信号用程度词；紧急信号用时限/紧迫词；日期词(明天/周三)本身不判紧急。
    //    用户仍可随后手点象限键覆盖，故这里只做高置信度判断。
    const important: boolean = SmartAddService.containsAny(
      text, ['重要', '必须', '务必', '关键', '重点', '核心', '重中之重', 'deadline', 'Deadline', '截止日期']);
    const urgent: boolean = SmartAddService.containsAny(
      text, ['紧急', '马上', '立刻', '立即', '尽快', '火速', '赶紧', '今天内', '今天下班前', '下班前', '来不及', '加急']);
    result.important = important;
    result.hasQuadrantSignal = important || urgent;
    if (important && urgent) {
      result.quadrant = Q1; // 重要且紧急 -> Q1
    } else if (important) {
      result.quadrant = Q2; // 重要不紧急 -> Q2（与现有新建默认一致）
    } else if (urgent) {
      result.quadrant = Q3; // 紧急不重要 -> Q3
    } else {
      result.quadrant = Q2; // 无明确信号 -> 主战场 Q2
    }
    return result;
  }

  /**
   * 清理标题：剥离语音转写常见的口语填充词、引导语与时间残留，只留下待办本身。
   * 分步按顺序执行，每步都去首尾标点，避免上一步删除后暴露出新标点。
   */
  private static cleanTitle(clean: string, fallback: string): string {
    const PUNCT: string = '^[，,。、：:；;！!？?\\s]+|[，,。、：:；;！!？?\\s]+$';
    let t: string = clean.trim();
    t = t.replace(new RegExp(PUNCT, 'g'), '');

    // 1) 句首口语引导语（长词在前，避免"帮我记一下"被"帮我"先削掉）
    const LEADS: string[] = [
      '那个', '这个', '就是说', '然后就是', '然后', '话说', '呃', '嗯', '哦', '啊',
      '帮我记一下', '帮我记下', '帮我记', '帮我', '提醒我', '记一下', '记下', '我要', '我需要',
      '我想', '记得', '安排', '计划', '需要', '要', '在', '于', '把', '给'
    ];
    let again: boolean = true;
    while (again) {
      again = false;
      for (let i = 0; i < LEADS.length; i++) {
        if (t.startsWith(LEADS[i])) {
          t = t.substring(LEADS[i].length).replace(new RegExp(PUNCT, 'g'), '');
          again = true;
          break;
        }
      }
    }

    // 2) 句中/句尾残留的时间修饰与语气词
    t = t.replace(/(上午|下午|早上|晚上|中午)的那?/g, '');
    t = t.replace(/(之前|以前|的时候|的话|一下|一个)(?=[，,。、：:；;！!？?\s]|$)/g, '');
    t = t.replace(/(吧|呢|啊|哦|嘛|哈|呀|了)(?=[，,。、：:；;！!？?\s]|$)/g, '');
    t = t.replace(new RegExp(PUNCT, 'g'), '');

    if (t.length === 0) {
      t = fallback.trim();
    }
    return t.length > 100 ? t.substring(0, 100) : t;
  }

  /**
   * 本地兜底命中日期时，返回该日期片段在整句中的字符位置与长度，供标题剔除。
   * 只匹配 dueFromText 支持的确定性表达，按最长优先，避免"明天"先命中导致"明天下午"残留。
   */
  private static localDateHit(text: string): Hit {
    const hit: Hit = new Hit();
    const PATTERNS: string[] = [
      '大后天', '后天', '明天下午', '明天上午', '明天晚上', '明天', '明日',
      '今天下午', '今天上午', '今天晚上', '今晚', '今天', '今日',
      '下周一', '下周二', '下周三', '下周四', '下周五', '下周六', '下周日',
      '星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日',
      '周一', '周二', '周三', '周四', '周五', '周六', '周日'
    ];
    for (let i = 0; i < PATTERNS.length; i++) {
      const idx: number = text.indexOf(PATTERNS[i]);
      if (idx >= 0) {
        hit.start = idx;
        hit.len = PATTERNS[i].length;
        return hit;
      }
    }
    // X月X日 / X月X号 / X号 / M/D
    const m: RegExpMatchArray | null = text.match(/(\d{1,2}月\d{1,2}[日号]|\d{1,2}[日号]|\d{1,2}[\/\-]\d{1,2})/);
    if (m !== null && m.index !== undefined) {
      hit.start = m.index;
      hit.len = m[0].length;
    }
    return hit;
  }

  private static containsAny(text: string, words: string[]): boolean {
    for (let i = 0; i < words.length; i++) {
      if (text.includes(words[i])) {
        return true;
      }
    }
    return false;
  }

  /**
   * 中文日期 -> 当天 00:00 时间戳。只做日粒度，与 DateUtil / 日历 / ICS 的既有语义一致。
   * 不解析时分秒：待办截止日以「日」为单位，避免逾期判断被时刻干扰。
   */
  static dueFromText(raw: string): number {
    const s: string = raw.replace(/\s+/g, '');
    if (s.length === 0) {
      return 0;
    }

    if (s.includes('大后天')) {
      return DateUtil.dayOffset(3);
    }
    if (s.includes('后天')) {
      return DateUtil.dayOffset(2);
    }
    if (s.includes('明天') || s.includes('明日')) {
      return DateUtil.dayOffset(1);
    }
    if (s.includes('今天') || s.includes('今日') || s.includes('今晚') ||
        s.includes('今早') || s.includes('今下午')) {
      return DateUtil.dayOffset(0);
    }

    // 下周X / 下星期X：以本周一为基准 +7 天
    const nextWeek: RegExpMatchArray | null = s.match(/下(?:周|星期)([一二三四五六日天1-7])/);
    if (nextWeek !== null) {
      const target: number = weekdayOf(nextWeek[1]);
      const now: Date = new Date(DateUtil.todayStart());
      const dow: number = now.getDay();
      const mondayOffset: number = dow === 0 ? -6 : 1 - dow;
      return DateUtil.dayOffset(mondayOffset + 7 + target - 1);
    }

    // 周X / 星期X：取最近的未来那一天（含今天）
    const thisWeek: RegExpMatchArray | null = s.match(/(?:周|星期)([一二三四五六日天1-7])/);
    if (thisWeek !== null) {
      const target: number = weekdayOf(thisWeek[1]);
      const now: Date = new Date(DateUtil.todayStart());
      const dow: number = now.getDay() === 0 ? 7 : now.getDay();
      let delta: number = target - dow;
      if (delta < 0) {
        delta += 7;
      }
      return DateUtil.dayOffset(delta);
    }

    // X月X日 / X月X号
    const md: RegExpMatchArray | null = s.match(/(\d{1,2})月(\d{1,2})[日号]/);
    if (md !== null) {
      const month: number = Number.parseInt(md[1]);
      const day: number = Number.parseInt(md[2]);
      if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
        const d: Date = new Date(DateUtil.todayStart());
        d.setMonth(month - 1);
        d.setDate(day);
        d.setHours(0, 0, 0, 0);
        if (d.getTime() < DateUtil.todayStart()) {
          d.setFullYear(d.getFullYear() + 1);
        }
        return d.getTime();
      }
    }

    // X号（本月，已过则顺延次月）
    const dayOnly: RegExpMatchArray | null = s.match(/(\d{1,2})[日号](?:之前|前|当天)?$/);
    if (dayOnly !== null) {
      const day: number = Number.parseInt(dayOnly[1]);
      if (day >= 1 && day <= 31) {
        const d: Date = new Date(DateUtil.todayStart());
        d.setDate(day);
        if (d.getTime() < DateUtil.todayStart()) {
          d.setMonth(d.getMonth() + 1);
        }
        return d.getTime();
      }
    }

    // M/D 或 M-D
    const slash: RegExpMatchArray | null = s.match(/(\d{1,2})[\/\-](\d{1,2})/);
    if (slash !== null) {
      const month: number = Number.parseInt(slash[1]);
      const day: number = Number.parseInt(slash[2]);
      if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
        const d: Date = new Date(DateUtil.todayStart());
        d.setMonth(month - 1);
        d.setDate(day);
        d.setHours(0, 0, 0, 0);
        if (d.getTime() < DateUtil.todayStart()) {
          d.setFullYear(d.getFullYear() + 1);
        }
        return d.getTime();
      }
    }
    return 0;
  }
}
