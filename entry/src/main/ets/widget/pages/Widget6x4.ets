/**
 * 6*4 桌面卡片（大卡片）
 * 与主界面保持同一套视觉：顶栏为每日一言 + 今日完成；
 * 四象限格 = 象限全名（加粗）+ 数量 + 任务行（勾选框样式），空态留白。
 * （HarmonyOS 卡片尺寸枚举没有 4*6，宽幅档位即 6*4。）
 */
let storage6x4: LocalStorage = new LocalStorage();

/** 卡片消息参数：字段显式声明，router 场景全部留空，message 场景填 type/id/q */
interface CardParams6x4 {
  type?: string;
  id?: string;
  q?: string;
}

interface CardAction6x4 {
  action: string;
  abilityName: string;
  params: CardParams6x4;
}

interface WTask6x4 {
  i: number;
  q: number;
  t: string;
  o: boolean;
  d: string;
}

@Entry(storage6x4)
@Component
struct Widget6x4 {
  @LocalStorageProp('total') total: number = 0;
  @LocalStorageProp('doneToday') doneToday: number = 0;
  @LocalStorageProp('q1') q1: number = 0;
  @LocalStorageProp('q2') q2: number = 0;
  @LocalStorageProp('q3') q3: number = 0;
  @LocalStorageProp('q4') q4: number = 0;
  @LocalStorageProp('q1Json') q1Json: string = '[]';
  @LocalStorageProp('q2Json') q2Json: string = '[]';
  @LocalStorageProp('q3Json') q3Json: string = '[]';
  @LocalStorageProp('q4Json') q4Json: string = '[]';
  @LocalStorageProp('linesPerQ') linesPerQ: number = 3;
  @LocalStorageProp('quoteText') quoteText: string = '';
  @LocalStorageProp('updatedText') updatedText: string = '';
  @LocalStorageProp('bgKey') bgKey: number = 0;
  @LocalStorageProp('imgSrc') imgSrc: string = '';

  /** 内置底纹 key → 资源：2 发丝网格 / 3 柔波 / 5 斜纹；0 或其他旧值表示无底纹 */
  private builtinBg(): Resource | undefined {
    if (this.bgKey === 2) return $r('app.media.bg_grid');
    if (this.bgKey === 3) return $r('app.media.bg_wave');
    if (this.bgKey === 5) return $r('app.media.bg_diagonal');
    return undefined;
  }

  /** 卡片不可滚动：每格最多展示 4 条，标题两行完整显示；放不下的整条不显示，避免最后一条被裁半 */
  private tasksOf(key: number): WTask6x4[] {
    const raw: string = key === 1 ? this.q1Json : key === 2 ? this.q2Json :
      key === 3 ? this.q3Json : this.q4Json;
    try {
      const list: WTask6x4[] = JSON.parse(raw) as WTask6x4[];
      return list.slice(0, 4);
    } catch (err) {
      return [];
    }
  }

  private countOf(key: number): number {
    return key === 1 ? this.q1 : key === 2 ? this.q2 : key === 3 ? this.q3 : this.q4;
  }

  private open(): void {
    const action: CardAction6x4 = {
      action: 'router',
      abilityName: 'EntryAbility',
      params: {}
    };
    postCardAction(this, action);
  }

  /** 卡片内勾选完成：postCardAction message 事件，交 onFormEvent 写库并回推刷新 */
  private complete(item: WTask6x4): void {
    const action: CardAction6x4 = {
      action: 'message',
      abilityName: 'EntryFormAbility',
      params: { type: 'done', id: `${item.i}`, q: `${item.q}` }
    };
    postCardAction(this, action);
  }

  /** 任务行：左侧大热区勾选完成；标题只负责打开应用，避免点击互相抢 */
  @Builder
  TaskLine(item: WTask6x4) {
    Row({ space: 2 }) {
      // 视觉圆环 12vp，标题字号同为 12vp；点击热区收窄到 16vp，压缩右侧空白。
      Stack() {
        Stack() {
          if (item.o) {
            Text('!')
              .fontSize(9)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.danger'))
          }
        }
        .width(11)
        .height(11)
        .borderRadius(6)
        .border({
          width: 1.5,
          color: item.o ? $r('app.color.danger') : $r('app.color.border')
        })
        .margin({ top: 1 })
      }
      .width(15)
      .height(13)
      .alignContent(Alignment.TopStart)
      .onClick(() => {
        this.complete(item);
      })

      // 卡片不可滚动：标题两行完整显示，不用省略号截断；每格条数已限制，保证每条完整。
      Text(item.t)
        .fontSize(11)
        .lineHeight(13)
        .fontColor($r('app.color.fg'))
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Clip })
        .layoutWeight(1)
        .onClick(() => {
          this.open();
        })

      if (item.d.length > 0) {
        Text(item.d)
          .fontSize(9)
          .fontColor(item.o ? $r('app.color.danger') : $r('app.color.muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .flexShrink(0)
          .margin({ left: 2, top: 1 })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  /** 象限格：头部 = 加粗象限全名 + 数量；空态留白，不再显示描述文字 */
  @Builder
  Cell(key: number, title: string) {
    Column() {
      Row() {
        Text(title)
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.fg'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(this.countOf(key).toString())
          .fontSize(10)
          .fontColor($r('app.color.muted'))
      }
      .width('100%')
      .padding({ left: 2, right: 2 })

      if (this.tasksOf(key).length > 0) {
        Column({ space: 1 }) {
          ForEach(this.tasksOf(key), (item: WTask6x4) => {
            this.TaskLine(item)
          }, (item: WTask6x4) => `${key}-${item.i}`)
        }
        .width('100%')
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .margin({ top: 2 })
      } else {
        Column()
          .width('100%')
          .layoutWeight(1)
      }
    }
    .layoutWeight(1)
    .height('100%')
    .padding(6)
    .borderRadius(16)
    .clip(true)
    .backgroundColor(key === 1 ? $r('app.color.q1_bg') : key === 2 ? $r('app.color.q2_bg') :
      key === 3 ? $r('app.color.q3_bg') : $r('app.color.q4_bg'))
  }

  build() {
    Stack() {
      // 背景层：自定义图片（formImages）或内置底纹资源，铺满裁切
      if (this.imgSrc.length > 0) {
        Image(this.imgSrc)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
      } else if (this.builtinBg() !== undefined) {
        Image(this.builtinBg())
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
      }
      // 遮罩：保证前景文字在任意背景上可读（仅在有背景时出现）
      if (this.imgSrc.length > 0 || this.builtinBg() !== undefined) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor($r('app.color.widget_bg_scrim'))
      }

      Column({ space: 4 }) {
      Row() {
        Text(this.quoteText)
          .fontSize(10)
          .fontColor($r('app.color.muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Text(`已完成 ${this.doneToday}`)
          .fontSize(9)
          .fontColor($r('app.color.fg'))
          .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          .backgroundColor($r('app.color.card'))
          .borderRadius(9)
          .margin({ left: 6 })
      }
      .width('100%')

      Row({ space: 6 }) {
        this.Cell(1, '重要紧急')
        this.Cell(2, '重要不紧急')
      }
      .width('100%')
      .layoutWeight(1)

      Row({ space: 6 }) {
        this.Cell(3, '紧急不重要')
        this.Cell(4, '不重要不紧急')
      }
      .width('100%')
      .layoutWeight(1)

      Text(this.updatedText)
        .fontSize(8)
        .fontColor($r('app.color.muted'))
        .opacity(0.7)
        .width('100%')
        .textAlign(TextAlign.End)
      }
      .width('100%')
      .height('100%')
      .padding(8)
      .onClick(() => {
        this.open();
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.card'))
  }
}
