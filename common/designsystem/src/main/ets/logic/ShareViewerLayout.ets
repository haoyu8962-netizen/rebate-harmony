/**
 * 分享素材大图预览（ShareImageViewer，APP-13s F4）的布局纯逻辑（无资源、无 ArkUI、无 @kit；core / designsystem 本机单测可直接测）。
 *
 * 第 3 轮（设备验收 H2）：预览挂在 bindContentCover 上，覆盖层内容从屏幕最顶上开始画；主窗口没开沉浸时，窗口的 TYPE_SYSTEM 避让区
 * 高度是 0（窗口本身不与状态栏重叠），上一轮按避让区补留白等于没补，顶栏仍画在状态栏里。改为：顶部留白至少 MIN_TOP_INSET，
 * 取得到的状态栏避让区高、主窗口上沿（主窗口在状态栏之下时它就是状态栏高）更大时取更大的。
 */
export class ShareViewerLayout {
  /** 顶栏上沿最小留白（vp）：常见手机状态栏 36–44vp，取 48 保证避让区读不到（0）时也让开状态栏。 */
  static readonly MIN_TOP_INSET: number = 48;

  /** 顶栏上沿留白（vp）= max(最小留白, 状态栏避让区下沿, 主窗口上沿)；入参不合法（负数、NaN）按 0。 */
  static topInset(avoidBottomVp: number, windowTopVp: number): number {
    return Math.max(ShareViewerLayout.MIN_TOP_INSET, ShareViewerLayout.nonNegative(avoidBottomVp),
      ShareViewerLayout.nonNegative(windowTopVp));
  }

  /**
   * 选择圈对应的当前张（素材下标）：越界夹回 [0, count-1]；没有素材为 -1。预览只要有素材，右上选择圈就按这里取一张来画
   * （不因下标暂时越界而整块不出）。
   */
  static currentIndex(count: number, index: number): number {
    if (!Number.isInteger(count) || count <= 0) {
      return -1;
    }
    if (!Number.isInteger(index) || index < 0) {
      return 0;
    }
    return Math.min(index, count - 1);
  }

  /** 预览右上选择圈里的字：已选且有序号显示序号（「1」…），否则空串（空圈）。 */
  static badgeText(selected: boolean, order: number): string {
    return ShareViewerLayout.badgeFilled(selected, order) ? String(order) : '';
  }

  /** 选择圈实心（已选、狸橙底白字）还是空心（未选、白描边）。 */
  static badgeFilled(selected: boolean, order: number): boolean {
    return selected && Number.isInteger(order) && order > 0;
  }

  private static nonNegative(value: number): number {
    return Number.isFinite(value) && value > 0 ? value : 0;
  }
}
