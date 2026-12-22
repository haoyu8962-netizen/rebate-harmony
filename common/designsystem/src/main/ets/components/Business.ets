import { CouliColors } from '../CouliColors';
import { CouliComponentMetrics, CouliFocus, CouliRadius, CouliSpacing } from '../CouliMetrics';
import { CouliTypography } from '../CouliTypography';
import { CHECKBOX_IMAGE_BADGE_SIZE, couliTouchTarget } from './ControlModels';
import { CouliCheckbox, CouliCheckboxRow } from './Controls';
import { DisclosureRow, ImagePlaceholder, ImagePlaceholderState } from './Display';
import { CouliIcon } from './CouliIcon';
import { CouliTextModifier } from './CouliText';

/**
 * DS-02 新增业务组件（清单 §4）：价格走势、分享选图、分享文案。文案与数据由调用方给；组件不请求服务。
 */

export enum TrendState {
  COLLAPSED = 'collapsed',
  EXPANDED = 'expanded',
  LOADING = 'loading'
}

/** 价格走势里的一个点（分）。 */
export class TrendPoint {
  readonly label: string;
  readonly cents: number;

  constructor(label: string, cents: number) {
    this.label = label;
    this.cents = cents;
  }
}

/**
 * 价格走势（清单 §4 PriceTrendPanel）：折叠行（展开时才由调用方请求）+ 折线（Polyline）+ 文字摘要（读屏读摘要，图形本身装饰）。
 * 无记录显示 emptyText；加载中转圈。
 */
@ComponentV2
export struct PriceTrendPanel {
  @Param title: string = '';
  @Param state: TrendState = TrendState.COLLAPSED;
  @Param points: TrendPoint[] = [];
  @Param summary: string = '';
  @Param currentText: string = '';
  @Param modeText: string = '';
  @Param sourceText: string = '';
  @Param noteText: string = '';
  @Local chartWidth: number = 280;
  @Param emptyText: string = '';
  @Param expandedText: string = '';
  @Param collapsedText: string = '';
  @Event onToggle: (expanded: boolean) => void = (_e: boolean) => {
  };

  private polyline(): number[][] {
    if (this.points.length < 2) {
      return [];
    }
    let min: number = this.points[0].cents;
    let max: number = this.points[0].cents;
    for (const p of this.points) {
      min = Math.min(min, p.cents);
      max = Math.max(max, p.cents);
    }
    const span: number = Math.max(1, max - min);
    const out: number[][] = [];
    // 刻度按自然日绘制。中间缺的日期不补造价格，旧的非日期标签仍按原有的等距方式排。
    const first = Date.parse(this.points[0].label + 'T00:00:00Z');
    const last = Date.parse(this.points[this.points.length - 1].label + 'T00:00:00Z');
    this.points.forEach((p: TrendPoint, i: number) => {
      const day = Date.parse(p.label + 'T00:00:00Z');
      const ratio = last > first && day >= first && day <= last ? (day - first) / (last - first)
        : i / (this.points.length - 1);
      out.push([ratio * this.chartWidth, min === max ? 40 : 8 + (max - p.cents) * 64 / span]);
    });
    return out;
  }

  @Builder
  body() {
    Column({ space: CouliSpacing.space2 }) {
      if (this.state === TrendState.LOADING) {
        LoadingProgress().width(CouliSpacing.space8).height(CouliSpacing.space8).color(CouliColors.textSecondary)
      } else if (this.points.length < 2) {
        Text(this.emptyText)
          .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
      } else {
        if (this.currentText && this.modeText) {
          Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, justifyContent: FlexAlign.SpaceBetween }) {
            Text(this.currentText)
              .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary))
            Text(this.modeText)
              .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
          }
          .width('100%')
        }
        Polyline({ width: this.chartWidth, height: 80 })
          .points(this.polyline())
          .fillOpacity(0)
          .stroke(CouliColors.brandPrimary)
          .strokeWidth(2)
          .strokeLineJoin(LineJoinStyle.Round)
          .accessibilityLevel('no')
        if (this.sourceText) {
          Row() {
            Text(this.points[0].label)
              .attributeModifier(new CouliTextModifier(CouliTypography.caption, CouliColors.textSecondary))
            Blank()
            Text(this.points[this.points.length - 1].label)
              .attributeModifier(new CouliTextModifier(CouliTypography.caption, CouliColors.textSecondary))
          }
          .width('100%')
          .accessibilityLevel('no-hide-descendants')
        }
        Text(this.summary)
          .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
        if (this.sourceText) {
          Text(this.sourceText)
            .attributeModifier(new CouliTextModifier(CouliTypography.caption, CouliColors.textSecondary))
        }
        if (this.noteText) {
          Text(this.noteText)
            .attributeModifier(new CouliTextModifier(CouliTypography.caption, CouliColors.textSecondary))
        }
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ bottom: CouliSpacing.space3 })
    .onAreaChange((_before: Area, area: Area) => {
      const width = area.width as number;
      if (width > 0 && Math.abs(this.chartWidth - width) > 0.5) {
        this.chartWidth = width;
      }
    })
  }

  build() {
    Column() {
      DisclosureRow({
        title: this.title,
        expanded: this.state !== TrendState.COLLAPSED,
        stateText: this.state !== TrendState.COLLAPSED ? this.expandedText : this.collapsedText,
        content: () => {
          this.body()
        },
        onToggle: (e: boolean) => {
          this.onToggle(e);
        }
      })
    }
    .width('100%')
    .padding({ left: CouliSpacing.space4, right: CouliSpacing.space4 })
    .backgroundColor(CouliColors.backgroundSurface)
    .borderRadius(CouliRadius.card)
  }
}

/** 分享选图的列数（清单 §4「4 列方格」）。 */
const SHARE_GRID_COLUMNS: number = 4;

/** 分享选图里的一张图。 */
export class ShareMaterial {
  readonly label: string;
  readonly qr: boolean;
  readonly selected: boolean;
  /** APP-13s：图片来源（本地文件 uri 等）；空串时按原样只画图标与文字占位（组件目录样例不变）。 */
  readonly imageSrc: string;
  /** APP-13s：分享序号（1 起，勾选先后）；0 = 没选。只在 ShareMaterialPicker.showOrder 时显示在选择圈里。 */
  readonly order: number;
  /** APP-13s：图片加载失败（imageSrc 为空时显示失败占位，点格子由调用方重试）。 */
  readonly failed: boolean;

  constructor(label: string, qr: boolean, selected: boolean, imageSrc: string = '', order: number = 0,
    failed: boolean = false) {
    this.label = label;
    this.qr = qr;
    this.selected = selected;
    this.imageSrc = imageSrc;
    this.order = order;
    this.failed = failed;
  }
}

/** 选择圈的直径（与勾选框图片角标同一尺寸，CHECKBOX_IMAGE_BADGE_SIZE）。 */
const ORDER_BADGE_SIZE: number = CHECKBOX_IMAGE_BADGE_SIZE;

/**
 * 带分享序号的选择圈（APP-13s F5：交给系统的图片顺序 = 勾选先后，圈里显示序号 1、2…）：系统 Button（圆形），选中狸橙底 + 白色序号，
 * 未选白色半透明底 + 控件描边；可见 22、命中区扩到 48（与图片角标勾选框同一几何）。读屏：名称 + 已选 / 未选（accessibilitySelected）
 * + 说明（调用方给，如「第 1 张分享」）。系统 Checkbox 的勾画不出数字，所以用按钮承载。
 */
@ComponentV2
export struct ShareOrderBadge {
  @Param order: number = 0;
  @Param selected: boolean = false;
  @Param accessibilityName: string = '';
  @Param accessibilityHint: string = '';
  @Param badgeId: string = '';
  /**
   * 命中区朝格外伸（APP-13s 第 2 轮 H1）：圈放在格子右上角内侧时，48 命中区以圈的左下角为界向右上外溢（左、下只多出 space1），
   * 不盖住格子中部——点格子除圈附近外都打开大图（同 iOS 第 2 轮「命中区以圈心向格外溢出」）。false 时 48 命中区以圈心居中（预览顶栏）。
   */
  @Param outwardHit: boolean = false;
  /** 图还没加载好时不能选：置灰，读屏同步为不可用。 */
  @Param usable: boolean = true;
  @Event onTap: () => void = () => {
  };

  private hitRegion(): Rectangle {
    const hit: number = couliTouchTarget();
    if (this.outwardHit) {
      return { x: -CouliSpacing.space1, y: ORDER_BADGE_SIZE + CouliSpacing.space1 - hit, width: hit, height: hit };
    }
    return { x: -(hit - ORDER_BADGE_SIZE) / 2, y: -(hit - ORDER_BADGE_SIZE) / 2, width: hit, height: hit };
  }

  build() {
    Button({ type: ButtonType.Circle, stateEffect: true }) {
      Text(this.selected && this.order > 0 ? String(this.order) : '')
        .attributeModifier(new CouliTextModifier(CouliTypography.caption, CouliColors.textInverse))
        .focusable(true)
        .accessibilityLevel('no')
    }
    .width(ORDER_BADGE_SIZE)
    .height(ORDER_BADGE_SIZE)
    .padding(0)
    .backgroundColor(this.selected ? CouliColors.controlChecked : CouliColors.backgroundSurface)
    .border({ width: CouliComponentMetrics.controlBorderWidth,
      color: this.selected ? CouliColors.controlChecked : CouliColors.borderControl })
    .responseRegion(this.hitRegion())
    .accessibilityText(this.accessibilityName)
    .accessibilityDescription(this.accessibilityHint)
    .accessibilitySelected(this.selected)
    .focusBox(CouliFocus.box)
    .enabled(this.usable)
    .id(this.badgeId)
    .onClick(() => {
      this.onTap();
    })
  }
}

/**
 * 分享选图（清单 §4 ShareMaterialPicker）：组件库自绘 4 列方格（评审 r1 R1-06：按可用宽度均分四列、超过 4 张自动换行，
 * 不再固定 88 宽单行）；二维码首图在前；每格右上同一个圆形勾选框（图片角标 22，外层 48 命中区最多伸出 8vp 到列间距里，不压相邻格）；
 * 底部「已选 N 张」与保存按钮由调用方给。
 * APP-13s：showOrder 时右上角换成带分享序号的选择圈（ShareOrderBadge）；格子有 imageSrc 时显示图片（加载中 / 失败占位），点格子本身
 * （不是选择圈）回调 onOpen 打开大图；不给 imageSrc / showOrder 时与原来一致（组件目录与 DS-02 设备用例不变）。
 */
@ComponentV2
export struct ShareMaterialPicker {
  @Param materials: ShareMaterial[] = [];
  @Param countText: string = '';
  /** APP-13s：选择圈显示分享序号。 */
  @Param showOrder: boolean = false;
  /** APP-13s：图片加载失败时的占位文字。 */
  @Param failedText: string = '';
  /** APP-13s：格子（打开大图）的读屏说明，如「点按查看大图」。 */
  @Param openHint: string = '';
  /** APP-13s：各格选择圈的读屏说明（如「第 1 张分享」），按格子下标；缺的按空串。 */
  @Param orderHints: string[] = [];
  @Event onToggle: (index: number, selected: boolean) => void = (_i: number, _s: boolean) => {
  };
  /** APP-13s：点格子（不是选择圈）。 */
  @Event onOpen: (index: number) => void = (_i: number) => {
  };

  private tileState(item: ShareMaterial): ImagePlaceholderState {
    if (item.imageSrc.length > 0) {
      return ImagePlaceholderState.SUCCESS;
    }
    return item.failed ? ImagePlaceholderState.ERROR : ImagePlaceholderState.LOADING;
  }

  @Builder
  tile(item: ShareMaterial, index: number) {
    if (this.showOrder) {
      Stack() {
        ImagePlaceholder({
          imageWidth: '100%', imageHeight: '100%', state: this.tileState(item),
          source: item.imageSrc.length > 0 ? item.imageSrc : undefined, errorText: this.failedText
        })
      }
      .width('100%')
      .height('100%')
      .border({ width: CouliComponentMetrics.controlBorderWidth,
        color: item.selected ? CouliColors.controlChecked : CouliColors.borderSubtle })
      .borderRadius(CouliRadius.small)
      .clip(true)
      .clickEffect({ level: ClickEffectLevel.LIGHT })
      .accessibilityGroup(true)
      .accessibilityText(item.label)
      .accessibilityDescription(this.openHint)
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .focusable(true)
      .focusBox(CouliFocus.box)
      .id('share_material_' + index)
      .onClick(() => {
        this.onOpen(index);
      })
    } else {
      Column({ space: CouliSpacing.space1 }) {
        CouliIcon({ name: item.qr ? 'link' : 'image', iconSize: 24, color: CouliColors.textSecondary })
        Text(item.label)
          .attributeModifier(new CouliTextModifier(CouliTypography.caption, CouliColors.textSecondary))
          .maxLines(2)
          .textAlign(TextAlign.Center)
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .backgroundColor(CouliColors.backgroundPlaceholder)
      .border({ width: CouliComponentMetrics.controlBorderWidth,
        color: item.selected ? CouliColors.controlChecked : CouliColors.borderSubtle })
      .borderRadius(CouliRadius.small)
    }
  }

  build() {
    Column({ space: CouliSpacing.space2 }) {
      GridRow({ columns: SHARE_GRID_COLUMNS, gutter: { x: CouliSpacing.space2, y: CouliSpacing.space2 } }) {
        ForEach(this.materials, (item: ShareMaterial, index: number) => {
          GridCol({ span: 1 }) {
            Stack({ alignContent: Alignment.TopEnd }) {
              this.tile(item, index)
              if (this.showOrder) {
                // 第 2 轮 H1：圈在格子右上角内侧（内缩 space1），48 命中区朝右上格外伸，格子中部与左下大半都归「打开大图」。
                ShareOrderBadge({
                  order: item.order,
                  selected: item.selected,
                  accessibilityName: item.label,
                  accessibilityHint: index < this.orderHints.length ? this.orderHints[index] : '',
                  badgeId: 'share_material_badge_' + index,
                  outwardHit: true,
                  usable: item.selected || item.imageSrc.length > 0,
                  onTap: () => {
                    this.onToggle(index, !item.selected);
                  }
                })
                  .margin({ top: CouliSpacing.space1, right: CouliSpacing.space1 })
              } else {
                CouliCheckbox({
                  checked: item.selected,
                  imageBadge: true,
                  accessibilityName: item.label,
                  onChange: (v: boolean) => {
                    this.onToggle(index, v);
                  }
                })
                // 角标贴近右上角：48 命中区向外让出 8（= 列间距），不压相邻格的命中区。
                .margin({ top: -CouliSpacing.space2, right: -CouliSpacing.space2 })
              }
            }
            .width('100%')
            .aspectRatio(1)
          }
        }, (item: ShareMaterial, index: number) => index + item.label + item.selected + '|' + item.order + '|'
          + item.imageSrc + '|' + item.failed)
      }
      .width('100%')
      if (this.countText.length > 0) {
        Text(this.countText)
          .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

/** 分享文案的一项（必选项置灰选中）。 */
export class ShareCopyItem {
  readonly label: string;
  readonly checked: boolean;
  readonly required: boolean;

  constructor(label: string, checked: boolean, required: boolean) {
    this.label = label;
    this.checked = checked;
    this.required = required;
  }
}

/**
 * 分享文案（清单 §4 ShareCopyEditor）：查看（只读文案）、编辑（多行输入由调用方放 CouliTextArea）、改勾选覆盖提示（NoticeBar 由调用方放）；
 * 勾选项用 CouliCheckboxRow，必选项禁用且选中。
 */
@ComponentV2
export struct ShareCopyEditor {
  @Param copy: string = '';
  @Param items: ShareCopyItem[] = [];
  @Param editing: boolean = false;
  @BuilderParam editor: () => void = emptyEditor;
  @BuilderParam notice: () => void = emptyEditor;
  /** APP-13s：编辑中所有勾选项禁用（保持当前勾选显示）。 */
  @Param locked: boolean = false;
  /**
   * APP-13s：重绘勾选行的版本号。系统 Checkbox 点下去先自己翻转；调用方拦下（如改勾选前的覆盖确认被取消）不改数据时，把它加 1 让行按
   * 原值重建，勾选框回到原状态。
   */
  @Param revision: number = 0;
  @Event onToggle: (index: number, checked: boolean) => void = (_i: number, _c: boolean) => {
  };

  build() {
    Column({ space: CouliSpacing.space2 }) {
      this.notice()
      if (this.editing) {
        this.editor()
      } else {
        Text(this.copy)
          .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textPrimary))
          .padding(CouliSpacing.space3)
          .width('100%')
          .backgroundColor(CouliColors.backgroundMuted)
          .borderRadius(CouliRadius.small)
      }
      ForEach(this.items, (item: ShareCopyItem, index: number) => {
        CouliCheckboxRow({
          checked: item.checked || item.required,
          disabled: item.required || this.locked,
          label: item.label,
          onChange: (v: boolean) => {
            this.onToggle(index, v);
          }
        })
      }, (item: ShareCopyItem, index: number) => this.revision + '|' + index + item.label + item.checked + '|' + this.locked)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

@Builder
function emptyEditor() {
}

