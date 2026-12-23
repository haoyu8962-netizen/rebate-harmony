import { BaichuanInstruction } from './BaichuanInstruction';

/**
 * 外跳：联盟 SDK 适配层（03 §3.1、§4.5；BR-ATTR-27 淘宝行；鸿蒙走百川 HarmonyOS SDK，规划/09 CAP-X-04）。执行器与 apps.json
 * 判定在 core/trade（APP-06b）。
 *
 * 这里只有接口与「不可用」实现。百川 SDK 的逻辑层是 SdkBaichuanAdapter（同目录，只经端口 BaichuanSdkPort 和 SDK 打交道）；真绑定只在
 * entry 的 baichuan_sdk 源码目录、带包 staging 构建里编译（HM-17，NATIVE/TB-APP-AUTH-HM/plan.md §4.1 / §4.2，D10-3742）。
 * sdk_token 授权用的 appKey 由调用方从服务端下发的授权上下文（sdk_app_key）取，适配层不持有（对齐 D10-3717 Q11）；百川自己的
 * AppKey 在安全图片里，不进代码。
 */

/** 百川打开结果。 */
export class BaichuanOpenResult {
  /** 已拉起淘宝（或百川内的商品页）。 */
  static readonly LAUNCHED: string = 'launched';
  /** 已初始化但拉起失败（含电商 SDK 未开通）。 */
  static readonly FAILED: string = 'failed';
  /** 初始化失败（重试 1 次后仍失败），与 FAILED 分开上报 sdk_init_failed（BR-ATTR-27 淘宝行）。 */
  static readonly INIT_FAILED: string = 'init_failed';
  /** 已交给 SDK、不能确认是否唤起：禁止第二次外跳。 */
  static readonly UNKNOWN: string = 'unknown';
  /** 会话或同意已变更。 */
  static readonly STOPPED: string = 'stopped';
}

/** 百川授权结果（sdk_token，BR-ID-17 细则「授权方式」）。令牌只交给 bindings，不落库、不进日志。 */
export class BaichuanAuthResult {
  static readonly TOKEN: string = 'token';
  static readonly CANCELLED: string = 'cancelled';
  static readonly FAILED: string = 'failed';
  /**
   * 因本端原因结束、不算 sdk_token 这种方式失败（D10-3882 F2、D10-3888 ③、D10-3926 ②，同安卓 D10-3889 F6 / D10-3897）：空 key、没就绪、游客、
   * 单飞被拒、换人先 logout 抛错或超时、等待期间换了账号或 SDK 不可用、在途时会话结束或撤回同意、
   * 浮层开着时初始化退回未就绪之后 SDK 回的失败码（D10-3933 ②）。调用方按失败处理（给授权失败），但本会话
   * 不排除 sdk_token。
   */
  static readonly NOT_LAUNCHED: string = 'not_launched';
  /**
   * 许可作废、没有拉起（D10-3946、D10-3952，同安卓 NotPermitted / D10-3929 / D10-3935）：换人先 logout 或等间隔期间应用进过后台，真正拉起时
   * 应用在后台，或真正拉起时发起页交来的许可已作废（进过后台、被盖住；共性第 31 条，回前台、再露出来也不恢复）。不是授权失败，也不是用户取消：调用方第一轮按 ABANDONED、30104 恢复中按 INTERRUPTED，本会话不排除
   * sdk_token，之后没有晚到令牌。
   */
  static readonly NOT_PERMITTED: string = 'not_permitted';
  readonly kind: string;
  readonly accessToken: string;
  readonly expiresIn: number;

  constructor(kind: string, accessToken: string = '', expiresIn: number = 0) {
    this.kind = kind;
    this.accessToken = accessToken;
    this.expiresIn = expiresIn;
  }
}

/**
 * 百川适配层（BR-ATTR-27 淘宝行、03 §4.5）：
 * - initialize 只由 PrivacyGate.onConsented 的「联盟」步骤调用（BR-ID-11，硬规则 5）；失败时记下；
 * - 下一次执行淘宝 sdk 步骤之前 retryInitIfFailed 重试初始化 1 次，仍失败就跳过 sdk 步骤、按 fallbacks 继续；
 * - open 原样交出服务端下发的 sdk 步骤 value，不改不补参数（BR-ATTR-05）。
 */
export interface BaichuanAdapter {
  /** SDK 当前可用（已初始化成功）。 */
  isReady(): boolean;

  /** 同意隐私政策后初始化（只在 PrivacyGate.onConsented 里调）。返回是否成功。 */
  initialize(): boolean;

  /** 初始化曾失败时重试 1 次（下一次执行 sdk 步骤之前）；返回重试后是否可用。没失败过不重试，按当前结论返回。 */
  retryInitIfFailed(): boolean;

  /** 目标值从结构化指令提取。缺少指令不能打开。禁止使用 JumpStep.value。 */
  open(value: string, command?: BaichuanInstruction, failure?: (code: number) => void): Promise<string>;

  /** 能否执行 sdk_token 授权（AuthMethodPicker 的本端能力）。 */
  supportsSdkToken(): boolean;

  /**
   * sdk_token 授权（等到 SDK 回调）。appKey 是授权上下文里服务端下发的 sdk_app_key，原样交给 SDK（不留无参重载，D10-3717 Q11）；
   * alive 是发起页仍在（页面离开后不再拉起 SDK，之后到的回调丢弃）。permitted 是发起页那一下点击的外跳许可此刻仍有效（调用方的 canJump 原样
   * 交来，D10-3952，同安卓 BaichuanLaunchPermit）：真正拉起之前那一刻核，已作废按 NOT_PERMITTED 交回、不拉起；拉起之后作废的不影响这次。
   * 必填、没有缺省：缺省恒真会让漏传的调用方悄悄跳过核对，不如编译不过。
   */
  authorize(appKey: string, alive: () => boolean, permitted: () => boolean): Promise<BaichuanAuthResult>;

  /** 会话结束（退出登录、切换账号）：清掉本进程的账号标记；本进程调起过授权才 logout（D10-3927）；撤回过同意之后不再碰 SDK。 */
  onSessionReset(): void;

  /** 撤回隐私同意：同 onSessionReset，并且本进程之后不再用 SDK（supportsSdkToken 恒为 false；对齐 D10-3738）。 */
  onConsentWithdrawn(): void;
}

/**
 * 不可用实现（没有编进 SDK 的构建：Release、整轮的 Debug / Staging、测试包都用它）：初始化一律失败；sdk 步骤报 INIT_FAILED，执行器
 * 据此跳过 sdk 步骤、按下发的 fallbacks 继续，没有后续步骤时提示 jump.taobao_sdk_unavailable、不外跳（BR-ATTR-27）。sdk_token 授权不可用。
 */
export class UnavailableBaichuan implements BaichuanAdapter {
  private initFailed: boolean = false;
  /** 初始化尝试次数（同意后 1 次 + 每次 sdk 步骤前的重试），只用于观察。 */
  initAttempts: number = 0;

  isReady(): boolean {
    return false;
  }

  initialize(): boolean {
    this.initAttempts++;
    this.initFailed = true;
    return false;
  }

  retryInitIfFailed(): boolean {
    if (!this.initFailed) {
      return false;
    }
    this.initAttempts++;
    return false;
  }

  open(_value: string): Promise<string> {
    return Promise.resolve(BaichuanOpenResult.INIT_FAILED);
  }

  supportsSdkToken(): boolean {
    return false;
  }

  authorize(_appKey: string, _alive: () => boolean, _permitted: () => boolean): Promise<BaichuanAuthResult> {
    return Promise.resolve(new BaichuanAuthResult(BaichuanAuthResult.FAILED));
  }

  onSessionReset(): void {
  }

  onConsentWithdrawn(): void {
  }
}
