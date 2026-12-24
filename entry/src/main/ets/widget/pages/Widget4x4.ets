/**
 * 4*4 桌面卡片（中卡片，接近方形）
 * 与 6*4 卡片保持同一套视觉：顶栏为每日一言 + 今日完成；
 * 四象限铺满整卡：每格头部是加粗名称与计数，格内直接列出该象限的任务标题。
 */
let storage4x4: LocalStorage = new LocalStorage();

/** 卡片消息参数：字段显式声明，router 场景全部留空，message 场景填 type/id/q */
interface CardParams4x4 {
  type?: string;
  id?: string;
  q?: string;
}

interface CardAction4x4 {
  action: string;
  abilityName: string;
  params: CardParams4x4;
}

interface WTask4x4 {
  i: number;
  q: number;
  t: string;
  o: boolean;
  d: string;
}

@Entry(storage4x4)
@Component
struct Widget4x4 {
  @LocalStorageProp('accountName') accountName: string = '我';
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
  @LocalStorageProp('quoteText') quoteText: string = '';
  @LocalStorageProp('bgKey') bgKey: number = 0;
  @LocalStorageProp('imgSrc') imgSrc: string = '';

  /** 内置底纹 key → 资源：2 发丝网格 / 3 柔波 / 5 斜纹；0 或其他旧值表示无底纹 */
  private builtinBg(): Resource | undefined {
    if (this.bgKey === 2) return $r('app.media.bg_grid');
    if (this.bgKey === 3) return $r('app.media.bg_wave');
    if (this.bgKey === 5) return $r('app.media.bg_diagonal');
    return undefined;
  }

  /** 卡片不可滚动：顶栏每日一言占去一行高度，每格最多展示 4 条，标题两行完整显示；放不下的整条不显示 */
  private tasksOf(key: number): WTask4x4[] {
    const raw: string = key === 1 ? this.q1Json : key === 2 ? this.q2Json :
      key === 3 ? this.q3Json : this.q4Json;
    try {
      const list: WTask4x4[] = JSON.parse(raw) as WTask4x4[];
      return list.slice(0, 4);
    } catch (err) {
      return [];
    }
  }

  private countOf(key: number): number {
    return key === 1 ? this.q1 : key === 2 ? this.q2 : key === 3 ? this.q3 : this.q4;
  }

  private open(): void {
    const action: CardAction4x4 = {
      action: 'router',
      abilityName: 'EntryAbility',
      params: {}
    };
    postCardAction(this, action);
  }

  /** 勾选完成：postCardAction(message) → EntryFormAbility.onFormEvent */
  private complete(item: WTask4x4): void {
    const action: CardAction4x4 = {
      action: 'message',
      abilityName: 'EntryFormAbility',
      params: { type: 'done', id: `${item.i}`, q: `${item.q}` }
    };
    postCardAction(this, action);
  }

  @Builder
  TaskLine(item: WTask4x4) {
    Row({ space: 2 }) {
      // 视觉圆环 9vp，标题字号同为 9vp；点击热区收窄到 14vp，压缩圆环右侧空白。
      // ArkTS 卡片不支持拖拽，这里只承担“点一下完成”。
      Stack() {
        Stack()
          .width(9)
          .height(9)
          .borderRadius(5)
          .border({ width: 1, color: $r('app.color.border') })
          .margin({ top: 1 })
      }
      .width(14)
      .height(12)
      .alignContent(Alignment.TopStart)
      .onClick(() => {
        this.complete(item);
      })

      // 标题只负责打开应用，避免与左侧“完成”热区抢同一点击。
      // 卡片不可滚动：标题两行完整显示，不用省略号截断；每格条数已限制，保证每条完整。
      Text(item.t)
        .fontSize(9)
        .lineHeight(11)
        .fontColor(item.o ? $r('app.color.danger') : $r('app.color.fg'))
        .opacity(item.o ? 1 : 0.85)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Clip })
        .layoutWeight(1)
        .onClick(() => {
          this.open();
        })
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  Cell(key: number, title: string) {
    Column({ space: 2 }) {
      Row() {
        Text(title)
          .fontSize(9)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(this.countOf(key).toString())
          .fontSize(9)
          .fontWeight(FontWeight.Bold)
          .fontColor(key === 4 ? $r('app.color.muted') : $r('app.color.fg'))
      }
      .width('100%')

      if (this.tasksOf(key).length > 0) {
        Column({ space: 1 }) {
          ForEach(this.tasksOf(key), (item: WTask4x4, idx: number) => {
            this.TaskLine(item)
          }, (item: WTask4x4) => `${key}-${item.i}`)
        }
        .width('100%')
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      } else {
        Column()
          .width('100%')
          .layoutWeight(1)
      }
    }
    .layoutWeight(1)
    .height('100%')
    .padding(6)
    .borderRadius(12)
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
      if (this.imgSrc.length > 0 || this.builtinBg() !== undefined) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor($r('app.color.widget_bg_scrim'))
      }

      Column({ space: 4 }) {
      // 顶栏与 6*4 卡片一致：每日一言 + 今日已完成；窄卡字号略收，保证完整显示
      Row() {
        Text(this.quoteText)
          .fontSize(8)
          .fontColor($r('app.color.muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Text(`已完成 ${this.doneToday}`)
          .fontSize(8)
          .fontColor($r('app.color.fg'))
          .padding({ left: 5, right: 5, top: 2, bottom: 2 })
          .backgroundColor($r('app.color.card'))
          .borderRadius(8)
          .margin({ left: 4 })
      }
      .width('100%')

      Row({ space: 6 }) {
        this.Cell(1, '重要紧急')
        this.Cell(2, '重要不急')
      }
      .width('100%')
      .layoutWeight(1)

      Row({ space: 6 }) {
        this.Cell(3, '紧急不重')
        this.Cell(4, '都不重要')
      }
      .width('100%')
      .layoutWeight(1)
      }
      .width('100%')
      .height('100%')
      .padding(12)
      .onClick(() => {
        this.open();
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.card'))
  }
}
