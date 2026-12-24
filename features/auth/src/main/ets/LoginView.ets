import { common } from '@kit.AbilityKit';
import { ComponentUtils, KeyboardAvoidMode, componentUtils, uiObserver, window } from '@kit.ArkUI';
import {
  AgreementConfirmKeys, AgreementSentence, AuthAnnouncement, AuthFeedback, BindPhoneAnnouncer, CodeInput, CodeSubmitResult, LoginOutcome, LoginSendState,
  HuaweiQuickLoginPort, LastLoginMethodStore, LoginFirstScreen, LoginPageEntries, LoginPageFlow, LoginService, QuickLoginFlow,
  OAuthLoginErrorAction, PendingInviteCode, PendingInviteRow,
  OAuthLoginOutcome, OAuthLoginService, OAuthProvider, PhoneNumber, PhoneEntry, SendCodeOutcome, SendWaitText, SmsCountdown
} from 'core';
import {
  AgreementCheckRow, CodeCellLayout, CouliAnnounce, CouliButton, CouliButtonSize, CouliLayout, CouliButtonVariant, CouliColors, CouliDialog, CouliDialogLink, CouliDialogOptions, CouliFocus,
  CouliFocusReturn, CouliFontScale, CouliFontWeight, CouliFormat, CouliIcon, CouliInteraction, CouliRadius, CouliSpacing,
  CouliTextModifier, CouliToast, CouliTypography, KeyboardRevealInput, TABULAR_FEATURE, keyboardRevealOffset
} from 'designsystem';
import { BrandMark, BrandMarkVariant } from 'designsystem/Brand';

/**
 * 登录页用到的文案键（BR-TEXT-14；三端同名）。契约 texts.default.json 已有的键（error.*、invite.notice_inviter、
 * login.help_entry）直接取；其余是 entry 草稿表 LoginDraftTexts 里「待定稿，不得提审」的键（TODO(N-26) TEXT-01）。
 * 本模块不出现中文（HM-LINT-1），文案一律经 LoginTexts 取。
 */
export class LoginKeys {
  static readonly CLOSE: string = 'login.close';
  static readonly BACK: string = 'login.back';
  static readonly TITLE: string = 'login.title';
  static readonly PHONE_LABEL: string = 'login.phone.label';
  static readonly PHONE_PREFIX: string = 'login.phone.prefix';
  static readonly PHONE_PLACEHOLDER: string = 'login.phone.placeholder';
  static readonly PHONE_CLEAR: string = 'login.phone.clear';
  static readonly AGREE_TEXT: string = 'login.agree.text';
  static readonly LAST_METHOD: string = 'login.last_method_tag';
  static readonly CODE_HELP: string = 'login.code.help_entry';
  static readonly AGREE_AGREEMENT: string = 'login.agree.agreement';
  static readonly AGREE_PRIVACY: string = 'login.agree.privacy';
  static readonly GET_CODE: string = 'login.get_code';
  static readonly CONTINUE_CODE: string = 'login.code.continue';
  static readonly OTHER_METHODS: string = 'login.other_methods';
  static readonly HUAWEI: string = 'login.huawei';
  /** 微信登录按钮的读屏名称（Login 画板 aria-label「微信登录」）。 */
  static readonly WECHAT: string = 'login.wechat';
  /** 微信按钮下方的短标签（「微信」）。 */
  static readonly WECHAT_SHORT: string = 'login.wechat.short';
  /** 文案变量 {provider_name} 的取值（error.50305、error.30411.mergeable）。 */
  static readonly PROVIDER_PREFIX: string = 'login.provider.';
  static readonly WECHAT_UNAVAILABLE: string = 'login.wechat_unavailable';
  static readonly CODE_TITLE: string = 'login.code.title';
  static readonly CODE_SENT_TO: string = 'login.code.sent_to';
  static readonly CODE_LABEL: string = 'login.code.label';
  static readonly CODE_COUNTDOWN: string = 'login.code.countdown';
  static readonly CODE_RESEND: string = 'login.code.resend';
  static readonly HELP: string = 'login.help_entry';
  static readonly RISK_BLOCKED_DESC: string = 'login.risk_blocked.desc';
  static readonly RISK_BLOCKED_OK: string = 'login.risk_blocked.ok';
  static readonly APPEAL: string = 'cs.appeal_entry';
  static readonly DELETION_TITLE: string = 'error.10007';
  static readonly DELETION_BODY: string = 'login.deletion.body';
  static readonly DELETION_CS: string = 'login.deletion.cs';
  static readonly DELETION_OK: string = 'login.deletion.ok';
  static readonly SESSION_EXPIRED: string = 'error.10404';
  static readonly GENERIC: string = 'error.50001';
}

/** 文案来源（entry 实现：DefaultTexts → 草稿表）。缺键返回空串。 */
export interface LoginTexts {
  text(key: string): string;

  /** 带变量：{name} 替换为 vars[name]；带 trace6 等占位而没给值时用 fallback 文案。 */
  format(key: string, vars: Map<string, string>): string;
}

/** 页面的出口（entry 接 Router 与 App 能力）。 */
export class LoginPageConfig {
  readonly service: LoginService;
  readonly texts: LoginTexts;
  /**
   * 从强更页进入的受限登录（APP-02c 内部来源标记）：不显示登录遇到问题、待绑定码；设置和邀请码输入入口已从所有登录页移除。第三方登录仍按适配器可用性显示
   * （FU-HM-0721，APP-05b 共性 28：仅第三方身份的已有账号要能登录取得 deletion_only 去注销），见 Core LoginPageEntries。
   */
  restricted: boolean = false;
  /** 刷新失败清会话后进入（LoginSessionExpired）：进入时提示 error.10404。 */
  sessionExpired: boolean = false;
  /**
   * LoginPublicHarmony 的【华为账号登录】占位：华为账号登录在 HM-08 / APP-13，本任务不做；只在 Debug 构建显示（版式比对用，
   * 点了不做事），Release 不显示。
   */
  showThirdPartySlot: boolean = false;
  /** 第三方登录执行器（APP-05b）；没有为 null（不显示第三方按钮）。显示哪些按钮由它的适配器决定（visibleProviders）。 */
  oauth: OAuthLoginService | null = null;
  /** 系统按钮与协议链接由 App 装配。只有预取到匿名号时才挂载该按钮。 */
  quickPort: HuaweiQuickLoginPort | null = null;
  quickAction: (() => Promise<void>) | null = null;
  releaseQuick: () => void = (): void => {};
  openHuaweiTerms: () => void = (): void => {};
  quickLogin: QuickLoginFlow | null = null;
  rewardFen: () => number | null = (): number | null => null;
  private phoneFlow: LoginPageFlow | null = null;

  get pageFlow(): LoginPageFlow {
    if (this.phoneFlow === null) {
      const flow: LoginPageFlow = new LoginPageFlow(this.service, this.clock, this.restricted);
      flow.helpLinks = this.helpLinks;
      flow.open = this.open;
      this.phoneFlow = flow;
    }
    return this.phoneFlow;
  }

  get entries(): LoginPageEntries {
    return LoginPageEntries.of(this.oauth, this.restricted, this.showThirdPartySlot,
      this.service.lastLoginMethod?.read() ?? null, this.quickLogin?.thirdParty ?? null);
  }

  /** 第三方登录成功（页面已由执行器关闭）：entry 弹绑手机引导（routeRaw = bind_phone_guide）等。 */
  onOAuthLoggedIn: (outcome: OAuthLoginOutcome) => void = (_o: OAuthLoginOutcome) => {
  };
  clock: () => number = () => Date.now();
  onClose: () => void = () => {
  };
  helpLinks: () => Record<string, Object> | null = (): Record<string, Object> | null => null;
  open: (route: string, params: Record<string, Object>) => boolean = (_r: string, _p: Record<string, Object>): boolean => false;

  get agreementSentence(): AgreementSentence {
    const links: Map<string, string> = new Map<string, string>();
    links.set('agreement', this.texts.text(LoginKeys.AGREE_AGREEMENT));
    links.set('privacy', this.texts.text(LoginKeys.AGREE_PRIVACY));
    return AgreementSentence.of(this.texts.text(LoginKeys.AGREE_TEXT), links);
  }
  /** 协议链接：type = agreement / privacy（routes.json Agreement.type）。 */
  onAgreement: (type: string) => void = (_t: string) => {
  };
  onCustomerService: () => void = () => {
  };
  /** 登录成功（页面已由执行器关闭）：entry 显示邀请绑定结果等。 */
  onLoggedIn: (outcome: LoginOutcome) => void = (_o: LoginOutcome) => {
  };
  /** 10405（受限登录查不到账号 no_account 等）：提示先更新后回到强更页（BR-ID-01 细则「受限登录」）。 */
  onForceUpdate: () => void = () => {
  };
  /** HM-13c：一键首屏与手机号页都从同一容器现取行数据；不受剪贴板开关影响，不消费。排版待视觉闸后。 */
  get pendingInviteRow(): PendingInviteRow | null {
    const pending: PendingInviteCode | null = this.service.pendingInvite;
    return pending === null ? null : PendingInviteRow.of(pending, this.restricted);
  }

  /** 小字行的【移除】动作；下次读行数据即为空，后续登录请求也不带码。 */
  removePendingInvite(): void {
    const pending: PendingInviteCode | null = this.service.pendingInvite;
    if (pending !== null) {
      pending.remove();
    }
  }
  /** 系统返回（页面挂上后由 LoginView 设置）：验证码步先回手机号步，返回 true；手机号步返回 false，交给导航关闭。 */
  systemBack: () => boolean = () => false;
  /**
   * 页面重新出现（NavDestination onShown：从协议页等返回、回前台）由 entry 调用（F-HM-09，APP-05a 共性 20）：LoginView 出现时
   * 设为「按当前时钟重算倒计时与限流状态，还有没到期的就重启计时器」。
   */
  pageShown: () => void = () => {
  };

  constructor(service: LoginService, texts: LoginTexts) {
    this.service = service;
    this.texts = texts;
  }
}

/** 页面状态。 */
@ObservedV2
export class LoginModel {
  /** phone：输入手机号；code：输入验证码（LoginCode）。 */
  @Trace step: string = LoginModel.STEP_PHONE;
  @Trace phoneText: string = '';
  @Trace codeText: string = '';
  @Trace agreed: boolean = false;
  @Trace countdown: number = 0;
  @Trace sending: boolean = false;
  @Trace submitting: boolean = false;
  @Trace phoneError: string = '';
  @Trace codeError: string = '';
  @Trace sentTo: string = '';
  /** 42901 禁用有变化时递增（禁用截止时刻在 CodeAutoSubmit，发码与登录分开，R2-03）：让按钮状态重新计算。 */
  @Trace rateLimitStamp: number = 0;
  /** 发码结束时递增：「继续输入验证码」入口重新判断（F-HM-08）。 */
  @Trace entryStamp: number = 0;
  @Trace now: number = 0;
  /** 第三方授权进行中（按钮显示加载、不重复点击）。 */
  @Trace oauthBusy: boolean = false;
  /** 键盘是否弹起（窗口 keyboardHeightChange，本页显示期间订阅）；弹起时手机号步收紧竖向间距，见 phoneStep。 */
  @Trace keyboardShown: boolean = false;

  static readonly STEP_PHONE: string = 'phone';
  static readonly STEP_CODE: string = 'code';
}

/** 协议勾选框（AgreementCheckRow 里的系统 Checkbox 本体，controlId）。 */
const ROW_ID_CHECKBOX: string = 'login_agree_checkbox';
/** 品牌标识外层（挂测试 id 用；里面是组件库 BrandMark 应用图标式，D10-2762）。 */
const ID_BRAND: string = 'login_brand';
const ID_GET_CODE: string = 'login_get_code';
const ID_CODE: string = 'login_code';
const ID_PHONE: string = 'login_phone';
const ID_RESEND: string = 'login_resend';
/** 发码限流期间输入框下常驻的红字（两步同一个 id，同时只有一步在屏上）。 */
const ID_SEND_LIMITED: string = 'login_send_limited';
/** FU-LOGIN-KEYBOARD-AVOID：页面 Scroll（量可视区用，getRectangleById）。 */
const ID_SCROLL: string = 'login_scroll';
/** FU-LOGIN-KEYBOARD-AVOID：Scroll 内容 Column（实时量剩余可滚距离用，getRectangleById）。 */
const ID_CONTENT: string = 'login_scroll_content';
/** 键盘弹起 / 获焦 / 可视区变化后等布局落定再量（同绑手机页 revealFocused 的 setTimeout 写法；连续变化只按最后一次量）。 */
const REVEAL_DELAY_MS: number = 50;
/** 落定补滚（C3 loginphone_07 查因）：同一次触发在此之后再量一次，键盘动画 / 布局晚落定时不够再滚。 */
const REVEAL_SETTLE_MS: number = 300;
/** 错误提示出现后再移读屏焦点（等节点挂上；同绑手机页）。 */
const A11Y_ERROR_DELAY_MS: number = 300;
const ID_TITLE: string = 'login_title';
/** 句内协议链接 Span 的 id 前缀（AgreementCheckRow.linkIdPrefix）：login_link/agreement、login_link/privacy。 */
const LINK_ID_PREFIX: string = 'login_link';
const AGREEMENT_TYPE: string = 'agreement';
const PRIVACY_TYPE: string = 'privacy';
const INPUT_HEIGHT: number = 52;

/**
 * 短信登录页（Login / LoginAgreeConfirm / LoginCode / LoginCodeBlocked / LoginCodeInvite / LoginSessionExpired /
 * LoginDeletionProcessing 画板；鸿蒙「其他登录方式」按 LoginPublicHarmony）。一个路由 Login，两步：手机号 → 验证码。
 * 读屏顺序按 A11yFocusLogin-v2：关闭 → 标题 → 手机号（含 +86）→ 清除 → 协议复选框（名称 = 整句）→ 句内两个协议链接 →
 * 获取验证码 → 其他登录方式 → 第三方按钮 → 登录遇到问题；品牌标识（组件库 BrandMark）是装饰。进入页面焦点落在标题，不自动弹键盘。
 */
@Builder
function emptyQuickButton(_port: HuaweiQuickLoginPort) {
}

@ComponentV2
export struct LoginView {
  @Param @Require config: LoginPageConfig;
  @BuilderParam quickButton: (port: HuaweiQuickLoginPort) => void = emptyQuickButton;
  @Local quickScreen: string = LoginFirstScreen.PENDING;
  @Local quickNumber: string = '';
  @Local quickBusy: boolean = false;
  private quickFeedback: string | null = null;
  @Local model: LoginModel = new LoginModel();
  @Local fontScale: CouliFontScale = CouliFontScale.shared();
  /** 验证码格子行的可用宽度（vp；onAreaChange 测得前为 0，按设计稿格宽）。 */
  @Local codeAreaWidth: number = 0;
  @Local pendingCode: string = '';
  @Local rewardText: string = '';
  private active: boolean = false;
  private shownConfirm: AgreementConfirmKeys | null = null;
  private shownFeedback: SendCodeOutcome | null = null;
  /** 第三方登录的限流独立于短信发码 / 登录。 */
  private oauthUntil: number = 0;

  private get pageFlow(): LoginPageFlow {
    return this.config.pageFlow;
  }

  private timer: number = -1;
  private readonly sendAnnouncer: BindPhoneAnnouncer = new BindPhoneAnnouncer();
  /**
   * FU-LOGIN-KEYBOARD-AVOID（D10-2378，照申诉页 AppealView 先例）：本页（登录 NavDestination）**显示期间**窗口改为 RESIZE，
   * Scroll 可视区随键盘收缩；被上层页压住 / 出栈 / 清栈（ON_HIDDEN）时还原为进页前的值，不外溢到别的页；返回本页再设。
   */
  private savedAvoid: KeyboardAvoidMode | null = null;
  private navDestinationId: string = '';
  private navListener: ((info: uiObserver.NavDestinationInfo) => void) | null = null;
  /** 键盘弹起后把目标按钮（手机号步【获取验证码】、验证码步【重新获取】）滚进可视区：只滚动，不改焦点与播报。 */
  private readonly scroller: Scroller = new Scroller();
  /** 当前获焦的输入框 id（login_phone / login_code；没有为空串）。 */
  private focusedInput: string = '';
  /** Scroll 可视区高与内容高（vp，onAreaChange 测得），算最大可滚偏移。 */
  private viewportHeight: number = 0;
  private contentHeight: number = 0;
  private revealTimer: number = -1;
  /** 落定补滚定时器（REVEAL_SETTLE_MS）；与 revealTimer 同排同撤。 */
  private settleTimer: number = -1;
  /**
   * 应用窗口（window.getLastWindow 异步取得；取到前为 null，只按 Scroll 下边量）。用来读键盘顶（TYPE_KEYBOARD 避让区）并订阅
   * keyboardHeightChange；订阅只在本页显示期间（ON_SHOWN 订、ON_HIDDEN / 离页退，与 RESIZE 的设与还原同步）。写法照 SearchView / StepUpPanel。
   */
  private win: window.Window | null = null;
  private winRequested: boolean = false;
  private keyboardWanted: boolean = false;
  private keyboardSubscribed: boolean = false;
  private readonly onKeyboard: (height: number) => void = (height: number): void => {
    this.model.keyboardShown = height > 0;
    this.scheduleReveal();
  };

  private syncInvite(): void {
    this.pendingCode = this.config.pendingInviteRow?.code ?? '';
    const amount = this.pendingCode ? this.config.rewardFen() : null;
    this.rewardText = amount !== null ? this.fmt('invite.reward.tip', 'amount', CouliFormat.money(amount)) : '';
  }

  private syncQuick(): void {
    if (!this.active) {
      return;
    }
    const flow = this.config.quickLogin;
    this.quickScreen = flow?.screen ?? LoginFirstScreen.PHONE_PAGE;
    this.quickNumber = flow?.anonymousPhone ?? '';
    this.quickBusy = flow?.busy === true;
    this.model.agreed = this.pageFlow.agreement.checked;
    if (this.quickScreen === LoginFirstScreen.PHONE_PAGE) {
      this.config.releaseQuick();
    }
    if (flow !== null && this.quickScreen === LoginFirstScreen.QUICK_LOGIN && flow.confirm !== null) {
      this.showAgreementConfirm('login_quick_button');
    }
    const feedback = flow?.feedbackKey ?? null;
    if (feedback !== null && feedback !== this.quickFeedback) {
      this.toast(feedback, '');
    }
    this.quickFeedback = feedback;
  }

  private otherPhone(): void {
    if (this.quickBusy) {
      return;
    }
    this.config.quickLogin?.otherPhone();
    this.syncQuick();
    this.scheduleReveal();
  }

  private openTerms(type: string): void {
    if (type === 'huawei') {
      this.config.openHuaweiTerms();
    } else {
      this.config.onAgreement(type);
    }
  }

  private cancelAgreement(): void {
    if (this.quickScreen === LoginFirstScreen.QUICK_LOGIN) {
      this.config.quickLogin?.cancelAgree();
    } else {
      this.pageFlow.cancelAgree();
    }
  }

  aboutToAppear(): void {
    this.syncInvite();
    CouliFontScale.attach(this.getUIContext());
    this.active = true;
    const quick = this.config.quickLogin;
    if (quick !== null && this.config.quickPort !== null) {
      quick.changed = (): void => this.syncQuick();
      quick.start().then((): void => this.syncQuick()).catch((): void => this.otherPhone());
    } else {
      this.quickScreen = LoginFirstScreen.PHONE_PAGE;
    }
    this.model.now = this.config.clock();
    this.config.systemBack = (): boolean => this.systemBack();
    this.config.pageShown = (): void => {
      this.sendAnnouncer.visible = true;
      this.syncInvite();
      this.refreshTimers();
    };
    if (this.config.sessionExpired) {
      setTimeout(() => {
        CouliToast.show(this.getUIContext(), this.t(LoginKeys.SESSION_EXPIRED));
      }, 300);
    }
  }

  aboutToDisappear(): void {
    this.config.quickLogin?.leave();
    this.config.releaseQuick();
    this.quickNumber = '';
    this.config.systemBack = () => false;
    this.config.pageShown = () => {
    };
    this.stopTimer();
    this.cancelReveal();
    this.detachKeyboard();
    // 离开登录页：在途的发码与登录结果不再改页面、不恢复 pending_action（会话若已保存照常生效）。
    this.active = false;
    this.pageFlow.backToPhone();
    // 避让方式：出栈 / 清栈时 ON_HIDDEN 通常已先到并还原；没到时这里兜底还原一次（已还原则无事）。
    this.restoreAvoid();
    const listener: ((info: uiObserver.NavDestinationInfo) => void) | null = this.navListener;
    this.navListener = null;
    if (listener !== null) {
      try {
        this.getUIContext().getUIObserver().off('navDestinationUpdate', listener);
      } catch (e) {
        // 忽略。
      }
    }
  }

  /** 首次构建后登记所在 NavDestination 的状态监听；避让方式的设与还原只在监听回调里随显示 / 隐藏做。 */
  onDidBuild(): void {
    // LoginView 是 AppLoginPage 的 NavDestination 里的子组件：queryNavDestinationInfo 向上取最近的 NavDestination，即登录页本身。
    const info: uiObserver.NavDestinationInfo | undefined = this.queryNavDestinationInfo();
    if (info === undefined) {
      return;
    }
    this.navDestinationId = info.navDestinationId;
    const listener: (i: uiObserver.NavDestinationInfo) => void = (i: uiObserver.NavDestinationInfo): void => {
      this.onNavState(i);
    };
    this.navListener = listener;
    try {
      this.getUIContext().getUIObserver().on('navDestinationUpdate', listener);
    } catch (e) {
      this.navListener = null;
    }
    // 本组件在所在 NavDestination 构建期内构建，首个 ON_SHOWN 在此之后到达，避让方式只在回调里设。
  }

  /** 本页显示 → 存下原避让方式并设 RESIZE；本页隐藏（被压住 / 出栈 / 清栈）→ 还原。只认本页的 navDestinationId。 */
  private onNavState(info: uiObserver.NavDestinationInfo): void {
    if (info.navDestinationId !== this.navDestinationId) {
      return;
    }
    try {
      const ui: UIContext = this.getUIContext();
      if (info.state === uiObserver.NavDestinationState.ON_SHOWN) {
        if (this.savedAvoid === null) {
          this.savedAvoid = ui.getKeyboardAvoidMode();
          ui.setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
        }
        this.attachKeyboard();
      } else if (info.state === uiObserver.NavDestinationState.ON_HIDDEN) {
        this.sendAnnouncer.visible = false;
        this.restoreAvoid();
        this.detachKeyboard();
        this.cancelReveal();
      }
    } catch (e) {
      // 忽略：取不到 UIContext 时不改避让方式。
    }
  }

  /**
   * 还原进页前的避让方式（只还原一次）。ON_HIDDEN 时调；登录成功拿到结果时也立即调——Core 在返回结果之前已移除本页、
   * 推入下一页（如绑定手机号页，它在 aboutToAppear 存原值），但新页要到下一帧才构建，结果交回本页这段在微任务里，
   * 所以在这里还原能赶在新页存原值之前，不让它把本页的 RESIZE 当原值存下（评审 r1 S2-1；先后未上设备核）。离页兜底也调。
   */
  private restoreAvoid(): void {
    const saved: KeyboardAvoidMode | null = this.savedAvoid;
    this.savedAvoid = null;
    if (saved === null) {
      return;
    }
    try {
      this.getUIContext().setKeyboardAvoidMode(saved);
    } catch (e) {
      // 窗口已销毁时忽略。
    }
  }

  // ---------------------------------------------------------------- 键盘避让：把目标按钮滚进可视区

  private inputFocused(id: string): void {
    this.focusedInput = id;
    this.scheduleReveal();
  }

  private inputBlurred(id: string): void {
    if (this.focusedInput === id) {
      this.focusedInput = '';
    }
  }

  /**
   * 键盘高度变化、获焦输入框变化、Scroll 可视区高度变化、换步后：等布局落定再量（连续触发只量最后一次）。50ms 量一次，
   * REVEAL_SETTLE_MS 再复量一次（布局 / 键盘晚落定时不够再滚；够了纯函数返回原偏移，不动）。
   */
  private scheduleReveal(): void {
    this.cancelReveal();
    this.revealTimer = setTimeout(() => {
      this.revealTimer = -1;
      this.revealTarget();
    }, REVEAL_DELAY_MS);
    this.settleTimer = setTimeout(() => {
      this.settleTimer = -1;
      this.revealTarget();
    }, REVEAL_SETTLE_MS);
  }

  private cancelReveal(): void {
    if (this.revealTimer >= 0) {
      clearTimeout(this.revealTimer);
      this.revealTimer = -1;
    }
    if (this.settleTimer >= 0) {
      clearTimeout(this.settleTimer);
      this.settleTimer = -1;
    }
  }

  /** 本页显示：订阅窗口键盘高度（窗口没取到先异步取，取到时本页仍显示才订）。 */
  private attachKeyboard(): void {
    this.keyboardWanted = true;
    const win: window.Window | null = this.win;
    if (win !== null) {
      this.subscribeKeyboard(win);
      return;
    }
    if (this.winRequested) {
      return;
    }
    this.winRequested = true;
    try {
      const context: common.Context | undefined = this.getUIContext().getHostContext();
      if (context === undefined) {
        this.winRequested = false;
        return;
      }
      window.getLastWindow(context).then((w: window.Window): void => {
        this.win = w;
        if (this.keyboardWanted && this.active) {
          this.subscribeKeyboard(w);
          // 取窗口期间键盘可能已弹起：补量一次。
          this.scheduleReveal();
        }
      }).catch((): void => {
        // 取不到窗口：只按 Scroll 下边量。
        this.winRequested = false;
      });
    } catch (e) {
      // 上下文不可用：只按 Scroll 下边量。
      this.winRequested = false;
    }
  }

  private subscribeKeyboard(win: window.Window): void {
    if (this.keyboardSubscribed) {
      return;
    }
    try {
      win.on('keyboardHeightChange', this.onKeyboard);
      this.keyboardSubscribed = true;
      // 订上时键盘可能已在（如键盘弹着返回本页）：按当前键盘避让区定初值（评审 r4 S3-2）。
      this.model.keyboardShown = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_KEYBOARD).bottomRect.height > 0;
    } catch (e) {
      // 窗口不可用时忽略。
    }
  }

  /** 本页隐藏 / 离页：退订键盘高度（只退本页这一个回调）。 */
  private detachKeyboard(): void {
    this.keyboardWanted = false;
    this.model.keyboardShown = false;
    const win: window.Window | null = this.win;
    if (win !== null && this.keyboardSubscribed) {
      try {
        win.off('keyboardHeightChange', this.onKeyboard);
      } catch (e) {
        // 窗口已销毁时忽略。
      }
    }
    this.keyboardSubscribed = false;
  }

  /**
   * 键盘顶（vp，窗口坐标）：应用窗口 TYPE_KEYBOARD 避让区 bottomRect 的顶边。bottomRect 相对应用窗口（设备用例 keyboardTopPx 即
   * 窗口 windowRect.top + bottomRect.top 换屏幕坐标），与 getRectangleById 的 windowOffset 同一坐标系。键盘不在 / 窗口未取到为 -1。
   */
  private keyboardTopVp(ui: UIContext): number {
    const win: window.Window | null = this.win;
    if (win === null) {
      return -1;
    }
    try {
      const kb: window.Rect = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_KEYBOARD).bottomRect;
      if (kb.height <= 0 || kb.width <= 0) {
        return -1;
      }
      return ui.px2vp(kb.top);
    } catch (e) {
      return -1;
    }
  }

  /**
   * 量目标按钮（手机号步 login_get_code，验证码步 login_resend）、获焦输入框、Scroll 可视区（同一窗口坐标，px → vp），交纯函数
   * keyboardRevealOffset 算新偏移，比当前大才滚。只在本步的输入框获焦时做；取不到坐标时不滚。余量 = CouliSpacing.space4（16vp）：验收要求 ≥ 12vp，多留 4vp 给像素取整与键盘候选栏高度抖动（评审 r3 S3）。
   */
  private revealTarget(): void {
    const codeStep: boolean = this.model.step === LoginModel.STEP_CODE;
    const focusId: string = codeStep ? ID_CODE : ID_PHONE;
    if (!this.active || this.focusedInput !== focusId) {
      return;
    }
    try {
      const ui: UIContext = this.getUIContext();
      const utils: ComponentUtils = ui.getComponentUtils();
      const view: componentUtils.ComponentInfo = utils.getRectangleById(ID_SCROLL);
      const target: componentUtils.ComponentInfo = utils.getRectangleById(codeStep ? ID_RESEND : ID_GET_CODE);
      const focus: componentUtils.ComponentInfo = utils.getRectangleById(focusId);
      const offset: number = this.scroller.currentOffset().yOffset;
      // 可视区下边 = min(Scroll 下边, 键盘顶)：RESIZE 后 Scroll 下边未必恰在键盘顶（C3 查因原因 1），键盘不在时只用 Scroll 下边。
      const scrollBottom: number = ui.px2vp(view.windowOffset.y + view.size.height);
      const kbTop: number = this.keyboardTopVp(ui);
      const viewBottom: number = kbTop >= 0 ? Math.min(scrollBottom, kbTop) : scrollBottom;
      const input: KeyboardRevealInput = {
        targetTop: ui.px2vp(target.windowOffset.y),
        targetBottom: ui.px2vp(target.windowOffset.y + target.size.height),
        focusTop: ui.px2vp(focus.windowOffset.y),
        viewTop: ui.px2vp(view.windowOffset.y),
        viewBottom: viewBottom,
        margin: CouliSpacing.space4,
        offset: offset,
        maxOffset: this.liveMaxOffset(utils, ui, offset, scrollBottom)
      };
      const next: number = keyboardRevealOffset(input);
      if (next > offset) {
        this.scroller.scrollTo({ xOffset: 0, yOffset: next, animation: false });
      }
    } catch (e) {
      // 控件尚未布局：不滚。
    }
  }

  /**
   * 最大可滚偏移（vp），按此刻布局实时量：当前偏移 + 内容 Column 底边超出 Scroll 下边的距离（C3 查因原因 2：onAreaChange 缓存可能过时）。
   * 量不到内容时退回 onAreaChange 缓存值。
   */
  private liveMaxOffset(utils: ComponentUtils, ui: UIContext, offset: number, scrollBottom: number): number {
    const cached: number = Math.max(0, this.contentHeight - this.viewportHeight);
    try {
      const content: componentUtils.ComponentInfo = utils.getRectangleById(ID_CONTENT);
      if (content.size.height <= 0) {
        return cached;
      }
      const contentBottom: number = ui.px2vp(content.windowOffset.y + content.size.height);
      return offset + Math.max(0, contentBottom - scrollBottom);
    } catch (e) {
      return cached;
    }
  }

  /** 系统返回：验证码步先回手机号步；手机号步交给导航关闭页面。 */
  systemBack(): boolean {
    if (this.model.step === LoginModel.STEP_CODE) {
      this.backToPhone();
      return true;
    }
    return false;
  }

  private t(key: string): string {
    return this.config.texts.text(key);
  }

  private fmt(key: string, name: string, value: string): string {
    const vars: Map<string, string> = new Map<string, string>();
    vars.set(name, value);
    return this.config.texts.format(key, vars);
  }

  // ---------------------------------------------------------------- 计时

  /**
   * 按当前时钟与当前号码的截止时间重算倒计时、发码限流与登录限流；还有没到期的就（重新）启动每秒刷新，否则停掉。
   * 进入验证码步、发码结果、换号、页面重新出现时都调（F-HM-09，APP-05a 共性 20、21）。
   */
  private refreshTimers(): void {
    this.tick();
    if (this.timer < 0 && this.timerNeeded()) {
      this.timer = setInterval(() => this.tick(), 1000);
    }
  }

  private timerNeeded(): boolean {
    return this.config.service.sendState(this.model.phoneText).needsTimer(this.pageFlow.code.rateLimited
      || this.model.now < this.oauthUntil);
  }

  private tick(): void {
    const now: number = this.config.clock();
    this.model.now = now;
    const state: LoginSendState = this.config.service.sendState(this.model.phoneText);
    this.model.countdown = state.countdownSec;
    // 同一号码的等待走完时读屏播报一次（BR-TEXT-14 login.code.can_resend）；不逐秒播报，换号不播报。
    this.announceSend(this.sendAnnouncer.tick(this.model.phoneText, state.countdownSec + state.rateLimitedSec));
    this.announceSend(this.sendAnnouncer.limitedNotice(state.rateLimitedSec));
    if (!this.timerNeeded()) {
      this.stopTimer();
    }
  }

  private announceSend(announcement: AuthAnnouncement | null): void {
    if (announcement !== null && this.active) {
      CouliAnnounce.say(this.getUIContext(), this.t(announcement.textKey));
    }
  }

  private stopTimer(): void {
    if (this.timer >= 0) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  private rateLimitChanged(): void {
    this.model.rateLimitStamp++;
    this.refreshTimers();
  }

  /** 当前号码的发码入口是否因 42901 禁用（按号码读 LoginService；读 rateLimitStamp / now / phoneText 让界面随之刷新）。 */
  private sendRateLimited(): boolean {
    return this.rateLimitedSec() > 0;
  }

  private rateLimitedSec(): number {
    return this.model.rateLimitStamp >= 0 && this.model.now >= 0
      ? this.config.service.sendState(this.model.phoneText).rateLimitedSec : 0;
  }

  private waitText(baseKey: string): string {
    const wait: SendWaitText = SendWaitText.of(baseKey, this.rateLimitedSec());
    return this.fmt(wait.textKey, wait.name, String(wait.value));
  }

  private resendText(): string {
    if (this.model.countdown > 0) {
      return this.fmt(LoginKeys.CODE_COUNTDOWN, 'n', String(this.model.countdown));
    }
    return this.sendRateLimited() ? this.waitText(SendWaitText.RESEND) : this.t(LoginKeys.CODE_RESEND);
  }

  /** 手机号页的【获取验证码】：发码限流中只有这个号码还有有效的已收验证码时可点（点了回验证码步，R3-01）。 */
  private phoneEntryDisabled(): boolean {
    return this.sendRateLimited() && this.config.service.issuedCodeRemainingSec(this.model.phoneText) <= 0;
  }

  // ---------------------------------------------------------------- 协议

  /** 勾选框报来的新值（AgreementCheckRow.onChange，同值不报）。 */
  private setAgreement(checked: boolean): void {
    if (this.quickScreen === LoginFirstScreen.QUICK_LOGIN && this.config.quickLogin !== null) {
      if (checked) {
        this.config.quickLogin.check();
      } else {
        this.config.quickLogin.uncheck();
      }
      this.model.agreed = this.pageFlow.agreement.checked;
      return;
    }
    if (checked && !this.pageFlow.agreement.checked) {
      this.pageFlow.agreement.check();
    } else if (!checked && this.pageFlow.agreement.checked) {
      this.pageFlow.agreement.uncheck();
    }
    this.model.agreed = this.pageFlow.agreement.checked;
  }

  /** 协议链接（文字取字典，键 = routes.json Agreement.type）：协议行与确认框共用。 */
  private agreementLinks(): CouliDialogLink[] {
    const links = [new CouliDialogLink(this.t(LoginKeys.AGREE_AGREEMENT), AGREEMENT_TYPE),
      new CouliDialogLink(this.t(LoginKeys.AGREE_PRIVACY), PRIVACY_TYPE)];
    if (this.quickScreen === LoginFirstScreen.QUICK_LOGIN) {
      links.unshift(new CouliDialogLink(this.t('login.huawei.terms'), 'huawei'));
    }
    return links;
  }

  /** 协议句（login.agree.text）：字典里的句子不含某个链接文字时补在句末，协议入口不因改文案而消失（组件只在句中找得到的位置挂链接）。 */
  private agreementMessage(): string {
    let message: string = this.quickScreen === LoginFirstScreen.QUICK_LOGIN ?
      this.t('login.agree.text_huawei') : this.config.agreementSentence.text;
    for (const link of this.agreementLinks()) {
      if (link.text.length > 0 && message.indexOf(link.text) < 0) {
        message = message + ' ' + link.text;
      }
    }
    return message;
  }

  /** Core 已决定是否显示确认框；按钮只转发，不在视图里继续发码。 */
  private showAgreementConfirm(returnFocusId: string): void {
    const keys: AgreementConfirmKeys | null = this.pageFlow.confirm;
    if (keys === null || keys === this.shownConfirm) {
      return;
    }
    this.shownConfirm = keys;
    const options: CouliDialogOptions = new CouliDialogOptions();
    options.title = this.t(keys.titleKey);
    options.message = this.t(keys.bodyKey);
    options.primaryText = this.t(keys.primaryKey);
    options.secondaryText = this.t(keys.secondaryKey);
    options.returnFocusId = returnFocusId;
    options.links = this.agreementLinks();
    options.onLink = (type: string): void => {
      if (!this.active || this.pageFlow.confirm !== keys) {
        return;
      }
      this.cancelAgreement();
      this.shownConfirm = null;
      this.openTerms(type);
    };
    options.onPrimary = (): void => {
      this.shownConfirm = null;
      if (this.active && this.pageFlow.confirm === keys) {
        this.pageAction(this.pageFlow.confirmAgree(), returnFocusId);
      }
    };
    options.onSecondary = (): void => {
      if (this.pageFlow.confirm === keys) {
        this.cancelAgreement();
      }
      this.shownConfirm = null;
    };
    options.onDismissed = options.onSecondary;
    CouliDialog.open(this.getUIContext(), options);
  }

  /** 动作后的 UI 投影与反馈；Promise 内的协议、发码与换步由 Core 完成。 */
  private async pageAction(action: Promise<void>, focusId: string): Promise<void> {
    this.model.sending = true;
    this.model.agreed = this.pageFlow.agreement.checked;
    this.model.phoneError = '';
    try {
      await action;
    } finally {
      this.model.sending = false;
    }
    if (!this.active) {
      return;
    }
    this.model.entryStamp++;
    const stepBefore: string = this.model.step;
    this.model.step = this.pageFlow.step;
    if (this.model.step !== stepBefore) {
      // 换步（进验证码步时 login_code 默认焦点弹键盘）：等新步布局落定再把本步目标按钮滚进可视区。
      this.scheduleReveal();
    }
    this.model.codeText = this.pageFlow.code.code;
    this.model.codeError = '';
    this.model.agreed = this.pageFlow.agreement.checked;
    this.model.sentTo = PhoneNumber.masked(PhoneNumber.normalize(this.pageFlow.phone).normalized ?? '');
    this.refreshTimers();
    this.showAgreementConfirm(focusId);
    const feedback: SendCodeOutcome | null = this.pageFlow.sendFeedback;
    if (feedback !== null && feedback !== this.shownFeedback) {
      // 验证码步（点重新获取）遇手机号错误：login_phone 没挂载，移焦会落空，只走下面的 toast（不重复播报）。
      if (feedback.field === 'phone' && this.model.step === LoginModel.STEP_PHONE) {
        this.fieldError(true, this.t(feedback.textKey ?? 'error.20001'));
      }
      if (feedback.stateRaw === SmsCountdown.STATE_RATE_LIMITED) {
        // 42901 不弹轻提示：红字常驻在输入框下（sendLimitedNotice），播报在 tick 里随红字出现。
        this.scheduleReveal();
      } else if (feedback.field !== 'phone' || this.model.step === LoginModel.STEP_CODE) {
        this.toast(feedback.textKey, feedback.trace6);
      }
      if (feedback.route !== null) {
        this.config.open(feedback.route, {});
      }
    }
    this.shownFeedback = feedback;
  }

  private requestCode(): void {
    this.pageAction(this.pageFlow.tapGetCode(), ID_GET_CODE);
  }

  private continueEntry(): PhoneEntry | null {
    const entry: PhoneEntry = this.config.service.continueEntry(this.model.phoneText);
    return entry.kind === PhoneEntry.CONTINUE ? entry : null;
  }

  /** 输入、粘贴和系统填充共用这一个入口；不在视图里调用 login 或重试。 */
  private inputCode(value: string): void {
    const before: string = this.model.codeText;
    const pending: Promise<CodeSubmitResult> | null = this.pageFlow.code.input(value);
    this.model.codeText = this.pageFlow.code.code;
    // D10-1570：错误后程序清码会引起一次 onChange('')，那次不清错误；只有用户新的非空输入才清（重新发码在 pageAction 里清）。
    if (this.model.codeText.length > 0 && this.model.codeText !== before) {
      this.model.codeError = '';
    }
    if (pending !== null) {
      this.model.submitting = true;
      this.showCodeResult(pending);
    }
  }

  private async showCodeResult(pending: Promise<CodeSubmitResult>): Promise<void> {
    let result: CodeSubmitResult;
    try {
      result = await pending;
    } finally {
      this.model.submitting = false;
    }
    const outcome: LoginOutcome = result.outcome;
    // 成功会先关闭页面，仍需交给 entry 展示登录后结果。
    if (!this.active && outcome.stateRaw !== LoginOutcome.LOGGED_IN) {
      return;
    }
    this.model.codeText = this.pageFlow.code.code;
    switch (outcome.stateRaw) {
      case LoginOutcome.LOGGED_IN:
        this.stopTimer();
        this.restoreAvoid();
        this.config.onLoggedIn(outcome);
        return;
      case LoginOutcome.STALE:
      case LoginOutcome.BUSY:
      case LoginOutcome.AGREEMENT_REQUIRED:
      case LoginOutcome.CODE_INCOMPLETE:
        return;
      case 'code_error':
        if (!result.current) {
          // 共性 29：提交期间改了验证码，旧码的错误不显示在新码上。
          return;
        }
        this.fieldError(false, this.t(outcome.textKey ?? 'error.20002'));
        return;
      case 'code_expired':
        if (!result.current) {
          // 共性 29：旧码过期不清空用户新输入的码。
          return;
        }
        this.fieldError(false, this.t(outcome.textKey ?? 'error.20003'));
        return;
      case 'rate_limited':
        this.rateLimitChanged();
        this.toast(outcome.textKey, outcome.trace6);
        return;
      case 'registration_blocked':
        this.showBlocked(outcome);
        return;
      case 'deletion_processing':
        this.showDeletionProcessing();
        return;
      case 'field_error':
        if (outcome.field === 'phone') {
          this.backToPhone();
          this.fieldError(true, this.t(outcome.textKey ?? 'error.20001'));
          return;
        }
        if (outcome.field === 'code') {
          if (result.current) {
            this.fieldError(false, this.t(outcome.textKey ?? 'error.20001'));
          }
          return;
        }
        this.toast(outcome.textKey, outcome.trace6);
        return;
      case 'force_update':
        // 10405：网络层已进强更状态；提示先更新（error.10405.no_account），关闭登录页回到强更页。
        this.stopTimer();
        this.toast(outcome.textKey, outcome.trace6);
        this.config.onForceUpdate();
        return;
      default:
        // session_expired、service_error、network_error 等：提示。
        this.toast(outcome.textKey, outcome.trace6);
    }
  }

  /**
   * FU-HM-A11Y-01 / 02（D10-1231 共性 ②）：字段错误显示在框下，即时播报一次，读屏焦点移到出错的输入框
   * （输入框的读屏说明同时带上这句）。
   */
  private fieldError(phone: boolean, text: string): void {
    if (phone) {
      this.model.phoneError = text;
    } else {
      this.model.codeError = text;
    }
    // 报错文字出现会把目标按钮往下推：键盘在时重新滚一次（评审 r1 S3）。
    this.scheduleReveal();
    const ui: UIContext = this.getUIContext();
    CouliAnnounce.say(ui, text);
    const id: string = phone ? ID_PHONE : ID_CODE;
    setTimeout(() => CouliFocusReturn.accessibilityFocus(ui, id), A11Y_ERROR_DELAY_MS);
  }

  private toast(key: string | null, trace6: string): void {
    const text: string = this.fmt(key ?? LoginKeys.GENERIC, 'trace6', trace6);
    if (text.length > 0) {
      CouliToast.show(this.getUIContext(), text);
    }
  }

  /** LoginCodeBlocked：不建号，手机号保留，验证码清空需重新获取（BR-ID-05、BR-TEXT-14 login.risk_blocked.desc）。 */
  private showBlocked(outcome: LoginOutcome): void {
    this.model.codeText = '';
    const options: CouliDialogOptions = new CouliDialogOptions();
    options.title = this.t(outcome.textKey ?? 'error.44001');
    options.message = this.t(LoginKeys.RISK_BLOCKED_DESC);
    options.primaryText = this.t(LoginKeys.RISK_BLOCKED_OK);
    options.secondaryText = this.t(LoginKeys.APPEAL);
    options.dismissOnMask = false;
    // FU-HM-A11Y-07：系统返回 / 读屏返回手势可关（点遮罩仍不关），焦点回 returnFocusId。
    options.backDismisses = true;
    options.returnFocusId = ID_CODE;
    options.onSecondary = () => this.config.onCustomerService();
    CouliDialog.open(this.getUIContext(), options);
  }

  /** LoginDeletionProcessing：注销处理中的账号不能登录（10007 stage=processing，BR-ID-27）。 */
  private showDeletionProcessing(): void {
    const options: CouliDialogOptions = new CouliDialogOptions();
    options.title = this.t(LoginKeys.DELETION_TITLE);
    options.message = this.t(LoginKeys.DELETION_BODY);
    options.primaryText = this.t(LoginKeys.DELETION_OK);
    options.secondaryText = this.t(LoginKeys.DELETION_CS);
    options.returnFocusId = ID_CODE;
    options.onSecondary = () => this.config.onCustomerService();
    CouliDialog.open(this.getUIContext(), options);
  }

  // ---------------------------------------------------------------- 第三方登录（APP-05b）

  /** 入口显示（FU-HM-0721，共性 28：受限只隐藏业务入口，第三方按适配器可用性）。 */
  private entries(): LoginPageEntries {
    return this.config.entries;
  }

  private providers(): string[] {
    return this.entries().providers;
  }

  private oauthBlocked(): boolean {
    return this.quickBusy || (this.model.rateLimitStamp >= 0 && this.model.now < this.oauthUntil);
  }

  private providerName(provider: string): string {
    return this.t(LoginKeys.PROVIDER_PREFIX + provider);
  }

  /** 点第三方按钮：与短信登录同一套协议确认（未勾选先弹确认框，同意时刻作 consent_at，BR-ID-04 例）。 */
  private tapProvider(provider: string, focusId: string): void {
    if (this.model.oauthBusy || this.oauthBlocked() || this.model.sending || this.model.submitting) {
      return;
    }
    this.pageAction(this.pageFlow.tapOAuth((): Promise<void> => this.loginWith(provider)), focusId);
  }

  private async loginWith(provider: string): Promise<void> {
    const oauth: OAuthLoginService | null = this.config.oauth;
    if (oauth === null) {
      return;
    }
    this.model.oauthBusy = true;
    let outcome: OAuthLoginOutcome;
    try {
      // FU-HM-0729：同时转发页面此刻的同意来源（授权回来时 Core 现读，撤勾则不登录、重新勾选用新时刻）。
      outcome = await oauth.loginWith(provider, this.pageFlow.agreement.consentAtMillis, this.config.restricted,
        (): number | null => this.pageFlow.agreement.consentAtMillis);
    } finally {
      this.model.oauthBusy = false;
    }
    switch (outcome.stateRaw) {
      case OAuthLoginOutcome.LOGGED_IN:
        this.stopTimer();
        this.restoreAvoid();
        this.config.onOAuthLoggedIn(outcome);
        return;
      case OAuthLoginOutcome.CANCELLED:
      case LoginOutcome.STALE:
      case LoginOutcome.BUSY:
      case LoginOutcome.AGREEMENT_REQUIRED:
        // 用户自己取消、离页或迟到：不提示，保留全部登录方式。
        return;
      case OAuthLoginErrorAction.RETRY_AFTER:
        this.oauthUntil = Math.max(this.oauthUntil, this.config.clock() + Math.max(0, outcome.disableMillis));
        this.rateLimitChanged();
        this.oauthToast(outcome, provider);
        return;
      case OAuthLoginErrorAction.FORCE_UPDATE:
        this.stopTimer();
        this.oauthToast(outcome, provider);
        this.config.onForceUpdate();
        return;
      default: {
        // risk_blocked（44001，R1-05）：弹窗给申诉入口（BR-TEXT-14 表 A），不套用短信登录专用说明。
        const feedback: AuthFeedback = AuthFeedback.ofOAuth(outcome);
        if (feedback.kind === AuthFeedback.RISK_DIALOG) {
          this.showOAuthRiskBlocked(feedback, provider);
          return;
        }
        // reauthorize（20004、超时、state 不符：用户重新点一次即重新取尝试）、provider_unavailable（50305：改用其他方式）、
        // unavailable（拉不起）、service_error 等：提示，不自动重试。
        this.oauthToast(outcome, provider);
      }
    }
  }

  /** 第三方登录 44001：标题 error.44001，【知道了】/【联系客服申诉】（统一客服出口）；焦点回到该登录方式按钮。 */
  private showOAuthRiskBlocked(feedback: AuthFeedback, provider: string): void {
    const options: CouliDialogOptions = new CouliDialogOptions();
    options.title = this.t(feedback.textKey ?? AuthFeedback.RISK_KEY);
    options.message = feedback.descKey === null ? '' : this.t(feedback.descKey);
    options.primaryText = this.t(LoginKeys.RISK_BLOCKED_OK);
    options.secondaryText = this.t(LoginKeys.APPEAL);
    options.dismissOnMask = false;
    // FU-HM-A11Y-07：系统返回 / 读屏返回手势可关（点遮罩仍不关），焦点回 returnFocusId。
    options.backDismisses = true;
    options.returnFocusId = 'login_oauth_' + provider;
    options.onSecondary = () => this.config.onCustomerService();
    CouliDialog.open(this.getUIContext(), options);
  }

  private oauthToast(outcome: OAuthLoginOutcome, provider: string): void {
    const vars: Map<string, string> = new Map<string, string>();
    vars.set('trace6', outcome.trace6);
    vars.set('provider_name', this.providerName(provider));
    const text: string = this.config.texts.format(outcome.textKey ?? LoginKeys.GENERIC, vars);
    if (text.length > 0) {
      CouliToast.show(this.getUIContext(), text);
    }
  }

  private backToPhone(): void {
    this.pageFlow.backToPhone();
    this.model.step = this.pageFlow.step;
    this.model.codeText = '';
    this.model.codeError = '';
  }

  // ---------------------------------------------------------------- 界面

  @Builder
  topBar() {
    Row() {
      Row() {
        CouliIcon({ name: this.model.step === LoginModel.STEP_CODE ? 'back' : 'close', iconSize: 24 })
      }
      .width(CouliInteraction.minTouchTarget)
      .height(CouliInteraction.minTouchTarget)
      .justifyContent(FlexAlign.Center)
      .accessibilityGroup(true)
      .accessibilityText(this.t(this.model.step === LoginModel.STEP_CODE ? LoginKeys.BACK : LoginKeys.CLOSE))
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .focusable(true)
      .focusBox(CouliFocus.box)
      .id('login_close')
      .onClick(() => {
        if (this.model.step === LoginModel.STEP_CODE) {
          this.backToPhone();
        } else {
          this.config.onClose();
        }
      })
      Blank()
    }
    .width('100%')
    .padding({ left: CouliSpacing.space2, right: CouliSpacing.space4 })
  }

  /**
   * 协议行（BR-ID-04；A11yFocusLogin-v2、A11yHitLogin-v2）：组件库 AgreementCheckRow——系统圆形 Checkbox（id login_agree_checkbox，
   * 读屏名称 = 整句，角色 / 状态由系统控件报）+ 一段 Text / Span 整句，《用户协议》《隐私政策》是句内链接（点链接只开协议、不勾选）。
   * 勾选圆命中区 48vp（CouliCheckbox 外层 Stack 48×48 占在行内，行高 ≥ 48），不伸出行外：上下与输入框 / 【获取验证码】之间
   * 仍是本列间距（键盘收起 space5、弹起 space2），命中区不重叠（FU-HM-LOGIN-BRAND 交回 §4 核算）。
   */
  @Builder
  agreementRow() {
    AgreementCheckRow({
      checked: this.model.agreed,
      message: this.agreementMessage(),
      links: this.agreementLinks(),
      accessibilityName: this.quickScreen === LoginFirstScreen.QUICK_LOGIN ?
        this.agreementMessage() : this.config.agreementSentence.accessibilityText,
      controlId: ROW_ID_CHECKBOX,
      linkIdPrefix: LINK_ID_PREFIX,
      onChange: (checked: boolean) => this.setAgreement(checked),
      onLink: (type: string) => this.openTerms(type)
    })
  }

  @Builder
  phoneField() {
    Column({ space: CouliSpacing.space2 }) {
      Text(this.t(LoginKeys.PHONE_LABEL))
        .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
        .accessibilityLevel('no')
      Row() {
        Text(this.t(LoginKeys.PHONE_PREFIX))
          .attributeModifier(new CouliTextModifier(CouliTypography.title, CouliColors.textPrimary))
          .padding({ left: CouliSpacing.space4, right: CouliSpacing.space3 })
          .accessibilityLevel('no')
        Divider().vertical(true).height(24).color(CouliColors.borderSubtle)
        TextInput({ text: this.model.phoneText, placeholder: this.t(LoginKeys.PHONE_PLACEHOLDER) })
          // F-HM-08（APP-05a 共性 15，BR-ID-05）：不预先过滤或截断字符——InputType.PhoneNumber 会吞掉字母等字符、maxLength
          // 会截断粘贴，改为普通输入，原样交给 PhoneNumber.normalize 校验（含非法字符报 phone_invalid）。
          .type(InputType.Normal)
          .fontSize(CouliTypography.title.fontSize)
          .fontColor(CouliColors.textPrimary)
          .backgroundColor(Color.Transparent)
          .layoutWeight(1)
          // FU-HM-LOGIN-PHONE-LAYOUT ②：高度随字号增长（200% 时固定 52vp 会把数字上下截掉），最小 52。
          .constraintSize({ minHeight: INPUT_HEIGHT })
          .accessibilityText(this.t(LoginKeys.PHONE_LABEL) + ' ' + this.t(LoginKeys.PHONE_PREFIX))
          // FU-HM-A11Y-02：错误说明关联到输入框。
          .accessibilityDescription(this.model.phoneError)
          .id(ID_PHONE)
          .onFocus(() => this.inputFocused(ID_PHONE))
          .onBlur(() => this.inputBlurred(ID_PHONE))
          .onChange((value: string) => {
            if (value !== this.model.phoneText) {
              this.model.phoneText = value;
              this.model.phoneError = '';
              // 换号：作废在途发码（旧号的结果不再改页面）；发码状态随号码切换（F-HM-09）。
              this.pageFlow.phone = value;
              this.refreshTimers();
            }
          })
        if (this.model.phoneText.length > 0) {
          Row() {
            CouliIcon({ name: 'close', iconSize: 18, color: CouliColors.textSecondary })
          }
          .width(CouliInteraction.minTouchTarget)
          .height(CouliInteraction.minTouchTarget)
          .justifyContent(FlexAlign.Center)
          .accessibilityGroup(true)
          .accessibilityText(this.t(LoginKeys.PHONE_CLEAR))
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .onClick(() => {
            this.model.phoneText = '';
            this.pageFlow.phone = '';
            this.refreshTimers();
          })
        }
      }
      .width('100%')
      .constraintSize({ minHeight: INPUT_HEIGHT })
      .borderRadius(CouliRadius.button)
      .border({ width: 1, color: this.model.phoneError.length > 0 ? CouliColors.statusErrorText : CouliColors.borderControl })
      .backgroundColor(CouliColors.backgroundSurface)
      if (this.model.phoneError.length > 0) {
        Text(this.model.phoneError)
          .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.statusErrorText))
          .accessibilityRole(AccessibilityRoleType.TEXT)
      }
      this.sendLimitedNotice()
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  /** 发码限流期间常驻，等待走完或换成没被限流的号码时消失（BR-TEXT-14）。 */
  @Builder
  sendLimitedNotice() {
    if (this.sendRateLimited()) {
      Text(this.t(SendWaitText.NOTICE))
        .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.statusErrorText))
        .accessibilityRole(AccessibilityRoleType.TEXT)
        .width('100%')
        .id(ID_SEND_LIMITED)
    }
  }

  /** 圆形图标 + 短标签的第三方按钮（Login 画板「微信」：48vp 圆、描边、下方 12 号标签；整体一个读屏单元）。 */
  @Builder
  providerButton(provider: string) {
    Column({ space: CouliSpacing.space1 }) {
      Row() {
        if (this.model.oauthBusy) {
          LoadingProgress().width(24).height(24).color(CouliColors.textSecondary)
        } else {
          CouliIcon({ name: 'chat', iconSize: 24, color: CouliColors.textSecondary })
        }
      }
      .width(CouliInteraction.minTouchTarget)
      .height(CouliInteraction.minTouchTarget)
      .justifyContent(FlexAlign.Center)
      .borderRadius(CouliRadius.pill)
      .border({ width: 1, color: CouliColors.borderSubtle })
      .backgroundColor(CouliColors.backgroundSurface)
      Text(this.t(LoginKeys.WECHAT_SHORT))
        .attributeModifier(new CouliTextModifier(CouliTypography.caption, CouliColors.textSecondary))
    }
    .constraintSize({ minWidth: 64, minHeight: CouliInteraction.minTouchTarget })
    .opacity(this.oauthBlocked() ? 0.4 : 1)
    .accessibilityGroup(true)
    .accessibilityText(this.t(LoginKeys.WECHAT))
    .accessibilityDescription(this.entries().lastMethod === provider ? this.t(LoginKeys.LAST_METHOD) : '')
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .enabled(!this.oauthBlocked())
    .focusable(true)
    .focusBox(CouliFocus.box)
    .id('login_oauth_' + provider)
    .onClick(() => this.tapProvider(provider, 'login_oauth_' + provider))
  }

  @Builder
  thirdPartySlot() {
    // 「其他登录方式」（Login 画板的第三方按钮区；鸿蒙按 LoginPublicHarmony）。微信按钮只在适配器可用、本机装了微信（检测未知
    // 按照常显示）时出现（BR-ID-04 细则）：鸿蒙正式适配器不可用，Release 不显示；Debug 假适配器只用于测试与截图。
    // 鸿蒙没有 Apple 登录（向量 appleButton）；华为账号登录在 HM-08，Debug 只放版式占位（showThirdPartySlot）。
    Column({ space: CouliSpacing.space3 }) {
      Row({ space: CouliSpacing.space3 }) {
        Divider().color(CouliColors.borderSubtle).layoutWeight(1)
        Text(this.t(LoginKeys.OTHER_METHODS))
          .attributeModifier(new CouliTextModifier(CouliTypography.caption, CouliColors.textSecondary))
          .accessibilityRole(AccessibilityRoleType.TITLE_BAR)
        Divider().color(CouliColors.borderSubtle).layoutWeight(1)
      }
      .width('100%')
      if (this.providers().length > 0) {
        Row({ space: 40 }) {
          ForEach(this.providers(), (provider: string) => {
            if (provider === OAuthProvider.WECHAT) {
              this.providerButton(provider)
            }
          }, (provider: string) => provider)
        }
        .justifyContent(FlexAlign.Center)
        .width('100%')
      }
      if (this.entries().huaweiPlaceholder) {
        CouliButton({ text: this.t(LoginKeys.HUAWEI), variant: CouliButtonVariant.SECONDARY, fullWidth: true, disabled: false })
      }
    }
    .width('100%')
  }

  @Builder
  helpEntry() {
    if (this.entries().help) {
      Text(this.t(LoginKeys.HELP))
        .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.brandEmphasis, CouliFontWeight.medium))
        .constraintSize({ minHeight: CouliInteraction.minTouchTarget })
        .textAlign(TextAlign.Center)
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .focusable(true)
        .focusBox(CouliFocus.box)
        .id('login_help')
        .onClick(() => this.pageFlow.openCodeHelp())
    }
  }

  @Builder
  pendingInvite() {
    if (this.pendingCode.length > 0 && !this.config.restricted) {
      Column({ space: CouliSpacing.space1 }) {
        Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, justifyContent: FlexAlign.SpaceBetween }) {
          Text(this.fmt('login.pending_invite', 'code', this.pendingCode))
            .id('login_pending_invite')
            .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
          CouliButton({
            text: this.t('login.pending_invite.remove'), buttonId: 'login_remove_invite',
            variant: CouliButtonVariant.TEXT, disabled: this.quickBusy || this.model.sending || this.model.submitting || this.model.oauthBusy,
            onTap: () => {
              if (this.config.pendingInviteRow?.code === this.pendingCode) {
                this.config.removePendingInvite();
              }
              this.syncInvite();
            }
          })
        }
        if (this.rewardText) {
          Text(this.rewardText)
            .id('login_invite_reward')
            .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.brandEmphasis))
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  quickStep() {
    Column({ space: CouliSpacing.space5 }) {
      BrandMark({ variant: BrandMarkVariant.AppIcon })
      Column({ space: CouliSpacing.space1 }) {
        Text(this.quickNumber)
          .attributeModifier(new CouliTextModifier(CouliTypography.heading, CouliColors.textPrimary, CouliFontWeight.bold))
          .accessibilityRole(AccessibilityRoleType.TITLE_BAR)
          .focusable(true)
          .id('login_quick_phone')
          .onAppear(() => CouliFocusReturn.accessibilityFocus(this.getUIContext(), 'login_quick_phone'))
        Text(this.t('login.quick.bound'))
          .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
        if (this.config.quickLogin?.lastMethod === LastLoginMethodStore.HUAWEI_ONE_TAP) {
          Text(this.t(LoginKeys.LAST_METHOD))
            .attributeModifier(new CouliTextModifier(CouliTypography.caption, CouliColors.brandEmphasis))
        }
      }
      this.pendingInvite()
      this.agreementRow()
      Column() {
        if (this.config.quickAction !== null) {
          CouliButton({ text: this.t('login.quick.action'), buttonId: 'login_quick_button', fullWidth: true,
            disabled: this.quickBusy || this.model.oauthBusy, onTap: () => {
              this.config.quickAction?.().catch((): void => this.otherPhone());
            } })
        } else if (this.config.quickPort !== null) {
          this.quickButton(this.config.quickPort as HuaweiQuickLoginPort)
        }
      }
      .width('100%')
      .enabled(!this.quickBusy && !this.model.oauthBusy)
      CouliButton({
        text: this.t('login.quick.other') + (this.config.quickLogin?.lastMethod === LastLoginMethodStore.SMS
          ? ' · ' + this.t(LoginKeys.LAST_METHOD) : ''),
        variant: CouliButtonVariant.SECONDARY, buttonId: 'login_other_phone', fullWidth: true,
        disabled: this.quickBusy || this.model.oauthBusy, onTap: () => this.otherPhone()
      })
      Blank().layoutWeight(1)
      if (this.providers().length > 0) {
        this.thirdPartySlot()
      }
      this.helpEntry()
    }
    .width('100%')
    .constraintSize({ minHeight: '100%' })
    .padding({ top: CouliSpacing.space6, left: CouliSpacing.space4, right: CouliSpacing.space4, bottom: CouliSpacing.space6 })
  }

  @Builder
  phoneStep() {
    // FU-LOGIN-KEYBOARD-AVOID（整轮 C3 / 单跑定位，LKA_DIAG）：200% 字号下手机号框上沿到【获取验证码】下沿约 403vp，键盘上方可视区
    // 只有约 408vp，保输入框整块可见时按钮离键盘只剩约 5vp。键盘弹起时把输入框下方的竖向间距 space5 → space2（两段共省 24vp；品牌块下补 space3，品牌块到输入框仍 20vp）；
    // 输号后输入框按正文字号重排会长高约 10vp（lp-device 第 4 次单跑 9.1vp），故收到 space2 而非 space3，
    // 输入框与按钮都整块可见、按钮离键盘 ≥ 12vp；键盘收起恢复。先例：绑定手机号页键盘弹起时收紧按钮栏内边距（adaptation-a11y-spec §3）。
    // FU-HM-LOGIN-BRAND：协议行换成组件库 AgreementCheckRow（整句一段、勾选命中区在行内）后，200% 整窗宽下协议块由约 232vp 降到约 159vp，
    // 输入框上沿到按钮下沿这一段只会变短，上面的前提更宽裕；品牌标识在输入框上方，不进这一段（核算见 FU-HM-LOGIN-BRAND 交回 §3）。
    Column({ space: this.model.keyboardShown ? CouliSpacing.space2 : CouliSpacing.space5 }) {
      // 品牌标识（FU-HM-LOGIN-BRAND / D10-2762）：组件库 BrandMark 应用图标式（狸橙圆角方块 + 白色图形，规划仓库 design/app-icon 原件；
      // 组件默认 56vp，按 vp 定死不随字号放大，读屏跳过）；外层 Row 只挂测试 id。边长仍 56，键盘避让前提不变。
      // 标识到标题 24vp（space6，有 Logo 的登录画板 LoginPublicHarmony-v2 / LoginSessionExpired-v2：Logo 下 24）。
      Column({ space: CouliSpacing.space6 }) {
        Row() {
          BrandMark({ variant: BrandMarkVariant.AppIcon })
        }
        .id(ID_BRAND)
        Text(this.t(LoginKeys.TITLE))
          .attributeModifier(new CouliTextModifier(CouliTypography.heading, CouliColors.textPrimary, CouliFontWeight.bold))
          .accessibilityRole(AccessibilityRoleType.TITLE_BAR)
          .focusable(true)
          .id(ID_TITLE)
          .onAppear(() => CouliFocusReturn.accessibilityFocus(this.getUIContext(), ID_TITLE))
      }
      .width('100%')
      // 键盘弹起时列间距收到 space2，这里补回 space3，品牌块到手机号框仍是 20vp：只收紧输入框下方两段，避免先按宽布局滚到
      // 输入框顶贴可视区顶、再收紧时框顶被裁出可视区（评审 r4 S3-1）。
      .margin({ top: CouliSpacing.space4, bottom: this.model.keyboardShown ? CouliSpacing.space3 : 0 })
      this.pendingInvite()
      this.phoneField()
      this.agreementRow()
      CouliButton({
        text: this.phoneEntryDisabled() ? this.waitText(SendWaitText.GET_CODE) : this.t(LoginKeys.GET_CODE),
        fullWidth: true,
        loading: this.model.sending,
        disabled: this.phoneEntryDisabled(),
        buttonId: ID_GET_CODE,
        onTap: () => this.requestCode()
      })
      // F-HM-08（APP-05a 共性 16）：独立的「继续输入验证码」入口——这个号码可能收到、仍有效的码就显示，不看能否重发
      // （发码 50401 等结果不确定时同样提供）。entryStamp 让发码结束后重新判断。
      if (this.model.entryStamp >= 0 && this.continueEntry() !== null) {
        Text(this.t(LoginKeys.CONTINUE_CODE))
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.brandEmphasis))
          .constraintSize({ minHeight: CouliInteraction.minTouchTarget })
          .textAlign(TextAlign.Center)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .focusable(true)
          .focusBox(CouliFocus.box)
          .id('login_continue_code')
          .onClick(() => this.pageAction(this.pageFlow.tapContinue(), 'login_continue_code'))
      }
      Blank().layoutWeight(1)
      if (this.entries().thirdPartySlot) {
        this.thirdPartySlot()
      }
      this.helpEntry()
    }
    .width('100%')
    .constraintSize({ minHeight: '100%' })
    .padding({ left: CouliSpacing.space4, right: CouliSpacing.space4, bottom: CouliSpacing.space6 })
  }

  /**
   * 6 个验证码格子（R1-07）：格宽按可用宽度分配（320vp 宽也在一行内），数字字号随系统字号放大但不超过格子容纳得下的大小，
   * 格高随字号增高（CodeCellLayout）；六位都完整可见。上面盖一个透明输入框。
   */
  @Builder
  codeBoxes() {
    Stack() {
      Row() {
        ForEach([0, 1, 2, 3, 4, 5], (index: number) => {
          Text(index < this.model.codeText.length ? this.model.codeText.charAt(index) : '')
            .fontSize(this.codeLayout().fontSize + 'vp')
            .lineHeight(this.codeLayout().cellHeight + 'vp')
            .fontColor(CouliColors.textPrimary)
            .fontWeight(CouliFontWeight.bold)
            .fontFeature(TABULAR_FEATURE)
            .maxLines(1)
            .textAlign(TextAlign.Center)
            .width(this.codeLayout().cellWidth)
            .height(this.codeLayout().cellHeight)
            .borderRadius(CouliRadius.button)
            .border({
              width: index === this.model.codeText.length ? 2 : 1,
              color: index === this.model.codeText.length ? CouliColors.focusRing :
                (this.model.codeError.length > 0 ? CouliColors.statusErrorText : CouliColors.borderControl)
            })
            .backgroundColor(CouliColors.backgroundSurface)
        }, (index: number) => String(index))
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)
      .accessibilityLevel('no-hide-descendants')
      // 一个透明的输入框盖在 6 个格子上：读屏读「验证码，文本框，已输入的数字」，键盘只弹数字。
      TextInput({ text: this.model.codeText })
        .type(InputType.Number)
        .maxLength(CodeInput.LENGTH)
        .opacity(0.01)
        .fontColor(Color.Transparent)
        .placeholderColor(Color.Transparent)
        .caretColor(Color.Transparent)
        .width('100%')
        .height(this.codeLayout().cellHeight)
        .accessibilityText(this.t(LoginKeys.CODE_LABEL))
        // FU-HM-A11Y-01：错误说明关联到输入框。
        .accessibilityDescription(this.model.codeError)
        .id(ID_CODE)
        .defaultFocus(true)
        .enabled(!this.model.sending)
        .onFocus(() => this.inputFocused(ID_CODE))
        .onBlur(() => this.inputBlurred(ID_CODE))
        .onChange((value: string) => this.inputCode(value))
    }
    .width('100%')
    .onAreaChange((_old: Area, now: Area) => {
      this.codeAreaWidth = now.width as number;
    })
  }

  private codeLayout(): CodeCellLayout {
    return CodeCellLayout.compute(this.codeAreaWidth, CodeInput.LENGTH, this.fontScale.scale);
  }

  @Builder
  codeStep() {
    Column({ space: CouliSpacing.space5 }) {
      Column({ space: CouliSpacing.space2 }) {
        Text(this.t(LoginKeys.CODE_TITLE))
          .attributeModifier(new CouliTextModifier(CouliTypography.heading, CouliColors.textPrimary, CouliFontWeight.bold))
          .accessibilityRole(AccessibilityRoleType.TITLE_BAR)
        Text(this.fmt(LoginKeys.CODE_SENT_TO, 'phone', this.model.sentTo))
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textSecondary))
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .margin({ top: CouliSpacing.space4 })
      this.codeBoxes()
      if (this.model.codeError.length > 0) {
        Text(this.model.codeError)
          .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.statusErrorText))
          .width('100%')
      }
      this.sendLimitedNotice()
      // FU-HM-LOGIN-PHONE-LAYOUT ③：放不下时倒计时 / 重新获取整项换到下一行，始终是系统按钮外观，不截断、不缩字。
      // 受限登录没有「收不到验证码？」时这一行只有按钮，用 End 保持旧版 Row + Blank 的靠右。
      Flex({ wrap: FlexWrap.Wrap, justifyContent: this.entries().help ? FlexAlign.SpaceBetween : FlexAlign.End,
        alignItems: ItemAlign.Center }) {
        if (this.entries().help) {
          Text(this.t(LoginKeys.CODE_HELP))
            .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.brandEmphasis))
            .constraintSize({ minHeight: CouliInteraction.minTouchTarget })
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .focusable(true)
            .focusBox(CouliFocus.box)
            .id('login_code_help')
            .onClick(() => this.pageFlow.openCodeHelp())
        }
        CouliButton({
          text: this.resendText(),
          variant: CouliButtonVariant.SECONDARY,
          buttonSize: CouliButtonSize.COMPACT,
          loading: this.model.sending,
          disabled: this.model.countdown > 0 || this.sendRateLimited() || this.model.submitting,
          buttonId: ID_RESEND,
          onTap: () => {
            this.pageAction(this.pageFlow.tapResend(), ID_RESEND);
          }
        })
      }
      .width('100%')
      Blank().layoutWeight(1)
      this.helpEntry()
    }
    .width('100%')
    .constraintSize({ minHeight: '100%' })
    .padding({ left: CouliSpacing.space4, right: CouliSpacing.space4, bottom: CouliSpacing.space6 })
  }

  build() {
    Column() {
      this.topBar()
      Scroll(this.scroller) {
        // F-HM-08（APP-05a 共性 17，03 §10.4）：大屏上内容限宽并水平居中（Scroll 的 Alignment.Top 即上方居中）。
        Column() {
          if (this.quickScreen === LoginFirstScreen.PENDING) {
            Column({ space: CouliSpacing.space4 }) {
              LoadingProgress().accessibilityText(this.t('login.quick.loading'))
              CouliButton({ text: this.t('login.quick.other'), buttonId: 'login_skip_quick',
                variant: CouliButtonVariant.TEXT, onTap: () => this.otherPhone() })
            }
            .width('100%')
            .padding(CouliSpacing.space6)
          } else if (this.quickScreen === LoginFirstScreen.QUICK_LOGIN) {
            this.quickStep()
          } else if (this.model.step === LoginModel.STEP_CODE) {
            this.codeStep()
          } else {
            this.phoneStep()
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: CouliLayout.maxContentWidth })
        .id(ID_CONTENT)
        .onAreaChange((_old: Area, now: Area) => {
          // 内容高度变了（输号后出现清空按钮、报错行等把按钮往下推）也要重新把目标按钮滚进来（lp-device 第 3 次单跑：输号后余量 5.7vp）。
          const height: number = now.height as number;
          if (height !== this.contentHeight) {
            this.contentHeight = height;
            this.scheduleReveal();
          }
        })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Top)
      .edgeEffect(EdgeEffect.None)
      .scrollBar(BarState.Off)
      .id(ID_SCROLL)
      .onAreaChange((_old: Area, now: Area) => {
        // FU-LOGIN-KEYBOARD-AVOID：RESIZE 下键盘弹起 / 收起即可视区变高变矮，变了就重新把目标按钮滚进来。
        const height: number = now.height as number;
        if (height !== this.viewportHeight) {
          this.viewportHeight = height;
          this.scheduleReveal();
        }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(CouliColors.backgroundCanvas)
  }
}
