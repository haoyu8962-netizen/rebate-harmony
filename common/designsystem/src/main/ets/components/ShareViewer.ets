import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { CouliColors } from '../CouliColors';
import { CouliComponentMetrics, CouliFocus, CouliSpacing } from '../CouliMetrics';
import { CouliTypography } from '../CouliTypography';
import { ShareViewerLayout } from '../logic/ShareViewerLayout';
import { CHECKBOX_IMAGE_BADGE_SIZE, couliTouchTarget } from './ControlModels';
import { CouliIcon } from './CouliIcon';
import { CouliTextModifier } from './CouliText';

/** 预览选择圈直径（与网格的序号圈、图片角标勾选框同一尺寸）与空圈描边宽。 */
const VIEWER_BADGE_SIZE: number = CHECKBOX_IMAGE_BADGE_SIZE;
const VIEWER_BADGE_BORDER: number = CouliComponentMetrics.controlBorderWidth * 2;

/**
 * 分享素材大图预览（APP-13s F4，未定稿，推荐默认集中在这一个组件里便于改口）：深底全屏，左上【关闭】，顶部居中「k / N」，左右滑切换
 * （范围是全部素材、与网格同序），右上角带分享序号的选择圈（可在预览里勾选 / 取消）；单张加载失败显示可重试状态。
 * 组件只画与回调：打开、关闭、勾选与当前张都由调用方的控制器管（预览不发请求、不交接）。
 * 看图惯例是深底、不随系统深浅变：底色与看图区放在 WithTheme（深色）里（深色下画布近黑），顶栏取深浅都不变的令牌，不写色值。
 */
export class ShareViewerItem {
  /** 图片来源（本地文件 uri）；空串时按 failed 显示加载中或失败。 */
  readonly src: string;
  readonly failed: boolean;
  readonly selected: boolean;
  /** 分享序号（1 起）；没选为 0。 */
  readonly order: number;
  /** 读屏名称（如「商品图 2」）。 */
  readonly label: string;

  constructor(src: string, failed: boolean, selected: boolean, order: number, label: string) {
    this.src = src;
    this.failed = failed;
    this.selected = selected;
    this.order = order;
    this.label = label;
  }
}

@ComponentV2
export struct ShareImageViewer {
  @Param items: ShareViewerItem[] = [];
  /** 纯预览没有勾选动作，保留两侧等宽槽以便标题居中。 */
  @Param selectable: boolean = true;
  @Param index: number = 0;
  /** 顶部「k / N」（调用方按文案键 product.gallery.position 拼好）。 */
  @Param positionText: string = '';
  /** 「第 k 张，共 N 张」（读屏用，product.gallery.position.a11y）。 */
  @Param positionA11y: string = '';
  @Param closeText: string = '';
  @Param failedText: string = '';
  @Param retryText: string = '';
  /** 当前这张选择圈的读屏说明（如「第 1 张分享」）；没选为空串。 */
  @Param orderHint: string = '';
  /** 底部【保存这张】的字；空串不显示（网页看图不带保存）。 */
  @Param saveText: string = '';
  @Param saveEnabled: boolean = true;
  @Event onClose: () => void = () => {
  };
  @Event onIndexChange: (index: number) => void = (_i: number) => {
  };
  @Event onToggle: () => void = () => {
  };
  @Event onRetry: (index: number) => void = (_i: number) => {
  };
  @Event onSave: (index: number) => void = (_i: number) => {
  };
  private readonly swiper: SwiperController = new SwiperController();
  /** 状态栏避让区下沿（TYPE_SYSTEM topRect 的 top + height），vp；取不到为 0。 */
  @Local avoidBottomVp: number = 0;
  /** 主窗口上沿（windowRect.top），vp：主窗口没开沉浸时就在状态栏之下，等于状态栏高；取不到为 0。 */
  @Local windowTopVp: number = 0;

  aboutToAppear(): void {
    this.attachWindow();
  }

  /** 读状态栏避让区与主窗口上沿（window API 9，与 StepUpPanel 同一写法）；取不到按 0（顶栏仍有最小留白）。 */
  private attachWindow(): void {
    try {
      const ui: UIContext = this.getUIContext();
      const context: common.UIAbilityContext = ui.getHostContext() as common.UIAbilityContext;
      window.getLastWindow(context).then((win: window.Window): void => {
        try {
          const sys: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
          this.avoidBottomVp = ui.px2vp(sys.topRect.top + sys.topRect.height);
        } catch (e) {
          // 避让区取不到：按最小留白。
        }
        try {
          this.windowTopVp = ui.px2vp(win.getWindowProperties().windowRect.top);
        } catch (e) {
          // 窗口属性取不到：按最小留白。
        }
      }).catch((): void => {
        // 取不到窗口：按最小留白。
      });
    } catch (e) {
      // 上下文不可用：按最小留白。
    }
  }

  /**
   * 第 3 轮 H2：顶栏上沿留白（ShareViewerLayout.topInset）。覆盖层内容从屏幕最顶上画；主窗口没开沉浸时 TYPE_SYSTEM 避让区为 0，
   * 所以至少留 MIN_TOP_INSET，读得到更大的状态栏下沿 / 主窗口上沿时取更大的。
   */
  private barTopPadding(): number {
    return ShareViewerLayout.topInset(this.avoidBottomVp, this.windowTopVp);
  }

  /** 右上选择圈对应的这一张：有素材就总有一张（越界夹回），选择圈节点不因下标暂时越界而消失。 */
  private current(): ShareViewerItem {
    const i: number = ShareViewerLayout.currentIndex(this.items.length, this.index);
    return i < 0 ? new ShareViewerItem('', false, false, 0, '') : this.items[i];
  }

  @Builder
  page(item: ShareViewerItem, i: number) {
    Stack() {
      if (item.src.length > 0) {
        Image(item.src)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Contain)
          .draggable(false)
          .accessibilityText(item.label)
      } else if (item.failed) {
        Column({ space: CouliSpacing.space3 }) {
          CouliIcon({ name: 'image', iconSize: 48, color: CouliColors.textSecondary })
          Text(this.failedText)
            .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary))
            .textAlign(TextAlign.Center)
          Button(this.retryText)
            .fontColor(CouliColors.textPrimary)
            .backgroundColor(Color.Transparent)
            .border({ width: CouliComponentMetrics.controlBorderWidth, color: CouliColors.borderControl })
            .constraintSize({ minHeight: couliTouchTarget(), minWidth: couliTouchTarget() })
            .focusBox(CouliFocus.box)
            .id('share_viewer_retry_' + i)
            .onClick(() => {
              this.onRetry(i);
            })
        }
      } else {
        LoadingProgress()
          .width(CouliSpacing.space8)
          .height(CouliSpacing.space8)
          .color(CouliColors.textSecondary)
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  saveBar() {
    Column() {
      Button(this.saveText)
        .fontColor(CouliColors.textInverse)
        .backgroundColor(Color.Transparent)
        .border({ width: CouliComponentMetrics.controlBorderWidth, color: CouliColors.textInverse })
        .constraintSize({ minHeight: couliTouchTarget(), minWidth: couliTouchTarget() })
        .enabled(this.saveEnabled && this.current().src.length > 0)
        .focusBox(CouliFocus.box)
        .id('share_viewer_save')
        .onClick(() => {
          this.onSave(ShareViewerLayout.currentIndex(this.items.length, this.index));
        })
    }
    .width('100%')
    .padding({ top: CouliSpacing.space2, bottom: CouliSpacing.space8 })
    .backgroundColor(CouliColors.overlayScrim)
  }

  @Builder
  topBar() {
    // 第 3 轮 H2：外层铺底色并留出状态栏（至少 MIN_TOP_INSET），内层一行固定 48vp 高：【关闭】、k/N、选择圈。
    Column() {
      Row() {
        Button(this.closeText)
          .fontColor(CouliColors.textInverse)
          .backgroundColor(Color.Transparent)
          .height(couliTouchTarget())
          .constraintSize({ minHeight: couliTouchTarget(), minWidth: couliTouchTarget() })
          .accessibilityText(this.closeText)
          .focusBox(CouliFocus.box)
          .id('share_viewer_close')
          .onClick(() => {
            this.onClose();
          })
        Text(this.positionText)
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textInverse))
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .accessibilityText(this.positionA11y)
          .id('share_viewer_position')
        // 第 4 轮 H2b：选择圈直接用系统 Button（圆形）画在槽里，不再嵌自定义组件 ShareOrderBadge（设备上该槽一直是空的）。
        // 有素材就画当前这张：已选 = 狸橙实心 + 白色序号，未选 = 白描边空圈；读屏名称 =「商品图 k」，已选时说明「第 n 张分享」。
        Stack() {
          Button({ type: ButtonType.Circle, stateEffect: true }) {
            Text(ShareViewerLayout.badgeText(this.current().selected, this.current().order))
              .attributeModifier(new CouliTextModifier(CouliTypography.caption, CouliColors.textInverse))
              .focusable(true)
              .accessibilityLevel('no')
          }
          .width(VIEWER_BADGE_SIZE)
          .height(VIEWER_BADGE_SIZE)
          .padding(0)
          .backgroundColor(ShareViewerLayout.badgeFilled(this.current().selected, this.current().order) ?
            CouliColors.controlChecked : Color.Transparent)
          .border({
            width: VIEWER_BADGE_BORDER,
            color: ShareViewerLayout.badgeFilled(this.current().selected, this.current().order) ?
              CouliColors.controlChecked : CouliColors.textInverse
          })
          .responseRegion({
            x: -(couliTouchTarget() - VIEWER_BADGE_SIZE) / 2,
            y: -(couliTouchTarget() - VIEWER_BADGE_SIZE) / 2,
            width: couliTouchTarget(),
            height: couliTouchTarget()
          })
          .accessibilityText(this.current().label)
          .accessibilityDescription(this.orderHint)
          .accessibilitySelected(this.current().selected)
          .focusBox(CouliFocus.box)
          .id('share_viewer_badge')
          .visibility(this.selectable ? Visibility.Visible : Visibility.None)
          .enabled(this.current().selected || this.current().src.length > 0)
          .onClick(() => {
            this.onToggle();
          })
        }
        .width(couliTouchTarget())
        .height(couliTouchTarget())
        .id('share_viewer_badge_slot')
      }
      .width('100%')
      .height(couliTouchTarget())
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: CouliSpacing.space2, right: CouliSpacing.space2, top: this.barTopPadding() })
    .backgroundColor(CouliColors.overlayScrim)
    .id('share_viewer_top_bar')
  }

  build() {
    // 第 4 轮：深色主题只包住底色与看图区（WithTheme 深色）；顶栏在它外面、同一个 Stack 的最上层，颜色取深浅都不变的令牌
    // （text.inverse 白、control.checked 狸橙、overlay.scrim 半透明深），不依赖局部主题。
    Stack({ alignContent: Alignment.Top }) {
      WithTheme({ colorMode: ThemeColorMode.DARK }) {
        Stack() {
          // 底色层单独铺满并延伸到系统栏后面。
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(CouliColors.backgroundCanvas)
            .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
          Swiper(this.swiper) {
            ForEach(this.items, (item: ShareViewerItem, i: number) => {
              this.page(item, i)
            }, (item: ShareViewerItem, i: number) => i + '|' + item.src + '|' + item.failed)
          }
          .index(this.index)
          .loop(false)
          .indicator(false)
          .width('100%')
          .height('100%')
          .id('share_viewer_swiper')
          .onChange((i: number) => {
            this.onIndexChange(i);
          })
        }
        .width('100%')
        .height('100%')
      }
      this.topBar()
      if (this.saveText.length > 0) {
        Column() {
          this.saveBar()
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.End)
        .hitTestBehavior(HitTestMode.Transparent)
      }
    }
    .width('100%')
    .height('100%')
    .id('share_viewer_root')
  }
}
