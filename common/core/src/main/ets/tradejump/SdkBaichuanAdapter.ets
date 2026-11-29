import { OrderStaleCache } from '../orders/OrderStaleCache';
import { SystemTradeTimers, TradeTimers } from '../trade/OpenPurchaseController';
import { BaichuanAdapter, BaichuanAuthResult, BaichuanOpenResult } from './Baichuan';

/** 取消判定的兜底静默时长 T 缺省值（D10-3742 Q1：以 AUTH_USER_CANCEL 为准，超时只作兜底；T 由实验定）。 */
export const BAICHUAN_CANCEL_TIMEOUT_MILLIS: number = 8000;
/**
 * SDK 要求两次 authorize 间隔大于 1 秒（AUTH_FREQUENCY_LIMIT，BC:121845:343）：取 1100 毫秒留余量，也是要等的上限（HM-17 评审 r1 F6，
 * D10-3882）。时钟仍是注入的墙钟，单调时钟另登 FU-HM-AUTH-MONOTONIC-CLOCK。
 */
export const BAICHUAN_AUTHORIZE_INTERVAL_MILLIS: number = 1100;
/** 初始化等结论的上限（D10-3882 F1）：到时还没有 Promise / 回调的结论就判失败；之后才到的成功照样置就绪（失败之后的成功同理，D10-3888）。 */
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
   */
  init(onSuccess: () => void, onFailure: (code: number, msg: string) => void, onResolved?: (started: boolean) => void): void;

  /**
   * Alibc.authorize：appKey 原样交给 SDK。onSuccess 的 expireTime 原样交回（是秒数还是时刻等实测）；onFailure 的 code 是
   * AlibcAuthCallbackCode 的字符串（AUTH_NOT_INIT、AUTH_UI_ERROR、AUTH_NETWORK_ERROR、AUTH_USER_CANCEL、AUTH_FREQUENCY_LIMIT）。
   */
  authorize(appKey: string, onSuccess: (accessToken: string, expireTime: string) => void,
    onFailure: (code: string, msg: string) => void): void;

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
  onInitFailed: () => void = (): void => {
  };
  /**
   * 判了取消（超时兜底）之后才到的令牌（D10-3742 Q1 / D10-3738 Q1 乙 / D10-3745）：交给当前发起页，返回 true 表示已接手提交，
   * false 就丢弃，不存、不提交。
   */
  lateToken: (token: BaichuanAuthResult) => boolean = (_t: BaichuanAuthResult): boolean => false;
  timers: TradeTimers = new SystemTradeTimers();
  clock: () => number = Date.now;
  cancelTimeoutMillis: number = BAICHUAN_CANCEL_TIMEOUT_MILLIS;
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

/** 一次 sdk_token 授权（从 authorize 调用到结局，以及判取消之后可能晚到的那一次回调）。 */
class AuthAttempt {
  readonly alive: () => boolean;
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
  cancelTimer: number = -1;
  waitTimer: number = -1;
  logoutTimer: number = -1;

  constructor(alive: () => boolean, accountTag: string, resolveFn: (r: BaichuanAuthResult) => void,
    lateSink: ((token: BaichuanAuthResult) => boolean) | null) {
    this.alive = alive;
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
 *   成功照样就绪（D10-3882 F1、D10-3888 ②）；retryInitIfFailed 只重试 1 次（BR-ATTR-27）；
 * - supportsSdkToken：初始化成功、windowStage 已交给 SDK、本进程没撤回过同意；
 * - authorize(appKey, alive)：appKey 为空、没就绪、没有 windowStage、没有会话账号直接 FAILED，不调 SDK；同一时刻只允许一次（被拒的按
 *   NOT_LAUNCHED，不排除 sdk_token，D10-3888 ③）；两次调用
 *   间隔不少于 1100 毫秒（不足就等满，最多等 1100 毫秒；等的时候页面离开就放弃）；页面离开之后到的回调丢弃；SDK 成功回调到了再核一次
 *   会话账号，变了就丢弃令牌（F4）；
 * - 码映射：AUTH_USER_CANCEL → CANCELLED，其余 → FAILED；expireTime 能解析成正整数秒才是 TOKEN，否则 FAILED；
 * - 超时兜底（Q1）：授权期间应用进过后台，回到前台后 T 秒内没有回调就按 CANCELLED 结束；之后才到的成功回调交给 lateToken；
 *   没进过后台不计时；
 * - 用户兜底 logout（Q13）：账号标记只放内存，授权前比对上次百川授权成功时的账号与当前账号，不同或没有记录（含冷启动后第一次）
 *   就先 logout，等 onComplete 再授权（最多等 10 秒，超时按 NOT_LAUNCHED：不拉起、不排除 sdk_token，F2）；成功后记下当前账号；
 *   onSessionReset / onConsentWithdrawn 都 logout 并清标记。
 * - open：本单不接 openByUrl，一律 INIT_FAILED，和改之前一样（D10-3762 (6)）。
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
  /** 应用此刻在后台（onAppBackground 之后、onAppForeground 之前）。 */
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

  /** sdk 步骤（openByUrl）本单不接：照旧报 INIT_FAILED，执行器按 fallbacks 继续（D10-3762 (6)）。 */
  open(_value: string): Promise<string> {
    return Promise.resolve(BaichuanOpenResult.INIT_FAILED);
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

  authorize(appKey: string, alive: () => boolean): Promise<BaichuanAuthResult> {
    return this.authorizeFor(appKey, alive, null);
  }

  /**
   * 同 authorize，另带这次授权自己的晚到令牌接收方（D10-3882 F5；AppTrade 的发起页包装用）。接收方只在这次被接受时才挂到这次授权上：
   * 前置检查不过、单飞拒绝都直接 FAILED，不碰在途那次的接收方；判了取消之后晚到的令牌只交给发起那次的接收方。
   */
  authorizeFor(appKey: string, alive: () => boolean,
    lateSink: ((token: BaichuanAuthResult) => boolean) | null): Promise<BaichuanAuthResult> {
    if (appKey.trim().length === 0 || !this.supportsSdkToken() || !alive()) {
      return Promise.resolve(SdkBaichuanAdapter.failed());
    }
    const account: string | null = this.deps.account();
    if (account === null || account.length === 0) {
      return Promise.resolve(SdkBaichuanAdapter.failed());
    }
    const inFlight: AuthAttempt | null = this.current;
    if (inFlight !== null && !inFlight.settled) {
      if (inFlight.alive()) {
        // 同一时刻只允许一次；被拒的这次没拉起过，按 NOT_LAUNCHED 交回：调用方按失败，但不排除 sdk_token（D10-3888 ③）
        return Promise.resolve(new BaichuanAuthResult(BaichuanAuthResult.NOT_LAUNCHED));
      }
      // 上一次的发起页已离开、SDK 一直没回调：那次作废（结局 FAILED、之后的回调丢弃），不让它一直占着
      this.close(inFlight);
    }
    if (this.latest !== null) {
      // 新的一次授权开始：旧的那次（含判了取消、还在等晚到回调的）不再接回调
      this.latest.closed = true;
    }
    const tag: string = OrderStaleCache.accountTag(account);
    return new Promise<BaichuanAuthResult>((resolve: (r: BaichuanAuthResult) => void) => {
      const attempt: AuthAttempt = new AuthAttempt(alive, tag, resolve, lateSink);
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
    this.endSession();
  }

  onConsentWithdrawn(): void {
    this.withdrawn = true;
    this.endSession();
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

  private startInit(startup: boolean): void {
    this.initState = SdkBaichuanAdapter.INIT_PENDING;
    // 这一次 init 的结论：失败只认第一次（D10-3882 F1）；成功不论来得多晚都置就绪——超时判的失败、明确失败之后才到的成功照样就绪
    // （D10-3888 ②）
    let done: boolean = false;
    let succeeded: boolean = false;
    let timer: number = -1;
    const stopTimer: () => void = (): void => {
      if (timer !== -1) {
        this.deps.timers.clear(timer);
        timer = -1;
      }
    };
    const onSuccess: () => void = (): void => {
      if (succeeded) {
        return;
      }
      const late: boolean = done;
      succeeded = true;
      done = true;
      stopTimer();
      this.initState = SdkBaichuanAdapter.INIT_READY;
      if (late) {
        this.deps.diagnostics('init late success after failure: ready');
      }
    };
    const fail: (timeout: boolean) => void = (timeout: boolean): void => {
      if (done) {
        return;
      }
      done = true;
      stopTimer();
      if (this.initState !== SdkBaichuanAdapter.INIT_PENDING) {
        // 别的那次 init（超时之后的重试、或超时那次晚到的成功）已经有了结论：不回退
        return;
      }
      this.initState = SdkBaichuanAdapter.INIT_FAILED;
      if (timeout) {
        this.deps.diagnostics('init timeout init_ms=' + this.deps.initTimeoutMillis + ': failed');
      }
      // 同一进程只报一次（D10-3882 F1）：只有同意后那一次（startup）报，同一次 init 的结论只认一次（done），超时之后才到的失败不再报
      if (startup && !this.withdrawn) {
        this.deps.onInitFailed();
      }
    };
    const onFailure: (code: number, msg: string) => void = (_code: number, _msg: string): void => {
      fail(false);
    };
    const onResolved: (started: boolean) => void = (started: boolean): void => {
      if (started) {
        onSuccess();
      } else {
        fail(false);
      }
    };
    timer = this.deps.timers.set(this.deps.initTimeoutMillis, (): void => {
      timer = -1;
      fail(true);
    });
    try {
      this.deps.port.init(onSuccess, onFailure, onResolved);
    } catch (e) {
      fail(false);
    }
  }

  /** 会话结束 / 撤回同意：在途的那次作废，清标记；SDK 初始化过才 logout（没初始化过的 SDK 不碰）。 */
  private endSession(): void {
    const inFlight: AuthAttempt | null = this.current;
    if (inFlight !== null) {
      this.close(inFlight);
    }
    if (this.latest !== null) {
      this.latest.closed = true;
    }
    this.successTag = null;
    if (this.initState !== SdkBaichuanAdapter.INIT_READY) {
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
      this.settle(attempt, new BaichuanAuthResult(BaichuanAuthResult.NOT_LAUNCHED));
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
      // 没能确认清掉旧的淘宝登录态：不授权（保守，按 FAILED）
      completed = true;
      this.clearLogoutTimer(attempt);
      this.deps.diagnostics('auth logout threw: not opening');
      this.settle(attempt, SdkBaichuanAdapter.failed());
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
    if (!attempt.alive() || !this.supportsSdkToken() || !this.sameAccount(attempt)) {
      // 页面离开、SDK 不可用了，或等待期间会话账号变了：不拉起
      this.settle(attempt, SdkBaichuanAdapter.failed());
      return;
    }
    if (this.background || attempt.backgroundBeforeCall) {
      // logout / 等间隔期间应用进过后台：用户点击发出的许可已撤销（共性第 31 条），不拉起授权浮层；没拉起过，按取消交回
      this.settle(attempt, new BaichuanAuthResult(BaichuanAuthResult.CANCELLED));
      return;
    }
    attempt.called = true;
    this.lastCallAt = this.deps.clock();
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

  /** 作废一次授权：结局还没交出的按 FAILED 交出，之后的回调一律丢弃。 */
  private close(attempt: AuthAttempt): void {
    attempt.closed = true;
    this.settle(attempt, SdkBaichuanAdapter.failed());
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
