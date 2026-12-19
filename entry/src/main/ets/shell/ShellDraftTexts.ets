/**
 * 仅保留缺独立键的链接标题和外壳文案（N-16）。首启标题、摘要、两份清单、二次说明与操作按钮由包内字典提供。
 * 用户协议与隐私政策的链接文字待法务与内容字典确认。
 */
export class ShellDraftTexts {
  // ---------------------------------------------------------------- 协议链接（两个弹窗共用）

  /** TODO(N-16) 待法务定稿，不得提审。打开 Agreement（type=privacy）。 */
  static readonly LINK_PRIVACY_POLICY: string = '《隐私政策》';
  /** TODO(N-16) 待法务定稿，不得提审。打开 Agreement（type=agreement）。 */
  static readonly LINK_USER_AGREEMENT: string = '《用户协议》';

  // ---------------------------------------------------------------- 底部 Tab（HomeGuest / BasicMode）

  /** TODO(N-16) 待法务定稿，不得提审。 */
  static readonly TAB_HOME: string = '首页';
  /** TODO(N-16) 待法务定稿，不得提审。 */
  static readonly TAB_AGENT: string = 'AI 助手';
  /** TODO(N-16) 待法务定稿，不得提审。 */
  static readonly TAB_ORDERS: string = '订单';
  /** TODO(N-16) 待法务定稿，不得提审。 */
  static readonly TAB_ME: string = '我的';
  /**
   * APP-10b（G32，编排者补充第 4 条）：agent.entry.visible=false 时 AI 助手 Tab 换成「搜索」（BR-AI-12）。TODO(N-38) 代拟，与首页搜索框同义。
   */
  static readonly TAB_SEARCH: string = '搜索';

  // ---------------------------------------------------------------- 基本模式页（BasicMode.dc.html）

  /** TODO(N-16) 待法务定稿，不得提审。只有图标的【设置】按钮的读屏名称。 */
  static readonly SETTINGS: string = '设置';

  // ---------------------------------------------------------------- 启动背景（LaunchPrivacy 弹窗后面的品牌块）

  /** TODO(N-16) 待法务定稿，不得提审。品牌块文字；真实 Logo 交付后换成图片。 */
  static readonly BRAND_MARK: string = '凑狸';
}
