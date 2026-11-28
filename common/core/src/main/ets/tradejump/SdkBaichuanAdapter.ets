import { OrderStaleCache } from '../orders/OrderStaleCache';
import { SystemTradeTimers, TradeTimers } from '../trade/OpenPurchaseController';
import { BaichuanAdapter, BaichuanAuthResult, BaichuanOpenResult } from './Baichuan';

/** 取消判定的兜底静默时长 T 缺省值（D10-3742 Q1：以 AUTH_USER_CANCEL 为准，超时只作兜底；T 由实验定）。 */
export const BAICHUAN_CANCEL_TIMEOUT_MILLIS: number = 8000;
/** SDK 要求两次 authorize 间隔大于 1 秒（AUTH_FREQUENCY_LIMIT，BC:121845:343）。 */
export const BAICHUAN_AUTHORIZE_INTERVAL_MILLIS: number = 1000;

/**
 * 百川鸿蒙 SDK 端口（HM-17，plan §4.2）：逻辑层只经它和 SDK 打交道，不 import SDK。真绑定（entry/src/baichuan_sdk 里的端口实现）
 * 实现它，只在带包 staging 构建里编译。
 */
export interface BaichuanSdkPort {
  /** Alibc.init：异步，结果经 onSuccess / onFailure 回来（初始化码 1000 / 2000 / 3000 / 4000）。 */
  init(onSuccess: () => void, onFailure: (code: number, msg: string) => void): void;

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

  constructor(alive: () => boolean, accountTag: string, resolveFn: (r: BaichuanAuthResult) => void) {
    this.alive = alive;
    this.accountTag = accountTag;
    this.resolveFn = resolveFn;
  }

  resolve(r: BaichuanAuthResult): void {
    this.resolveFn(r);
  }
}

/**
 * 百川适配层的逻辑实现（HM-17，plan §4.2；D10-3742 Q1 / Q13，对齐安卓 D10-3717 / D10-3738）。纯 ArkTS，不 import SDK：
 * - initialize 只由同意隐私后的「联盟」步骤间接调用（硬规则 5）；初始化是异步的：发起即返回 true，onSuccess 到了才就绪；失败经
 *   onInitFailed 报出；retryInitIfFailed 只重试 1 次（BR-ATTR-27）；
 * - supportsSdkToken：初始化成功、windowStage 已交给 SDK、本进程没撤回过同意；
 * - authorize(appKey, alive)：appKey 为空、没就绪、没有 windowStage、没有会话账号直接 FAILED，不调 SDK；同一时刻只允许一次；两次调用
 *   间隔不少于 1 秒（不足就等满，等的时候页面离开就放弃）；页面离开之后到的回调丢弃；
 * - 码映射：AUTH_USER_CANCEL → CANCELLED，其余 → FAILED；expireTime 能解析成正整数秒才是 TOKEN，否则 FAILED；
 * - 超时兜底（Q1）：授权期间应用进过后台，回到前台后 T 秒内没有回调就按 CANCELLED 结束；之后才到的成功回调交给 lateToken；
 *   没进过后台不计时；
 * - 用户兜底 logout（Q13）：账号标记只放内存，授权前比对上次百川授权成功时的账号与当前账号，不同或没有记录（含冷启动后第一次）
 *   就先 logout，等 onComplete 再授权；成功后记下当前账号；onSessionReset / onConsentWithdrawn 都 logout 并清标记。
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
        // 同一时刻只允许一次
        return Promise.resolve(SdkBaichuanAdapter.failed());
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
      const attempt: AuthAttempt = new AuthAttempt(alive, tag, resolve);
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
    let done: boolean = false;
    const onSuccess: () => void = (): void => {
      if (done) {
        return;
      }
      done = true;
      this.initState = SdkBaichuanAdapter.INIT_READY;
    };
    const onFailure: (code: number, msg: string) => void = (_code: number, _msg: string): void => {
      if (done) {
        return;
      }
      done = true;
      this.initState = SdkBaichuanAdapter.INIT_FAILED;
      if (startup && !this.withdrawn) {
        this.deps.onInitFailed();
      }
    };
    try {
      this.deps.port.init(onSuccess, onFailure);
    } catch (e) {
      onFailure(0, '');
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
    try {
      this.deps.port.logout((): void => {
      });
    } catch (e) {
      // logout 失败不影响本端结论：标记已清，下次授权照样先 logout
    }
  }

  private logoutThenAuthorize(attempt: AuthAttempt, appKey: string): void {
    // 换了账号、没有记录（含冷启动后第一次）、上次没成功：先清掉 SDK 里的淘宝登录态，等 onComplete 再授权（Q13）
    this.successTag = null;
    let done: boolean = false;
    try {
      this.deps.port.logout((): void => {
        if (done) {
          return;
        }
        done = true;
        this.afterLogout(attempt, appKey);
      });
    } catch (e) {
      // 没能确认清掉旧的淘宝登录态：不授权（保守，按 FAILED）
      done = true;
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
    // 两次调用间隔不少于 1 秒（AUTH_FREQUENCY_LIMIT）：不足就等满，等完再核页面还在
    const wait: number = this.lastCallAt < 0 ? 0
      : this.lastCallAt + BAICHUAN_AUTHORIZE_INTERVAL_MILLIS - this.deps.clock();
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
    const account: string | null = this.deps.account();
    if (!attempt.alive() || !this.supportsSdkToken() || account === null
      || OrderStaleCache.accountTag(account) !== attempt.accountTag) {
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
      if (!attempt.timedOut || !attempt.alive()) {
        return;
      }
      const late: BaichuanAuthResult = SdkBaichuanAdapter.tokenOf(accessToken, expireTime);
      if (late.kind !== BaichuanAuthResult.TOKEN) {
        return;
      }
      try {
        this.deps.lateToken(late);
      } catch (e) {
        // 接收方出错也不重试、不保存
      }
      return;
    }
    if (!attempt.alive()) {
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
    if (attempt.waitTimer !== -1) {
      this.deps.timers.clear(attempt.waitTimer);
      attempt.waitTimer = -1;
    }
    if (this.current === attempt) {
      this.current = null;
    }
    attempt.resolve(r);
  }

  private clearCancelTimer(attempt: AuthAttempt): void {
    if (attempt.cancelTimer !== -1) {
      this.deps.timers.clear(attempt.cancelTimer);
      attempt.cancelTimer = -1;
    }
  }
}
