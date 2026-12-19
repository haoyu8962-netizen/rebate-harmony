import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  ApiClient, ApiClientSearchPort, ApiOutcome, ApiRequest, ApiResult, AppConfig, AuthManageController, AuthSheetCounter,
  BaichuanAdapter, BaichuanAuthResult, BaichuanInstruction, BaichuanStepReport, ConfigStore, ConsentResume,
  HelpLink, JumpPorts, JumpTipService, LinkJumpContractResult, LinkJumpEvents, LinkJumpSink, LocalDataCleaner, LoginService,
  OpenPurchaseController, PlatformPurchase, PlatformStatusOverrides,
  PURCHASE_PENDING_ACTION, PurchaseDeps, PurchaseEnv, PurchasePending, SdkBaichuanAdapter, SearchApiPort, TradeJson,
  TradeJumpExecutor, TransportFailure
} from 'core';
import {
  ClientEvents, ClientEvent, EventLinkJumpInstalled, EventLinkJumpPhase, EventLinkJumpSdkOpenBy, EventLinkJumpStep,
  EventLinkJumpUnionPlatform
} from 'generated';
import { BuildVariant } from 'entry/ets/variant/BuildVariant';
import { BaichuanVariant } from 'entry/ets/variant/BaichuanVariant';
import { AppClientCore } from '../clientcore/AppClientCore';
import { AppLogin } from '../login/AppLogin';
import { AppNetwork } from '../network/AppNetwork';
import { AppRouting } from '../routing/AppRouting';
import { AppClipboard } from '../clipboard/AppClipboard';
import { HarmonyJumpPorts } from './HarmonyJumpPorts';

const DOMAIN: number = 0x0000;
const TAG: string = 'CouliTrade';
/** link_jump 公共字段 page：购买从详情或搜索结果发起都记 ProductDetail（events.yaml 未规定，rule-gaps A14 同口径）。 */
const LINK_JUMP_PAGE: string = 'ProductDetail';

/** 网络组合之前的端口：一律当网络失败（不发任何请求）。 */
class UnavailableTradePort implements SearchApiPort {
  request(_request: ApiRequest): Promise<ApiResult> {
    return Promise.resolve(new ApiResult(ApiOutcome.NETWORK_ERROR, -1, '', {}, '', 0, TransportFailure.DISCONNECT, null,
      null, null));
  }

  cancelOwned(_owner: () => boolean): number {
    return 0;
  }
}

/** 每次现取网络端口（网络组合在 EntryAbility.onCreate 之后才有）。 */
class LiveTradePort implements SearchApiPort {
  private port(): SearchApiPort {
    const client: ApiClient | null = AppNetwork.client;
    return client === null ? new UnavailableTradePort() : new ApiClientSearchPort(client);
  }

  request(request: ApiRequest): Promise<ApiResult> {
    return this.port().request(request);
  }

  cancelOwned(owner: () => boolean): number {
    return this.port().cancelOwned(owner);
  }
}

/** link_jump → Tracker 本地队列（业务代码只能调生成函数，03 §4.7；上报 sink 仍为 TODO(N-20)）。字段不在枚举里的不上报。 */
class TrackerLinkJumpSink implements LinkJumpSink {
  report(fields: Record<string, Object>, receipt?: BaichuanStepReport): void {
    const phase: EventLinkJumpPhase | null = TrackerLinkJumpSink.phase(TradeJson.text(fields, 'phase'));
    const platform: EventLinkJumpUnionPlatform | null =
      TrackerLinkJumpSink.platform(TradeJson.text(fields, 'union_platform'));
    const step: EventLinkJumpStep | null = TrackerLinkJumpSink.step(TradeJson.text(fields, 'step'));
    // events version 6：步骤结果词经 core 纯函数换成契约 result + failure_reason（LOCK-harmony Q8；TODO(N-20) 见 LinkJumpEvents.toContract）。
    const result: LinkJumpContractResult | null = LinkJumpEvents.toContract(TradeJson.text(fields, 'result'));
    if (phase === null || platform === null || step === null || result === null) {
      return;
    }
    const installed: EventLinkJumpInstalled | null = TrackerLinkJumpSink.installed(TradeJson.text(fields, 'installed'));
    try {
      const sdk: boolean = platform === EventLinkJumpUnionPlatform.TAOBAO && step === EventLinkJumpStep.SDK;
      let mode: EventLinkJumpSdkOpenBy | null = null;
      if (sdk && phase === EventLinkJumpPhase.PURCHASE) {
        if (receipt?.mode === 'url') {
          mode = EventLinkJumpSdkOpenBy.URL;
        } else if (receipt?.mode === 'code') {
          mode = EventLinkJumpSdkOpenBy.CODE;
        }
      }
      const error: string | null = sdk && result.failureReason !== null ? (receipt?.error ?? null) : null;
      const event: ClientEvent = ClientEvents.linkJump(LINK_JUMP_PAGE, phase, platform, step, result.result,
        TradeJson.text(fields, 'attempt_id'), TradeJson.text(fields, 'link_id'), result.failureReason, mode, error,
        TradeJson.fen(fields, 'duration_ms'), installed);
      AppClientCore.shared.track(event);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, '%{public}s', 'link_jump rejected by generator');
    }
  }

  private static phase(raw: string | null): EventLinkJumpPhase | null {
    return raw === 'purchase' ? EventLinkJumpPhase.PURCHASE : (raw === 'startup' ? EventLinkJumpPhase.STARTUP : null);
  }

  private static platform(raw: string | null): EventLinkJumpUnionPlatform | null {
    switch (raw) {
      case 'taobao':
        return EventLinkJumpUnionPlatform.TAOBAO;
      case 'jd':
        return EventLinkJumpUnionPlatform.JD;
      case 'pdd':
        return EventLinkJumpUnionPlatform.PDD;
      case 'meituan':
        return EventLinkJumpUnionPlatform.MEITUAN;
      case 'vip':
        return EventLinkJumpUnionPlatform.VIP;
      case 'douyin':
        return EventLinkJumpUnionPlatform.DOUYIN;
      case 'eleme':
        return EventLinkJumpUnionPlatform.ELEME;
      case 'kuaishou':
        return EventLinkJumpUnionPlatform.KUAISHOU;
      case 'suning':
        return EventLinkJumpUnionPlatform.SUNING;
      default:
        return null;
    }
  }

  private static step(raw: string | null): EventLinkJumpStep | null {
    switch (raw) {
      case 'sdk':
        return EventLinkJumpStep.SDK;
      case 'scheme':
        return EventLinkJumpStep.SCHEME;
      case 'universal_link':
        return EventLinkJumpStep.UNIVERSAL_LINK;
      case 'h5':
        return EventLinkJumpStep.H5;
      case 'copy_tpwd':
        return EventLinkJumpStep.COPY_TPWD;
      default:
        return null;
    }
  }

  private static installed(raw: string | null): EventLinkJumpInstalled | null {
    return raw === 'true' ? EventLinkJumpInstalled.TRUE
      : (raw === 'false' ? EventLinkJumpInstalled.FALSE : (raw === 'unknown' ? EventLinkJumpInstalled.UNKNOWN : null));
  }
}

/** 购买 pending_action：Router 的同一份本地记录（BR-ID-10：只存 1 条、10 分钟、完成一步重新计时、退出登录清除）。 */
class RouterPurchasePending implements PurchasePending {
  register(params: Record<string, Object>): boolean {
    return AppRouting.shared.router.registerAction(PURCHASE_PENDING_ACTION, params);
  }

  peek(): Record<string, Object> | null {
    return AppRouting.shared.router.pendingAction(PURCHASE_PENDING_ACTION);
  }

  stepDone(): void {
    AppRouting.shared.router.markActionStepDone(PURCHASE_PENDING_ACTION);
  }

  clear(): void {
    AppRouting.shared.router.clearAction(PURCHASE_PENDING_ACTION);
  }

  /** FU-HM-0720（共性 19）：与 Router 自动恢复入口同一个暂缓（LoginService.pendingHeld，绑定在当前会话世代上）。 */
  held(): boolean {
    return AppRouting.shared.router.pendingHold();
  }
}

/**
 * 百川会话清理项（HM-17 plan §4.6）：切换环境 / 覆盖安装对账（cleanAll）时清账号标记，本进程调起过授权才 logout（D10-3927）。撤回同意不走这里（cleanOnly 只跑
 * 撤回名单），撤回走 setOnWithdrawal 的 onConsentWithdrawn。
 */
class BaichuanSessionCleaner implements LocalDataCleaner {
  static readonly NAME: string = 'baichuan_session';
  readonly name: string = BaichuanSessionCleaner.NAME;
  private readonly adapter: BaichuanAdapter;

  constructor(adapter: BaichuanAdapter) {
    this.adapter = adapter;
  }

  clean(): Promise<void> {
    this.adapter.onSessionReset();
    return Promise.resolve();
  }
}

/**
 * 发给一个发起页（购买页 / 授权管理页）的百川适配层：照原样转给本进程那一份，只多带一样东西——本页的晚到令牌接收方。接收方随这次授权
 * 交给 core 适配层（SdkBaichuanAdapter.authorizeFor），只有适配层接受了这次授权才挂上；单飞拒绝、前置检查不过的那次不顶替在途那次
 * （HM-17；D10-3742 Q1、D10-3745、D10-3882 F5）。判了取消之后晚到的令牌只交给发起那次的页面，别的页面就算也开着二选一，也不接。
 */
class InitiatorBaichuan implements BaichuanAdapter {
  private readonly inner: BaichuanAdapter;
  /** 晚到令牌的接收方（发起页建好后接上；页面出栈后恢复成恒 false）。 */
  lateSink: (token: BaichuanAuthResult) => boolean = (_t: BaichuanAuthResult): boolean => false;

  constructor(inner: BaichuanAdapter) {
    this.inner = inner;
  }

  release(): void {
    this.lateSink = (_t: BaichuanAuthResult): boolean => false;
  }

  isReady(): boolean {
    return this.inner.isReady();
  }

  initialize(): boolean {
    return this.inner.initialize();
  }

  retryInitIfFailed(): boolean {
    return this.inner.retryInitIfFailed();
  }

  open(value: string, command?: BaichuanInstruction, failure?: (code: number) => void): Promise<string> {
    return this.inner.open(value, command, failure);
  }

  supportsSdkToken(): boolean {
    return this.inner.supportsSdkToken();
  }

  authorize(appKey: string, alive: () => boolean, permitted: () => boolean): Promise<BaichuanAuthResult> {
    const inner: BaichuanAdapter = this.inner;
    if (inner instanceof SdkBaichuanAdapter) {
      // 读的是此刻的 lateSink：页面出栈 release 之后，挂在在途那次上的接收方也跟着变成恒 false
      return (inner as SdkBaichuanAdapter).authorizeFor(appKey, alive, permitted,
        (token: BaichuanAuthResult): boolean => this.lateSink(token));
    }
    return inner.authorize(appKey, alive, permitted);
  }

  onSessionReset(): void {
    this.inner.onSessionReset();
  }

  onConsentWithdrawn(): void {
    this.inner.onConsentWithdrawn();
  }
}

/** 一个活着的发起页执行器与它的页面可见状态。 */
class LiveController {
  readonly controller: OpenPurchaseController;
  readonly baichuan: InitiatorBaichuan;
  visible: boolean = true;

  constructor(controller: OpenPurchaseController, baichuan: InitiatorBaichuan) {
    this.controller = controller;
    this.baichuan = baichuan;
  }
}

/**
 * App 侧的购买、外跳与授权接线（APP-06b）：
 * - 每个发起页（商品详情、搜索结果）一份 OpenPurchaseController，共用本进程的百川适配层、外跳执行器、AuthSheet 计数、JumpTip 已读与
 *   购买 pending_action（Router 的同一份本地记录）；
 * - link_jump 经 Tracker 本地队列（ClientEvents 生成函数；上报 sink 仍为 TODO(N-20)）；
 * - 登录完成后：登记了购买待办的发起页回到前台时自动执行一次 open（页面 onShown → resumeAfterLogin，BR-ID-10）；
 * - 基本模式下点购买：登记待办后弹补同意；同意会清栈回首页（AppPrivacy 结论变化），这时重开那件商品的详情并自动执行一次购买（H01）；
 * - 平台购买状态：点击结果确认的 50301（overrides，新配置到达前有效，共性第 5、6 条）优先，其次 features.platform_status。
 */
export class AppTrade {
  private static instance: AppTrade | null = null;

  /**
   * 惰性创建（APP-08：模块求值顺序变化后，类体里的静态实例会在 BuildVariant 求值完成之前创建，读 BuildVariant.jumpPorts 报
   * 「BuildVariant is not initialized」；改为第一次使用时创建，与 AppPrivacy.shared、ShellState.shared 同做法）。
   */
  static get shared(): AppTrade {
    if (AppTrade.instance === null) {
      AppTrade.instance = new AppTrade();
    }
    return AppTrade.instance;
  }
  /** 系统外跳能力（attach Ability 上下文用）。 */
  private readonly harmonyPorts: HarmonyJumpPorts = new HarmonyJumpPorts();
  /** 执行器用的外跳端口：Release 就是 harmonyPorts；Debug / Staging 由 BuildVariant 包一层本机假服务的安装状态覆盖（共性第 42 条）。 */
  readonly ports: JumpPorts = BuildVariant.jumpPorts(this.harmonyPorts);
  /** EntryAbility.onCreate 接上的 Ability 上下文（百川 Alibc.init 要 UIAbilityContext；init 在同意之后，那时已经有了）。 */
  private abilityContext: common.UIAbilityContext | null = null;
  /**
   * 本进程的百川适配层（HM-17 plan §4.6）：由构建变体给——桩（Release、整轮的 Debug / Staging、测试包）是 UnavailableBaichuan，
   * 带包 staging 是 core 的 SdkBaichuanAdapter + Alibc 端口。各发起页拿到的是 InitiatorBaichuan 包装（晚到令牌随那次授权交回发起页）。
   * 适配层的缺省晚到接收方恒 false：本进程的授权都经包装、带着自己的接收方发起（执行器不发起授权），没有接收方的一律丢弃（D10-3882 F5）。
   */
  readonly baichuan: BaichuanAdapter = BaichuanVariant.adapter((): common.UIAbilityContext | null => this.abilityContext,
    (): string | null => AppNetwork.client?.sessionAccount() ?? null,
    (code?: number): void => this.executor.reportStartupInitFailed(code),
    (_token: BaichuanAuthResult): boolean => false);
  /** 授权管理页那一份包装。 */
  private authManageBaichuan: InitiatorBaichuan | null = null;
  readonly counter: AuthSheetCounter = new AuthSheetCounter();
  readonly sink: LinkJumpSink = new TrackerLinkJumpSink();
  readonly api: SearchApiPort = new LiveTradePort();
  readonly executor: TradeJumpExecutor = new TradeJumpExecutor(this.ports, this.baichuan, this.sink);
  readonly pending: PurchasePending = new RouterPurchasePending();
  readonly tips: JumpTipService = new JumpTipService(this.api, (): string | null => AppTrade.sessionKey());
  readonly overrides: PlatformStatusOverrides = new PlatformStatusOverrides(
    (): number => AppTrade.store()?.issuedFetchId ?? 0, (): number => AppTrade.store()?.appliedFetchId ?? 0);
  private live: LiveController[] = [];
  private webAction: (() => void) | null = null;

  /** 网页从转链请求开始即占用购买入口，等待授权返回也不能插入第二笔。 */
  beginWeb(cancel: () => void): boolean {
    if (this.webAction !== null || this.live.some((item: LiveController): boolean => item.controller.performing)) {
      return false;
    }
    this.webAction = cancel;
    return true;
  }

  endWeb(cancel: () => void): void {
    if (this.webAction === cancel) {
      this.webAction = null;
    }
  }
  /** 授权管理页的执行器（拼多多授权回来后按前台刷新）。 */
  private authManage: AuthManageController | null = null;
  /** 基本模式下点购买、补同意的弹窗正在等结论。 */
  consentInFlight: boolean = false;
  /** 补同意后重开的详情页要自动执行一次的购买（一次性）。 */
  private consentResume: ConsentResume | null = null;
  /** 补同意前那次点击的购买意图（原 link_id 与报价、返利基准；H-R1-01）：同意后清栈，交给重开的详情页。 */
  private consentOrigin: ConsentResume | null = null;

  /** EntryAbility.onCreate：接上 Ability 上下文（openLink / startAbility）。 */
  start(context: common.UIAbilityContext): void {
    this.harmonyPorts.attach(context);
    this.abilityContext = context;
    this.composeBaichuan();
  }

  /** 已登记百川的清理项与会话结束通知（Ability 在同一进程里重建时 start 会再调，同名替换、不重复登记）。 */
  private baichuanComposed: boolean = false;

  /**
   * 百川的清理与会话结束（HM-17 plan §4.6；不改 AppPrivacy / PrivacyGate）：
   * - 撤回同意：AppConfig.cleaners.setOnWithdrawal → onConsentWithdrawn（清账号标记、调起过授权才 logout，本进程之后不再用 SDK，
   *   D10-3762 (3)、D10-3927）；
   * - 切换环境 / 覆盖安装对账：AppConfig.cleaners.register（cleanAll 才跑）→ onSessionReset；
   * - 退出登录、本机清会话：AppLogin 的会话结束通知 → onSessionReset。没走到这里的换人路径由适配层的账号标记兜底（Q13）。
   */
  private composeBaichuan(): void {
    if (this.baichuanComposed) {
      return;
    }
    this.baichuanComposed = true;
    AppConfig.cleaners.register(new BaichuanSessionCleaner(this.baichuan));
    AppConfig.cleaners.setOnWithdrawal('baichuan_consent', (): void => this.baichuan.onConsentWithdrawn());
    AppLogin.sessionEnded = (): void => this.baichuan.onSessionReset();
  }

  /** 发给一个发起页的百川包装：授权被适配层接受时，本页的接收方随那次授权挂上（晚到令牌只交回发起页）。 */
  private initiatorBaichuan(): InitiatorBaichuan {
    return new InitiatorBaichuan(this.baichuan);
  }

  /** 百川适配层的前后台信号（超时兜底只在授权期间进过后台时计时，plan §4.2.4）。桩不需要。 */
  private baichuanForeground(foreground: boolean): void {
    const core: BaichuanAdapter = this.baichuan;
    if (!(core instanceof SdkBaichuanAdapter)) {
      return;
    }
    const sdk: SdkBaichuanAdapter = core as SdkBaichuanAdapter;
    if (foreground) {
      sdk.onAppForeground();
    } else {
      sdk.onAppBackground();
    }
  }

  /**
   * 百川初始化（只由 PrivacyGate.onConsented 的「联盟」步骤调用）：失败时 phase=startup 上报 sdk_init_failed（BR-ATTR-27）。
   * 同步失败（桩）在这里报；带包的初始化是异步的，异步失败经适配层的 onInitFailed 报同一个 reportStartupInitFailed。
   */
  initializeUnionSdk(): void {
    if (!this.baichuan.initialize()) {
      this.executor.reportStartupInitFailed();
    }
  }

  /** 一个发起页的购买执行器；页面出栈时调 release。 */
  purchaseController(env: PurchaseEnv): OpenPurchaseController {
    const baichuan: InitiatorBaichuan = this.initiatorBaichuan();
    const deps: PurchaseDeps = new PurchaseDeps(this.api, this.executor, this.ports, env, this.pending, this.counter,
      this.tips, BuildVariant.webCodeAuthorizer(), baichuan);
    deps.browserNoticeMillis = BuildVariant.browserNoticeMillis(OpenPurchaseController.BROWSER_NOTICE_MILLIS);
    const controller: OpenPurchaseController = new OpenPurchaseController(deps);
    deps.anotherPurchase = (): boolean => this.webAction !== null ||
      this.live.some((item: LiveController): boolean => item.controller !== controller && item.controller.performing);
    baichuan.lateSink = (token: BaichuanAuthResult): boolean => controller.onLateSdkToken(token);
    this.live.push(new LiveController(controller, baichuan));
    this.hookHoldRelease();
    return controller;
  }

  /** 已向 LoginService 登记「待办暂缓释放」通知（FU-HM-0720，APP-05b 共性 19）。 */
  private holdHooked: boolean = false;

  /** 登记一次「待办暂缓释放」通知：网络组合之后才有 LoginService，第一次建执行器 / 页面可见时登记。 */
  private hookHoldRelease(): void {
    if (this.holdHooked) {
      return;
    }
    const service: LoginService | null = AppLogin.shared.loginService();
    if (service === null) {
      return;
    }
    this.holdHooked = true;
    service.onHoldReleased((): void => this.loginHoldReleased());
  }

  /**
   * 第三方登录后的待办暂缓释放（引导【暂不】/ 关闭、绑定完成、老用户 phone_bound 查清或查询失败交守卫）：显式通知仍可见的发起页再恢复一次
   * ——归属、待办类型、link_id、原键、前台与可购买状态照旧由执行器核对（iOS R1-01 修法）。被盖住的页面回到可见时经 pageVisible 走同一入口。
   */
  private loginHoldReleased(): void {
    for (const l of this.live.slice()) {
      if (l.visible) {
        l.controller.resumeAfterLogin();
      }
    }
  }

  /** 页面出栈：作废执行器；补同意导致的清栈保留补同意待办（H01）。 */
  release(controller: OpenPurchaseController): void {
    controller.leave(this.consentInFlight);
    for (const l of this.live) {
      if (l.controller === controller) {
        l.baichuan.release();
      }
    }
    this.live = this.live.filter((l: LiveController) => l.controller !== controller);
    // 出栈（含强更、补同意清栈）同步移除本页的模态弹层登记：leave 不再发状态通知，不能靠弹层关闭来清（F-HM-15）
    AppClipboard.shared.purchaseModalReleased(controller);
  }

  /** 发起页被盖住 / 回到前台（NavDestination onHidden / onShown）。 */
  pageVisible(controller: OpenPurchaseController, visible: boolean): void {
    for (const l of this.live) {
      if (l.controller === controller) {
        l.visible = visible;
      }
    }
    // 被盖住的发起页上的弹层不算敏感浮层，回到可见再算（F-HM-15）
    AppClipboard.shared.purchaseModalVisible(controller, visible);
    if (visible) {
      controller.onForeground();
      // 登录页关掉、回到发起页：本页登记的购买待办（10001）自动重放一次（BR-ID-10；不在前台时 controller 自己等前台）
      controller.resumeAfterLogin();
    } else {
      controller.onBackground();
    }
  }

  /** 授权管理页的执行器（页面出栈时调 releaseAuthManage）。 */
  authManageController(): AuthManageController {
    const baichuan: InitiatorBaichuan = this.initiatorBaichuan();
    const c: AuthManageController = new AuthManageController(this.api, this.executor, this.ports,
      BuildVariant.webCodeAuthorizer(), baichuan);
    // 授权管理页判取消后的晚到令牌一律丢弃（D10-3745 ④；onLateSdkToken 恒 false）
    baichuan.lateSink = (token: BaichuanAuthResult): boolean => c.onLateSdkToken(token);
    this.authManageBaichuan?.release();
    this.authManageBaichuan = baichuan;
    this.authManage = c;
    return c;
  }

  releaseAuthManage(c: AuthManageController): void {
    c.leave();
    if (this.authManage === c) {
      this.authManage = null;
      this.authManageBaichuan?.release();
      this.authManageBaichuan = null;
    }
  }

  /** App 回到前台 / 进入后台（AuthSheet 计数：后台 ≥ 1800 秒清零，BR-ID-18；发起页的续执行许可）。 */
  onAppForeground(): void {
    this.counter.onForeground();
    this.baichuanForeground(true);
    this.authManage?.onForeground();
    for (const l of this.live.slice()) {
      if (l.visible) {
        l.controller.onForeground();
      }
    }
  }

  onAppBackground(): void {
    if (this.webAction !== null) {
      this.webAction();
    }
    this.counter.onBackground();
    this.baichuanForeground(false);
    // 授权管理页的授权外跳许可同样随进入后台作废（H-R1-03）
    this.authManage?.onBackground();
    for (const l of this.live.slice()) {
      l.controller.onBackground();
    }
  }

  /** 基本模式下点购买：弹补同意（经 Router 的补同意入口，AppPrivacy 记为守卫发起的补同意，仍不同意时删除待办）。 */
  requestConsent(resume: ConsentResume): void {
    this.consentInFlight = true;
    this.consentOrigin = resume;
    AppRouting.shared.navigator.requestConsent();
  }

  /**
   * 隐私结论变化（AppPrivacy.publish 之后调）：补同意等结论时——同意 → 本页还在就让它恢复一次；本页已随清栈出栈就按购买待办重开那件
   * 商品的详情，详情加载出同一件商品后自动执行一次购买（新键，H01）；仍不同意 → Router 已删除待办，这里只收尾。
   */
  privacyDecided(consented: boolean, basicMode: boolean): void {
    if (!this.consentInFlight || (!consented && !basicMode)) {
      return;
    }
    this.consentInFlight = false;
    const origin: ConsentResume | null = this.consentOrigin;
    this.consentOrigin = null;
    if (!consented) {
      return;
    }
    for (const l of this.live.slice()) {
      l.controller.resumeAfterConsent();
    }
    const record: Record<string, Object> | null = this.pending.peek();
    if (record === null || TradeJson.text(record, 'kind') !== OpenPurchaseController.PENDING_CONSENT) {
      return;
    }
    const platform: string | null = TradeJson.text(record, 'platform');
    const productKey: string | null = TradeJson.text(record, 'product_key');
    const linkId: string | null = TradeJson.text(record, 'link_id');
    this.pending.clear();
    if (platform === null || productKey === null || linkId === null) {
      return;
    }
    // 原点击的购买意图（带原 link_id 与报价、返利基准）对得上待办才自动恢复；对不上只重开详情、等用户自己点（保守，共性第 24 条）
    this.consentResume = origin !== null && origin.productKey === productKey && origin.linkId === linkId ? origin : null;
    const params: Record<string, Object> = {};
    params['platform'] = platform;
    params['product_key'] = productKey;
    const itemRef: string | null = TradeJson.text(record, 'item_ref');
    if (itemRef !== null) {
      params['item_ref'] = itemRef;
    }
    AppRouting.shared.openInApp('ProductDetail', params);
  }

  /** 重开的详情页取走补同意后的自动购买（一次性；商品对不上不执行）。 */
  takeConsentResume(productKey: string): ConsentResume | null {
    const r: ConsentResume | null = this.consentResume;
    if (r === null || r.productKey !== productKey) {
      return null;
    }
    this.consentResume = null;
    return r;
  }

  /** 此刻的平台购买状态：点击结果确认的 50301 优先，其次 features.platform_status（ConfigStore 当前生效的配置）。 */
  platformStatus(platform: string): string {
    return this.overrides.status(platform) ?? PlatformPurchase.statusOf(AppTrade.features(), platform);
  }

  /** /v1/config.help_links.<key>：{route, params}（没有配置为 null）。 */
  helpLink(key: string): HelpLink | null {
    const json: string | null = AppTrade.store()?.value('help_links') ?? null;
    if (json === null) {
      return null;
    }
    try {
      const links: Record<string, Object> = JSON.parse(json) as Record<string, Object>;
      const entry: Record<string, Object> | null = TradeJson.object(links, key);
      const route: string | null = TradeJson.text(entry, 'route');
      if (entry === null || route === null) {
        return null;
      }
      return new HelpLink(route, TradeJson.object(entry, 'params') ?? {});
    } catch (e) {
      return null;
    }
  }

  static loggedIn(): boolean {
    return AppLogin.shared.loggedIn;
  }

  /** JumpTip 已读缓存的会话键：游客为 null（不展示），换账号、退出后重新读。 */
  private static sessionKey(): string | null {
    const client: ApiClient | null = AppNetwork.client;
    return client === null || !AppLogin.shared.loggedIn ? null : client.sessionAccount();
  }

  private static store(): ConfigStore | null {
    return AppClientCore.shared.config;
  }

  private static features(): Record<string, Object> | null {
    const json: string | null = AppTrade.store()?.value('features') ?? null;
    if (json === null) {
      return null;
    }
    try {
      const parsed: Object = JSON.parse(json) as Object;
      return typeof parsed === 'object' && parsed !== null && !Array.isArray(parsed) ? parsed as Record<string, Object>
        : null;
    } catch (e) {
      return null;
    }
  }
}
