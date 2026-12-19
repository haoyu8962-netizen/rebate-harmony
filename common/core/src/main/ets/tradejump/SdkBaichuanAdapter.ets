import { OrderStaleCache } from '../orders/OrderStaleCache';
import { SystemTradeTimers, TradeTimers } from '../trade/OpenPurchaseController';
import { BaichuanAdapter, BaichuanAuthResult, BaichuanOpenResult } from './Baichuan';
import { BaichuanInstruction } from './BaichuanInstruction';

/** 取消判定的兜底静默时长 T 缺省值（D10-3742 Q1：以 AUTH_USER_CANCEL 为准，超时只作兜底；T 由实验定）。 */
export const BAICHUAN_CANCEL_TIMEOUT_MILLIS: number = 8000;
/**
 * SDK 要求两次 authorize 间隔大于 1 秒（AUTH_FREQUENCY_LIMIT，BC:121845:343）：取 1100 毫秒留余量，也是要等的上限（HM-17 评审 r1 F6，
 * D10-3882）。时钟仍是注入的墙钟，单调时钟另登 FU-HM-AUTH-MONOTONIC-CLOCK。
 */
export const BAICHUAN_AUTHORIZE_INTERVAL_MILLIS: number = 1100;
/** 初始化等结论的上限（D10-3882 F1）：到时还没有 Promise / 回调的结论就判失败；之后才到的成功（onSuccess 或 Promise true）照样置就绪。已有结论就不再计。 */
export const BAICHUAN_INIT_TIMEOUT_MILLIS: number = 15000;
/** 换人先 logout 等 onComplete 的上限（D10-3882 F2，与安卓 D10-3815 同值）：超时不拉起浮层，也不排除 sdk_token。 */
export const BAICHUAN_LOGOUT_TIMEOUT_MILLIS: number = 10000;

/**
 * 百川鸿蒙 SDK 端口（HM-17，plan §4.2）：逻辑层只经它和 SDK 打交道，不 import SDK。真绑定（entry/src/baichuan_sdk 里的端口实现）
 * 实现它，只在带包 staging 构建里编译。
 */
export interface BaichuanSdkPort {
  /**
   * Alibc.init：异步，结论经 onSuccess / onFailure 回来（初始化码 1000 / 2000 / 3000 / 4000），init 的 Promise 结果经 onResolved 交回
   * （D10-3882 F1：Promise 给 true 或 onSuccess 谁先到就就绪；给 false、onFailure 判失败；都不来由适配层按上限判失败）。
   * wanted：此刻本进程还要不要用 SDK（撤回同意后恒 false，评审 r2 N2）。init 是异步的，端口在每一步要碰 SDK 之前都要先问它：动态导入
   * 回来再调 Alibc.init 之前、init 成功后交 windowStage 之前、之后 windowStage 换新再交之前；false 就不调。
   */
  init(onSuccess: () => void, onFailure: (code: number, msg: string) => void, onResolved: (started: boolean) => void,
    wanted: () => boolean): void;

  /**
   * Alibc.authorize：appKey 原样交给 SDK。onSuccess 的 expireTime 原样交回（是秒数还是时刻等实测）；onFailure 的 code 是
   * AlibcAuthCallbackCode 的字符串（AUTH_NOT_INIT、AUTH_UI_ERROR、AUTH_NETWORK_ERROR、AUTH_USER_CANCEL、AUTH_FREQUENCY_LIMIT）。
   */
  authorize(appKey: string, onSuccess: (accessToken: string, expireTime: string) => void,
    onFailure: (code: string, msg: string) => void): void;

  /** 仅支持开通了百川电商 SDK 的构建，回调只带数值码，不能传入佣金参数。 */
  openUrl?(url: string, ok: () => void, fail: (code: number) => void): void;

  /** Alibc.logout：清掉 SDK 里的淘宝登录态，完成后回 onComplete。 */
  logout(onComplete: () => void): void;

  /** 已把 windowStage 交给 SDK（Alibc.setAuthorizeWindowStage）：没交之前 SDK 弹不出授权浮层。 */
  windowReady(): boolean;
}

/** SdkBaichuanAdapter 的依赖（AppTrade 装配；单测注入假端口、假计时器、假时钟）。 */
export class SdkBaichuanDeps {
  readonly port: BaichuanSdkPort;
  /** 当前可信会话账号（ApiClient.sessionAccount()）；游客为 null。 */
  readonly account: () => string | null;
  /**
   * 同意隐私后那次 SDK 初始化异步失败：AppTrade 照旧报 executor.reportStartupInitFailed()（phase=startup）。sdk 步骤前的那 1 次重试
   * 失败不再经这里报：那一步的 sdk_init_failed 由执行器按 retryInitIfFailed 的返回值报（phase=purchase），避免重复上报。
   */
  onInitFailed: (code?: number) => void = (): void => {
  };
  /**
   * 判了取消（超时兜底）之后才到的令牌（D10-3742 Q1 / D10-3738 Q1 乙 / D10-3745）：交给当前发起页，返回 true 表示已接手提交，
   * false 就丢弃，不存、不提交。
   */
  lateToken: (token: BaichuanAuthResult) => boolean = (_t: BaichuanAuthResult): boolean => false;
  timers: TradeTimers = new SystemTradeTimers();
  clock: () => number = Date.now;
  cancelTimeoutMillis: number = BAICHUAN_CANCEL_TIMEOUT_MILLIS;
  openTimeoutMillis: number = 10000;
  initTimeoutMillis: number = BAICHUAN_INIT_TIMEOUT_MILLIS;
  logoutTimeoutMillis: number = BAICHUAN_LOGOUT_TIMEOUT_MILLIS;
  /**
   * 诊断日志的一行（只有固定文案和毫秒数，不含令牌、appKey、账号；真绑定接 hilog 标签 TBAPPAUTH）。logout 那几行带 logout_ms=<毫秒>，
   * 超时记 logout_ms=timeout（对齐安卓 D10-3815）。
   */
  diagnostics: (line: string) => void = (_line: string): void => {
  };

  constructor(port: BaichuanSdkPort, account: () => string | null) {
    this.port = port;
    this.account = account;
  }
}

/** 一次 SDK 初始化的结论（SdkBaichuanAdapter.startInit）。 */
class InitRun {
  /** INIT_PENDING / INIT_READY / INIT_FAILED。 */
  state: number;
  /** onSuccess 到过（只有 Promise true 的不算）：之后的失败不再推翻。 */
  confirmed: boolean = false;
  /** onFailure 到过：之后只有 onSuccess 能翻回就绪，Promise true 不能（D10-3933 ②，收窄 D10-3888）。 */
  explicitFailed: boolean = false;
  /** 已经 onInitFailed 报过。 */
  reported: boolean = false;

  constructor(state: number) {
    this.state = state;
  }
}

/** 一次 sdk_token 授权（从 authorize 调用到结局，以及判取消之后可能晚到的那一次回调）。 */
class AuthAttempt {
  readonly alive: () => boolean;
  /** 发起页交来的外跳许可：只在真正拉起之前那一刻核（D10-3952）。 */
  readonly permitted: () => boolean;
  /** 发起时的会话账号短标识（OrderStaleCache.accountTag，不放账号原文）。 */
  readonly accountTag: string;
  private readonly resolveFn: (r: BaichuanAuthResult) => void;
  /**
   * 这次授权自己的晚到令牌接收方（D10-3882 F5）：只有被适配层接受（过了前置检查与单飞）的那次才带上，被拒的发起方不会顶替在途那次。
   * null 时用 SdkBaichuanDeps.lateToken。
   */
  readonly lateSink: ((token: BaichuanAuthResult) => boolean) | null;
  /** 结局已交给调用方。 */
  settled: boolean = false;
  /** 结局是超时兜底判的取消：之后到的第一次回调按晚到处理。 */
  timedOut: boolean = false;
  /** 不再接任何回调（已收到一次回调、被新的一次授权取代、会话结束、撤回同意）。 */
  closed: boolean = false;
  /** 已调到端口的 authorize（之前是 logout 或等间隔的阶段）。 */
  called: boolean = false;
  /** 调到端口之后应用进过后台（跳了淘宝）。 */
  wentBackground: boolean = false;
  /** 还没调到端口（logout / 等间隔期间）应用就进过后台：用户点击发出的许可已撤销，回前台也不恢复（共性第 31 条）。 */
  backgroundBeforeCall: boolean = false;
  /** 浮层开着时初始化退回了未就绪（D10-3933 ②）：浮层不收，之后 SDK 回的失败码按 NOT_LAUNCHED。 */
  initTakenBack: boolean = false;
  cancelTimer: number = -1;
  waitTimer: number = -1;
  logoutTimer: number = -1;

  constructor(alive: () => boolean, permitted: () => boolean, accountTag: string, resolveFn: (r: BaichuanAuthResult) => void,
    lateSink: ((token: BaichuanAuthResult) => boolean) | null) {
    this.alive = alive;
    this.permitted = permitted;
    this.accountTag = accountTag;
    this.resolveFn = resolveFn;
    this.lateSink = lateSink;
  }

  resolve(r: BaichuanAuthResult): void {
    this.resolveFn(r);
  }
}

/**
 * 百川适配层的逻辑实现（HM-17，plan §4.2；D10-3742 Q1 / Q13，对齐安卓 D10-3717 / D10-3738）。纯 ArkTS，不 import SDK：
 * - initialize 只由同意隐私后的「联盟」步骤间接调用（硬规则 5）；初始化是异步的：发起即返回 true，Promise 给 true 或 onSuccess
 *   谁先到就就绪；Promise 给 false、onFailure、15 秒没结论都判失败，经 onInitFailed 报出（本进程只报一次）；失败（含超时）之后才到的
 *   成功照样就绪（D10-3882 F1、D10-3888 ②），但 onFailure 之后只有 onSuccess 能翻回（D10-3933 ②）；只有 Promise true、之后又来 onFailure
 *   的退回未就绪（D10-3926 ③），已开着的浮层不收；retryInitIfFailed 只重试 1 次（BR-ATTR-27）；
 * - supportsSdkToken：初始化成功、windowStage 已交给 SDK、本进程没撤回过同意；
 * - authorize(appKey, alive, permitted)：appKey 为空、没就绪、没有 windowStage、没有会话账号的不调 SDK；同一时刻只允许一次。这些拒绝，连同 logout
 *   抛错或超时、等待期间换了账号或 SDK 不可用、在途时会话结束或撤回，都是本端原因，按 NOT_LAUNCHED 交回，不排除 sdk_token（D10-3888 ③、
 *   D10-3926 ②，同安卓 D10-3889 F6 / D10-3897）；logout / 等间隔期间应用进过后台、拉起时在后台，或拉起那一刻发起页交来的许可
 *   （permitted）已作废的，按 NOT_PERMITTED 交回、不拉起（D10-3946、D10-3952）；SDK 回的失败码、expire 不合法、authorize 抛错才是 FAILED；两次调用
 *   间隔不少于 1100 毫秒（不足就等满，最多等 1100 毫秒；等的时候页面离开就放弃）；页面离开之后到的回调丢弃；SDK 成功回调到了再核一次
 *   会话账号，变了就丢弃令牌（F4）；
 * - 码映射：AUTH_USER_CANCEL → CANCELLED，其余 → FAILED（浮层开着时初始化退回了未就绪的按 NOT_LAUNCHED，D10-3933 ②）；expireTime 能解析成正整数秒才是 TOKEN，否则 FAILED；
 * - 超时兜底（Q1）：授权期间应用进过后台，回到前台后 T 秒内没有回调就按 CANCELLED 结束；之后才到的成功回调交给 lateToken；
 *   没进过后台不计时；
 * - 用户兜底 logout（Q13）：账号标记只放内存，授权前比对上次百川授权成功时的账号与当前账号，不同或没有记录（含冷启动后第一次）
 *   就先 logout，等 onComplete 再授权（最多等 10 秒，超时按 NOT_LAUNCHED：不拉起、不排除 sdk_token，F2）；成功后记下当前账号；
 *   onSessionReset / onConsentWithdrawn 都清标记，本进程调起过授权才 logout（D10-3927）；撤回同意之后本进程不再碰 SDK：再来的会话结束不 logout，
 *   撤回之后才到的初始化成功不置就绪、端口也不再交 windowStage（评审 r2 N2）。
 * - open：只有服务端已转好的 url 指令可进入 openByUrl。禁止二次转链、使用商品裸链或补写渠道参数。
 * 令牌不打日志、不放进异常、不拼进字符串。
 */
export class SdkBaichuanAdapter implements BaichuanAdapter {
  static readonly AUTH_USER_CANCEL: string = 'AUTH_USER_CANCEL';
  private static readonly INIT_IDLE: number = 0;
  private static readonly INIT_PENDING: number = 1;
  private static readonly INIT_READY: number = 2;
  private static readonly INIT_FAILED: number = 3;
  private readonly deps: SdkBaichuanDeps;
  private initState: number = SdkBaichuanAdapter.INIT_IDLE;
  private retried: boolean = false;
  /** 本进程发起过的初始化（同意后那次、重试那次）各自的结论；initState 由它们合起来定。 */
  private readonly initRuns: InitRun[] = [];
  /** 本进程撤回过隐私同意：之后不再初始化、不再授权（再同意要等下次冷启动）。 */
  private withdrawn: boolean = false;
  /** 上一次调到端口 authorize 的时刻（没有为 -1）。 */
  private lastCallAt: number = -1;
  /** 在途（结局还没交出）的那次授权。 */
  private current: AuthAttempt | null = null;
  /** 最近发起的那次授权（判了取消之后还可能晚到回调）。 */
  private latest: AuthAttempt | null = null;
  /** 上次百川授权成功时的会话账号短标识（只放内存，Q13）。 */
  private successTag: string | null = null;
  /**
   * 本进程调起过淘宝授权（调过端口 authorize，抛错也算）：只有这时 SDK 里才可能有本 App 留下的淘宝登录态，会话结束 / 撤回同意才 logout
   * （D10-3927，同安卓 D10-3889 F3）。只做过换人先 logout 的不算；置上就不清，初始化退回未就绪也不清。
   */
  private opened: boolean = false;
  /** 应用此刻在后台（onAppBackground 之后、onAppForeground 之前）。 */
  private stopOpen: (() => void) | null = null;
  private background: boolean = false;

  constructor(deps: SdkBaichuanDeps) {
    this.deps = deps;
  }

  isReady(): boolean {
    return !this.withdrawn && this.initState === SdkBaichuanAdapter.INIT_READY;
  }

  initialize(): boolean {
    if (this.withdrawn) {
      return false;
    }
    if (this.initState !== SdkBaichuanAdapter.INIT_IDLE) {
      // 只初始化一次：在途或已就绪照报 true；失败过的只走 retryInitIfFailed
      return this.initState !== SdkBaichuanAdapter.INIT_FAILED;
    }
    this.startInit(true);
    return true;
  }

  retryInitIfFailed(): boolean {
    if (this.withdrawn) {
      return false;
    }
    if (this.initState === SdkBaichuanAdapter.INIT_READY) {
      return true;
    }
    if (this.initState !== SdkBaichuanAdapter.INIT_FAILED || this.retried) {
      return false;
    }
    this.retried = true;
    this.startInit(false);
    // 初始化是异步的：这次 sdk 步骤照旧按不可用处理，结果到了之后的下一次才用得上
    return this.isReady();
  }

  open(value: string, command?: BaichuanInstruction, failure?: (code: number) => void): Promise<string> {
    if (!this.isReady() || command === undefined || this.deps.port.openUrl === undefined) {
      return Promise.resolve(BaichuanOpenResult.INIT_FAILED);
    }
    if (command.mode !== 'url' || value !== command.value || !BaichuanInstruction.promotion(value, false)) {
      // 1.0.1 未公开 openByCode 与 relationId 的传参方式，不能丢掉 taoke 或拿 item_id 猜 URL。
      return Promise.resolve(BaichuanOpenResult.FAILED);
    }
    const account: string | null = this.deps.account();
    if (this.background || account === null || account.length === 0 || this.stopOpen !== null ||
      (this.current !== null && !this.current.settled)) {
      return Promise.resolve(BaichuanOpenResult.STOPPED);
    }
    return new Promise<string>((resolve) => {
      let done: boolean = false;
      let timer: number = -1;
      const finish = (status: string, code?: number): void => {
        if (done) {
          return;
        }
        done = true;
        if (timer !== -1) {
          this.deps.timers.clear(timer);
        }
        this.stopOpen = null;
        if (this.withdrawn || this.deps.account() !== account) {
          resolve(BaichuanOpenResult.STOPPED);
          return;
        }
        if (failure !== undefined && status === BaichuanOpenResult.FAILED && code !== undefined) {
          failure(code);
        }
        resolve(status);
      };
      this.stopOpen = (): void => finish(BaichuanOpenResult.STOPPED);
      try {
        timer = this.deps.timers.set(this.deps.openTimeoutMillis, (): void => finish(BaichuanOpenResult.UNKNOWN));
        if (!done && this.deps.port.openUrl !== undefined) {
          this.deps.port.openUrl(value, (): void => finish(BaichuanOpenResult.LAUNCHED),
            (code: number): void => finish(BaichuanOpenResult.FAILED, code));
        }
      } catch (error) {
        finish(BaichuanOpenResult.FAILED);
      }
    });
  }

  supportsSdkToken(): boolean {
    if (!this.isReady()) {
      return false;
    }
    try {
      return this.deps.port.windowReady();
    } catch (e) {
      return false;
    }
  }

  authorize(appKey: string, alive: () => boolean, permitted: () => boolean): Promise<BaichuanAuthResult> {
    return this.authorizeFor(appKey, alive, permitted, null);
  }

  /**
   * 同 authorize，另带这次授权自己的晚到令牌接收方（D10-3882 F5；AppTrade 的发起页包装用）。接收方只在这次被接受时才挂到这次授权上：
   * 前置检查不过的、单飞被拒的都直接 NOT_LAUNCHED，不碰在途那次的接收方；判了取消之后晚到的令牌只交给发起那次的接收方。
   */
  authorizeFor(appKey: string, alive: () => boolean, permitted: () => boolean,
    lateSink: ((token: BaichuanAuthResult) => boolean) | null): Promise<BaichuanAuthResult> {
    if (!alive() || this.stopOpen !== null) {
      return Promise.resolve(SdkBaichuanAdapter.failed());
    }
    const account: string | null = this.deps.account();
    if (appKey.trim().length === 0 || !this.supportsSdkToken() || account === null || account.length === 0) {
      // 空 key、没就绪、没有 windowStage、游客：本端原因，没拉起（D10-3926 ②）
      return Promise.resolve(SdkBaichuanAdapter.notLaunched());
    }
    const inFlight: AuthAttempt | null = this.current;
    if (inFlight !== null && !inFlight.settled) {
      if (inFlight.alive()) {
        // 同一时刻只允许一次；被拒的这次没拉起过，按 NOT_LAUNCHED 交回：调用方按失败，但不排除 sdk_token（D10-3888 ③）
        return Promise.resolve(SdkBaichuanAdapter.notLaunched());
      }
      // 上一次的发起页已离开、SDK 一直没回调：那次作废（结局 FAILED、之后的回调丢弃），不让它一直占着
      this.close(inFlight, SdkBaichuanAdapter.failed());
    }
    if (this.latest !== null) {
      // 新的一次授权开始：旧的那次（含判了取消、还在等晚到回调的）不再接回调
      this.latest.closed = true;
    }
    const tag: string = OrderStaleCache.accountTag(account);
    return new Promise<BaichuanAuthResult>((resolve: (r: BaichuanAuthResult) => void) => {
      const attempt: AuthAttempt = new AuthAttempt(alive, permitted, tag, resolve, lateSink);
      this.current = attempt;
      this.latest = attempt;
      if (this.successTag !== null && this.successTag === tag) {
        this.afterLogout(attempt, appKey);
      } else {
        this.logoutThenAuthorize(attempt, appKey);
      }
    });
  }

  onSessionReset(): void {
    this.endSession(this.withdrawn);
  }

  onConsentWithdrawn(): void {
    const already: boolean = this.withdrawn;
    this.withdrawn = true;
    this.endSession(already);
  }

  /** 应用回到前台（AppTrade.onAppForeground 转来）：授权期间进过后台的，开始超时兜底计时。 */
  onAppForeground(): void {
    this.background = false;
    const attempt: AuthAttempt | null = this.current;
    if (attempt === null || attempt.settled || !attempt.called || !attempt.wentBackground) {
      return;
    }
    this.clearCancelTimer(attempt);
    attempt.cancelTimer = this.deps.timers.set(this.deps.cancelTimeoutMillis, () => {
      attempt.cancelTimer = -1;
      if (attempt.settled || attempt.closed) {
        return;
      }
      attempt.timedOut = true;
      this.settle(attempt, new BaichuanAuthResult(BaichuanAuthResult.CANCELLED));
    });
  }

  /** 应用进入后台（AppTrade.onAppBackground 转来；跳淘宝 App 即进后台）：停掉兜底计时，记下「进过后台」。 */
  onAppBackground(): void {
    this.background = true;
    const attempt: AuthAttempt | null = this.current;
    if (attempt === null || attempt.settled) {
      return;
    }
    if (!attempt.called) {
      attempt.backgroundBeforeCall = true;
      return;
    }
    attempt.wentBackground = true;
    this.clearCancelTimer(attempt);
  }

  // ---------------------------------------------------------------- 内部

  private static failed(): BaichuanAuthResult {
    return new BaichuanAuthResult(BaichuanAuthResult.FAILED);
  }

  /** 本端原因没授权成：调用方按失败处理，但不排除 sdk_token。 */
  private static notLaunched(): BaichuanAuthResult {
    return new BaichuanAuthResult(BaichuanAuthResult.NOT_LAUNCHED);
  }

  private startInit(startup: boolean): void {
    this.initState = SdkBaichuanAdapter.INIT_PENDING;
    // 这一次 init 的结论（D10-3882 F1 / D10-3888 ② / D10-3926 ③ / D10-3933 ②）：onSuccess 到过就不再被推翻；只有 Promise
    // true 的，onFailure（明确失败）能推翻，Promise false、超时不能；onFailure 之后只有 onSuccess 能翻回就绪，Promise true 不能；超时或
    // Promise false 判的失败，之后的 onSuccess、Promise true 都能翻。撤回同意之后什么都不再动。
    const run: InitRun = new InitRun(SdkBaichuanAdapter.INIT_PENDING);
    this.initRuns.push(run);
    let ignored: boolean = false;
    let timer: number = -1;
    const stopTimer: () => void = (): void => {
      if (timer !== -1) {
        this.deps.timers.clear(timer);
        timer = -1;
      }
    };
    // 本进程的状态由两次 init（同意后那次、重试那次）合起来定：有一次就绪就是就绪；都失败了才是失败。一次的失败只收回它自己给的就绪
    const apply: () => void = (): void => {
      if (this.initRuns.some((r: InitRun) => r.state === SdkBaichuanAdapter.INIT_READY)) {
        this.initState = SdkBaichuanAdapter.INIT_READY;
      } else if (this.initRuns.some((r: InitRun) => r.state === SdkBaichuanAdapter.INIT_PENDING)) {
        this.initState = SdkBaichuanAdapter.INIT_PENDING;
      } else {
        this.initState = SdkBaichuanAdapter.INIT_FAILED;
      }
    };
    const succeed: (confirmed: boolean) => void = (confirmed: boolean): void => {
      if (this.withdrawn) {
        stopTimer();
        if (!ignored) {
          // 初始化在途时撤回了同意：发起的 init 取消不了，但不置就绪（端口也不再交 windowStage，见 wanted；N2）
          ignored = true;
          this.deps.diagnostics('init success after withdrawal: ignored');
        }
        return;
      }
      if (confirmed) {
        run.confirmed = true;
      } else if (run.explicitFailed) {
        this.deps.diagnostics('init promise true after failure: ignored');
        return;
      }
      if (run.state === SdkBaichuanAdapter.INIT_READY) {
        return;
      }
      const late: boolean = run.state === SdkBaichuanAdapter.INIT_FAILED;
      run.state = SdkBaichuanAdapter.INIT_READY;
      stopTimer();
      apply();
      if (late) {
        this.deps.diagnostics('init late success after failure: ready');
      }
    };
    const fail = (explicit: boolean, timeout: boolean, code?: number): void => {
      stopTimer();
      if (this.withdrawn) {
        return;
      }
      if (explicit) {
        run.explicitFailed = true;
      }
      if (run.state === SdkBaichuanAdapter.INIT_FAILED) {
        return;
      }
      const wasReady: boolean = run.state === SdkBaichuanAdapter.INIT_READY;
      if (wasReady && (!explicit || run.confirmed)) {
        return;
      }
      run.state = SdkBaichuanAdapter.INIT_FAILED;
      apply();
      if (wasReady) {
        // Promise 先给 true、之后又来明确失败：退回未就绪（D10-3926 ③），照报一次、照现有的那 1 次重试
        this.deps.diagnostics('init failure after promise true: not ready');
        const open: AuthAttempt | null = this.current;
        if (open !== null && open.called && !this.isReady()) {
          // 已开着的浮层不收：用户可能已在淘宝里点完，收掉会让真实授权白费（D10-3933 ②）
          open.initTakenBack = true;
        }
      }
      if (timeout) {
        this.deps.diagnostics('init timeout init_ms=' + this.deps.initTimeoutMillis + ': failed');
      }
      // 同一进程只报一次（D10-3882 F1）：只有同意后那一次（startup）报，报过的不论之后怎么翻都不再报
      if (startup && !run.reported) {
        run.reported = true;
        this.deps.onInitFailed(code);
      }
    };
    const onFailure: (code: number, msg: string) => void = (code: number, _msg: string): void => {
      fail(true, false, code);
    };
    const onSuccess: () => void = (): void => {
      succeed(true);
    };
    const onResolved: (started: boolean) => void = (started: boolean): void => {
      if (started) {
        succeed(false);
      } else {
        fail(false, false);
      }
    };
    timer = this.deps.timers.set(this.deps.initTimeoutMillis, (): void => {
      timer = -1;
      fail(false, true);
    });
    try {
      this.deps.port.init(onSuccess, onFailure, onResolved, (): boolean => !this.withdrawn);
    } catch (e) {
      fail(false, false);
    }
  }

  /**
   * 会话结束 / 撤回同意：在途的那次作废、晚到窗口关掉，清标记；本进程调起过授权才 logout（见 opened，D10-3927），不看此刻是否就绪。
   * alreadyWithdrawn：这次调用之前就已经撤回过同意，本进程不再碰 SDK，不 logout（评审 r2 N2）。
   */
  private endSession(alreadyWithdrawn: boolean): void {
    if (this.stopOpen !== null) {
      this.stopOpen();
    }
    const inFlight: AuthAttempt | null = this.current;
    if (inFlight !== null) {
      // 本端原因结束的，不论浮层拉起没有：NOT_LAUNCHED（D10-3926 ②，同安卓 D10-3897 (2)）
      this.close(inFlight, SdkBaichuanAdapter.notLaunched());
    }
    if (this.latest !== null) {
      this.latest.closed = true;
    }
    this.successTag = null;
    if (alreadyWithdrawn) {
      return;
    }
    if (!this.opened) {
      this.deps.diagnostics('session end: sdk never opened in this process: no logout');
      return;
    }
    const startedAt: number = this.deps.clock();
    try {
      this.deps.port.logout((): void => {
        this.deps.diagnostics('session end logout complete logout_ms=' + (this.deps.clock() - startedAt));
      });
    } catch (e) {
      // logout 失败不影响本端结论：标记已清，下次授权照样先 logout
      this.deps.diagnostics('session end logout threw');
    }
  }

  private logoutThenAuthorize(attempt: AuthAttempt, appKey: string): void {
    // 换了账号、没有记录（含冷启动后第一次）、上次没成功：先清掉 SDK 里的淘宝登录态，等 onComplete 再授权（Q13）
    this.successTag = null;
    const startedAt: number = this.deps.clock();
    let completed: boolean = false;
    let timedOut: boolean = false;
    // 最多等 logoutTimeoutMillis（D10-3882 F2）：没回来就不拉起，按 NOT_LAUNCHED 交回（调用方按失败，不排除 sdk_token）
    attempt.logoutTimer = this.deps.timers.set(this.deps.logoutTimeoutMillis, (): void => {
      attempt.logoutTimer = -1;
      if (completed || attempt.settled || attempt.closed) {
        return;
      }
      timedOut = true;
      this.deps.diagnostics('auth logout timeout: not opening logout_ms=timeout');
      this.settle(attempt, SdkBaichuanAdapter.notLaunched());
    });
    try {
      this.deps.port.logout((): void => {
        if (completed) {
          return;
        }
        completed = true;
        this.clearLogoutTimer(attempt);
        const millis: number = this.deps.clock() - startedAt;
        if (timedOut || attempt.settled || attempt.closed) {
          // 上限之后才回来（或这次已经作废）：只记实际耗时，不拉起
          this.deps.diagnostics('auth logout late logout_ms=' + millis + ': not opening');
          return;
        }
        this.deps.diagnostics('auth logout complete logout_ms=' + millis);
        this.afterLogout(attempt, appKey);
      });
    } catch (e) {
      if (completed && (attempt.called || attempt.waitTimer !== -1)) {
        // 端口先同步回了 onComplete、再抛错：旧登录态已确认清掉，这次已往下走（调起了授权，或在等间隔），不结掉它
        this.deps.diagnostics('auth logout threw after complete: ignored');
        return;
      }
      // 没能确认清掉旧的淘宝登录态（或回来之后没能往下走）：不授权；本端原因，没拉起（D10-3926 ②）
      completed = true;
      this.clearLogoutTimer(attempt);
      this.deps.diagnostics('auth logout threw: not opening');
      this.settle(attempt, SdkBaichuanAdapter.notLaunched());
    }
  }

  private afterLogout(attempt: AuthAttempt, appKey: string): void {
    if (attempt.settled || attempt.closed) {
      return;
    }
    if (!attempt.alive()) {
      this.settle(attempt, SdkBaichuanAdapter.failed());
      return;
    }
    // 两次调用间隔不少于 1100 毫秒（AUTH_FREQUENCY_LIMIT，F6）：不足就等满，等完再核页面还在；最多等 1100 毫秒（墙钟往回调时不会
    // 算成几小时）
    const wait: number = this.lastCallAt < 0 ? 0
      : Math.min(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS,
        this.lastCallAt + BAICHUAN_AUTHORIZE_INTERVAL_MILLIS - this.deps.clock());
    if (wait > 0) {
      attempt.waitTimer = this.deps.timers.set(wait, () => {
        attempt.waitTimer = -1;
        this.callPort(attempt, appKey);
      });
      return;
    }
    this.callPort(attempt, appKey);
  }

  private callPort(attempt: AuthAttempt, appKey: string): void {
    if (attempt.settled || attempt.closed) {
      return;
    }
    if (!attempt.alive()) {
      this.settle(attempt, SdkBaichuanAdapter.failed());
      return;
    }
    if (!this.supportsSdkToken() || !this.sameAccount(attempt)) {
      // 等待期间 SDK 不可用了（含初始化退回未就绪），或会话账号变了：不拉起；本端原因（D10-3926 ②）
      this.settle(attempt, SdkBaichuanAdapter.notLaunched());
      return;
    }
    if (this.background || attempt.backgroundBeforeCall || !attempt.permitted()) {
      // logout / 等间隔期间应用进过后台，或发起页的许可已作废（进过后台、被盖住，再露出来也不恢复）：用户点击发出的许可已撤销（共性第 31
      // 条），不拉起授权浮层；按许可作废交回（D10-3946、D10-3952）
      this.settle(attempt, new BaichuanAuthResult(BaichuanAuthResult.NOT_PERMITTED));
      return;
    }
    attempt.called = true;
    this.lastCallAt = this.deps.clock();
    this.opened = true;
    try {
      this.deps.port.authorize(appKey, (accessToken: string, expireTime: string): void => {
        this.onSdkSuccess(attempt, accessToken, expireTime);
      }, (code: string, _msg: string): void => {
        this.onSdkFailure(attempt, code);
      });
    } catch (e) {
      attempt.closed = true;
      this.settle(attempt, SdkBaichuanAdapter.failed());
    }
  }

  private onSdkSuccess(attempt: AuthAttempt, accessToken: string, expireTime: string): void {
    if (attempt.closed) {
      return;
    }
    attempt.closed = true;
    if (attempt.settled) {
      // 判了取消之后晚到的（只认这一次回调）：页面还在、令牌能用才交给 lateToken，交出后本端不留
      // 会话账号变了（含刷新失败清会话、10404 这类不经 onSessionReset 的换人）：丢弃，不交（F4）
      if (!attempt.timedOut || !attempt.alive() || !this.sameAccount(attempt)) {
        return;
      }
      const late: BaichuanAuthResult = SdkBaichuanAdapter.tokenOf(accessToken, expireTime);
      if (late.kind !== BaichuanAuthResult.TOKEN) {
        return;
      }
      const sink: ((token: BaichuanAuthResult) => boolean) | null = attempt.lateSink;
      try {
        if (sink !== null) {
          sink(late);
        } else {
          this.deps.lateToken(late);
        }
      } catch (e) {
        // 接收方出错也不重试、不保存
      }
      return;
    }
    if (!attempt.alive() || !this.sameAccount(attempt)) {
      // 页面已离开，或回调到达时会话账号已不是发起时那个（F4）：按 FAILED，不带令牌
      this.settle(attempt, SdkBaichuanAdapter.failed());
      return;
    }
    const r: BaichuanAuthResult = SdkBaichuanAdapter.tokenOf(accessToken, expireTime);
    if (r.kind === BaichuanAuthResult.TOKEN) {
      this.successTag = attempt.accountTag;
    }
    this.settle(attempt, r);
  }

  private onSdkFailure(attempt: AuthAttempt, code: string): void {
    if (attempt.closed) {
      return;
    }
    attempt.closed = true;
    if (attempt.settled) {
      // 判了取消之后晚到的失败（含取消码）：结局不改，什么都不交
      return;
    }
    if (!attempt.alive()) {
      this.settle(attempt, SdkBaichuanAdapter.failed());
      return;
    }
    if (code !== SdkBaichuanAdapter.AUTH_USER_CANCEL && attempt.initTakenBack) {
      // 浮层开着时初始化退回了未就绪：失败码不算 sdk_token 这种方式失败（D10-3926 ③ / D10-3933 ②）
      this.settle(attempt, SdkBaichuanAdapter.notLaunched());
      return;
    }
    this.settle(attempt, new BaichuanAuthResult(code === SdkBaichuanAdapter.AUTH_USER_CANCEL ? BaichuanAuthResult.CANCELLED
      : BaichuanAuthResult.FAILED));
  }

  /** onSuccess 的令牌与 expireTime：令牌非空、expireTime 是正整数秒（只认十进制数字串）才是 TOKEN，否则 FAILED（不带令牌）。 */
  private static tokenOf(accessToken: string, expireTime: string): BaichuanAuthResult {
    if (accessToken.length === 0 || !/^[1-9][0-9]*$/.test(expireTime)) {
      return SdkBaichuanAdapter.failed();
    }
    const seconds: number = Number(expireTime);
    if (!Number.isSafeInteger(seconds) || seconds <= 0) {
      return SdkBaichuanAdapter.failed();
    }
    return new BaichuanAuthResult(BaichuanAuthResult.TOKEN, accessToken, seconds);
  }

  /** 作废一次授权：结局还没交出的按 r 交出，之后的回调一律丢弃。 */
  private close(attempt: AuthAttempt, r: BaichuanAuthResult): void {
    attempt.closed = true;
    this.settle(attempt, r);
  }

  private settle(attempt: AuthAttempt, r: BaichuanAuthResult): void {
    if (attempt.settled) {
      return;
    }
    attempt.settled = true;
    this.clearCancelTimer(attempt);
    this.clearLogoutTimer(attempt);
    if (attempt.waitTimer !== -1) {
      this.deps.timers.clear(attempt.waitTimer);
      attempt.waitTimer = -1;
    }
    if (this.current === attempt) {
      this.current = null;
    }
    attempt.resolve(r);
  }

  /** 此刻的会话账号仍是发起这次授权时的那个（只比短标识）。 */
  private sameAccount(attempt: AuthAttempt): boolean {
    const account: string | null = this.deps.account();
    return account !== null && account.length > 0 && OrderStaleCache.accountTag(account) === attempt.accountTag;
  }

  private clearLogoutTimer(attempt: AuthAttempt): void {
    if (attempt.logoutTimer !== -1) {
      this.deps.timers.clear(attempt.logoutTimer);
      attempt.logoutTimer = -1;
    }
  }

  private clearCancelTimer(attempt: AuthAttempt): void {
    if (attempt.cancelTimer !== -1) {
      this.deps.timers.clear(attempt.cancelTimer);
      attempt.cancelTimer = -1;
    }
  }
}
