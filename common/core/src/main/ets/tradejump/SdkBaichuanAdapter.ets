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
  /** SDK 初始化异步失败（含重试后仍失败）：AppTrade 照旧报 executor.reportStartupInitFailed()。 */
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
 * 令牌不打日志、不放进异常、不拼进字符串。
 *
 * 先红骨架（HM-17 提交 2）：一律返回 FAILED / false、什么都不做；实现在提交 3。
 */
export class SdkBaichuanAdapter implements BaichuanAdapter {
  static readonly AUTH_USER_CANCEL: string = 'AUTH_USER_CANCEL';
  private readonly deps: SdkBaichuanDeps;

  constructor(deps: SdkBaichuanDeps) {
    this.deps = deps;
  }

  isReady(): boolean {
    return false;
  }

  initialize(): boolean {
    return false;
  }

  retryInitIfFailed(): boolean {
    return false;
  }

  /** sdk 步骤（openByUrl）本单不接：照旧报 INIT_FAILED，执行器按 fallbacks 继续。 */
  open(_value: string): Promise<string> {
    return Promise.resolve(BaichuanOpenResult.INIT_FAILED);
  }

  supportsSdkToken(): boolean {
    return false;
  }

  authorize(_appKey: string, _alive: () => boolean): Promise<BaichuanAuthResult> {
    return Promise.resolve(new BaichuanAuthResult(BaichuanAuthResult.FAILED));
  }

  onSessionReset(): void {
  }

  onConsentWithdrawn(): void {
  }

  /** 应用回到前台（AppTrade.onAppForeground 转来）：授权期间进过后台的，开始超时兜底计时。 */
  onAppForeground(): void {
  }

  /** 应用进入后台（AppTrade.onAppBackground 转来；跳淘宝 App 即进后台）：停掉兜底计时，记下「进过后台」。 */
  onAppBackground(): void {
  }
}
