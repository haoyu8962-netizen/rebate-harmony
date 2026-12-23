// 百川鸿蒙 SDK 的真绑定（HM-17，plan.md §4.5；D10-3742 Q5 / Q10、D10-3762 (4) (5)）：只在 tools/vendor/hm-baichuan-staging.sh 的带包构建里，
// 由 entry/hvigorfile.ts 的 couliBaichuanSdkPlugin 把 staging target 的 src/baichuan_stub 换成本目录时才编译；Release（product=default）
// 永远不编本目录。导出与签名和桩（src/baichuan_stub/ets/variant/BaichuanVariant.ets）保持一致。
// 本文件只做「把 Alibc.* 包成 core 的 BaichuanSdkPort」：初始化状态机、单飞、间隔、码映射、超时兜底、账号兜底 logout 都在 core 的
// SdkBaichuanAdapter；want 分流在 core 的 BaichuanWant。
// - @ohos/alibc 不在模块顶层 import：init 里才动态导入（同意隐私之前不执行 HSP 的模块代码，硬规则 5 / R1）；
// - 诊断日志 hilog 标签 TBAPPAUTH：只打码值、长度、格式，不打令牌，也不打 msg 原文。
import { common, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import {
  BaichuanAdapter, BaichuanAuthResult, BaichuanSdkPort, BaichuanWant, SdkBaichuanAdapter, SdkBaichuanDeps
} from 'core';

const DOMAIN: number = 0x0000;
const TAG: string = 'TBAPPAUTH';
/** 授权回跳 scheme 的前缀（taobaooauth<appKey>）：只写在本文件，core 与 main 源码集都不出现（D10-3762 (4)）。 */
const AUTH_BACK_SCHEME_PREFIX: string = 'taobaooauth';
/** 授权浮层上显示的应用名（D10-3742 Q10）。 */
const APP_NAME: string = '凑狸';
/**
 * 本端的初始化失败码（SDK 自己的是 1000 / 2000 / 3000 / 4000）：没有 UIAbilityContext、动态导入或 init 调用失败。init 的 Promise 给 false
 * 不用码，经 onResolved(false) 交适配层判失败。
 */
const INIT_NO_CONTEXT: number = -1;
const INIT_IMPORT_FAILED: number = -2;
/** SDK 没初始化就要授权时交回的码（与 SDK 的 AUTH_NOT_INIT 同义，适配层按 FAILED）。 */
const AUTH_NOT_INIT: string = 'AUTH_NOT_INIT';

/** expireTime 的格式（日志用，不打原值）：digits:<位数> 或 other:<长度>。 */
function expireFormat(expireTime: string): string {
  return (/^[0-9]+$/.test(expireTime) ? 'digits:' : 'other:') + expireTime.length;
}

/** 动态导入 @ohos/alibc 之后拿到的几个调用（闭包持有模块，不在本文件里写 SDK 的类型名）。 */
class AlibcCalls {
  readonly setWindowStage: (windowStage: window.WindowStage) => void;
  readonly authorize: (appKey: string, onSuccess: (accessToken: string, expireTime: string) => void,
    onFailure: (code: string, msg: string) => void) => void;
  readonly openUrl: (url: string, ok: () => void, fail: (code: number) => void) => void;
  readonly logout: (onComplete: () => void) => void;
  readonly onNewWant: (want: Want) => boolean;

  constructor(setWindowStage: (windowStage: window.WindowStage) => void,
    authorize: (appKey: string, onSuccess: (accessToken: string, expireTime: string) => void,
      onFailure: (code: string, msg: string) => void) => void,
    openUrl: (url: string, ok: () => void, fail: (code: number) => void) => void,
    logout: (onComplete: () => void) => void, onNewWant: (want: Want) => boolean) {
    this.setWindowStage = setWindowStage;
    this.authorize = authorize;
    this.openUrl = openUrl;
    this.logout = logout;
    this.onNewWant = onNewWant;
  }
}

/** core BaichuanSdkPort 的 Alibc 实现。 */
class AlibcSdkPort implements BaichuanSdkPort {
  private readonly context: () => common.UIAbilityContext | null;
  private readonly stage: () => window.WindowStage | null;
  private calls: AlibcCalls | null = null;
  /** 已把 windowStage 交给 SDK（Alibc.setAuthorizeWindowStage）。 */
  private windowSet: boolean = false;
  /** 此刻还要不要用 SDK（init 时由适配层交来；撤回同意后恒 false，之后不再碰 SDK：评审 r2 N2）。没 init 过就是不用。 */
  private wanted: () => boolean = (): boolean => false;

  constructor(context: () => common.UIAbilityContext | null, stage: () => window.WindowStage | null) {
    this.context = context;
    this.stage = stage;
  }

  init(onSuccess: () => void, onFailure: (code: number, msg: string) => void, onResolved: (started: boolean) => void,
    wanted: () => boolean): void {
    this.wanted = wanted;
    const context: common.UIAbilityContext | null = this.context();
    if (context === null) {
      hilog.warn(DOMAIN, TAG, 'init no context code=%{public}d', INIT_NO_CONTEXT);
      onFailure(INIT_NO_CONTEXT, '');
      return;
    }
    this.load(context, onSuccess, onFailure, onResolved).catch((): void => {
      hilog.warn(DOMAIN, TAG, 'init import or call failed code=%{public}d', INIT_IMPORT_FAILED);
      onFailure(INIT_IMPORT_FAILED, '');
    });
  }

  authorize(appKey: string, onSuccess: (accessToken: string, expireTime: string) => void,
    onFailure: (code: string, msg: string) => void): void {
    const calls: AlibcCalls | null = this.calls;
    if (calls === null) {
      hilog.warn(DOMAIN, TAG, 'authorize before init code=%{public}s', AUTH_NOT_INIT);
      onFailure(AUTH_NOT_INIT, '');
      return;
    }
    hilog.info(DOMAIN, TAG, 'authorize start key_len=%{public}d', appKey.length);
    calls.authorize(appKey, (accessToken: string, expireTime: string): void => {
      hilog.info(DOMAIN, TAG, 'authorize success token_len=%{public}d expire=%{public}s', accessToken.length,
        expireFormat(expireTime));
      onSuccess(accessToken, expireTime);
    }, (code: string, msg: string): void => {
      hilog.info(DOMAIN, TAG, 'authorize failure code=%{public}s msg_len=%{public}d', code, msg.length);
      onFailure(code, msg);
    });
  }

  openUrl(url: string, ok: () => void, fail: (code: number) => void): void {
    const calls: AlibcCalls | null = this.calls;
    if (!this.wanted() || calls === null) {
      throw new Error('unavailable');
    }
    calls.openUrl(url, ok, fail);
  }

  logout(onComplete: () => void): void {
    const calls: AlibcCalls | null = this.calls;
    if (calls === null) {
      // 没初始化过的 SDK 不碰；适配层按「没能确认清掉」处理
      throw new Error('baichuan sdk not initialized');
    }
    calls.logout((): void => {
      hilog.info(DOMAIN, TAG, '%{public}s', 'logout complete');
      onComplete();
    });
  }

  windowReady(): boolean {
    return this.windowSet;
  }

  /** EntryAbility.onWindowStageCreate 交来新的 windowStage：SDK 已初始化才转给它，否则等初始化成功时再交。 */
  windowStageChanged(windowStage: window.WindowStage): void {
    const calls: AlibcCalls | null = this.calls;
    if (calls !== null) {
      this.applyStage(calls, windowStage);
    }
  }

  onNewWant(want: Want): boolean {
    const calls: AlibcCalls | null = this.calls;
    if (calls === null) {
      return false;
    }
    try {
      return calls.onNewWant(want);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, '%{public}s', 'onNewWant threw');
      return false;
    }
  }

  private async load(context: common.UIAbilityContext, onSuccess: () => void,
    onFailure: (code: number, msg: string) => void, onResolved: (started: boolean) => void): Promise<void> {
    // 动态导入：同意隐私、走到「联盟」初始化步骤时才加载 HSP（集成态 HSP 能否动态导入，锁内核）
    const ns = await import('@ohos/alibc');
    if (!this.wanted()) {
      // 导入期间撤回了同意：不再初始化（适配层那边已不可用，没有结论要交）
      hilog.info(DOMAIN, TAG, '%{public}s', 'init skipped: consent withdrawn');
      return;
    }
    const calls: AlibcCalls = new AlibcCalls(
      (windowStage: window.WindowStage): void => ns.Alibc.setAuthorizeWindowStage(windowStage),
      (appKey: string, ok: (accessToken: string, expireTime: string) => void,
        fail: (code: string, msg: string) => void): void => {
        ns.Alibc.authorize({
          appName: APP_NAME,
          // 分层图标 layered_image 是 json，SDK 的 Image 未必画得了；先用 PNG 的 startIcon（锁内 / 真机核）
          appLogoSrc: $r('app.media.startIcon'),
          appKey: appKey,
          onSuccess: (params): void => ok(params.accessToken, params.expireTime),
          onFailure: (code: string, msg: string): void => fail(code, msg)
        });
      },
      (url: string, ok: () => void, fail: (code: number) => void): void => {
        ns.Alibc.openByUrl({
          url: url,
          needBaichuanLinkConvert: false,
          onSuccess: (_code: number, _message: string): void => ok(),
          onFailure: (code: number, _message: string): void => fail(code)
        });
      },
      (onComplete: () => void): void => ns.Alibc.logout({ onComplete: onComplete }),
      (want: Want): boolean => ns.Alibc.onNewWant(want));
    // onSuccess 与 Promise 给 true 都算成功（D10-3882 F1）：谁先到谁先把调用交给本端口，只交一次
    let succeeded: boolean = false;
    const succeed: () => void = (): void => {
      if (!succeeded) {
        succeeded = true;
        this.initSucceeded(calls);
      }
    };
    const started: boolean = await ns.Alibc.init({
      context: context,
      onSuccess: (): void => {
        succeed();
        hilog.info(DOMAIN, TAG, 'init success window=%{public}s', String(this.windowSet));
        onSuccess();
      },
      onFailure: (code: number, msg: string): void => {
        hilog.warn(DOMAIN, TAG, 'init failure code=%{public}d msg_len=%{public}d', code, msg.length);
        onFailure(code, msg);
      }
    });
    // Promise 的结果交适配层：true 与 onSuccess 谁先到就就绪，false 判失败；都不来由适配层按 15 秒判失败（D10-3882 F1）
    hilog.info(DOMAIN, TAG, 'init resolved=%{public}s', String(started));
    if (started) {
      succeed();
    }
    onResolved(started);
  }

  /** 初始化成功：先把已存的 windowStage 交给 SDK，再由调用方置就绪（plan §4.5）。撤回同意之后才成功的：什么都不留、不交（N2）。 */
  private initSucceeded(calls: AlibcCalls): void {
    if (!this.wanted()) {
      return;
    }
    this.calls = calls;
    const windowStage: window.WindowStage | null = this.stage();
    if (windowStage !== null) {
      this.applyStage(calls, windowStage);
    }
  }

  /** 把 windowStage 交给 SDK（只此一处）：撤回同意之后不再交（Ability 重建来的新 windowStage 也不交，N2）。 */
  private applyStage(calls: AlibcCalls, windowStage: window.WindowStage): void {
    if (!this.wanted()) {
      return;
    }
    try {
      calls.setWindowStage(windowStage);
      this.windowSet = true;
    } catch (e) {
      this.windowSet = false;
      hilog.warn(DOMAIN, TAG, '%{public}s', 'setAuthorizeWindowStage threw');
    }
  }
}

export class BaichuanVariant {
  private static windowStage: window.WindowStage | null = null;
  private static port: AlibcSdkPort | null = null;
  private static logic: SdkBaichuanAdapter | null = null;

  /** 本份是不是真绑定（本目录恒为 true，用来核对带包构建确实换进了本目录）。 */
  static linked(): boolean {
    return true;
  }

  /**
   * 百川适配层（AppTrade 装配时调一次）：core 的 SdkBaichuanAdapter + 本文件的 Alibc 端口。context：已 attach 的 UIAbilityContext
   * （Alibc.init 要它）；account：当前可信会话账号；onInitFailed：同意后那次初始化异步失败；lateToken：判了取消之后晚到的令牌。
   */
  static adapter(context: () => common.UIAbilityContext | null, account: () => string | null, onInitFailed: (code?: number) => void,
    lateToken: (token: BaichuanAuthResult) => boolean): BaichuanAdapter {
    const existing: SdkBaichuanAdapter | null = BaichuanVariant.logic;
    if (existing !== null) {
      return existing;
    }
    const port: AlibcSdkPort = new AlibcSdkPort(context, (): window.WindowStage | null => BaichuanVariant.windowStage);
    const deps: SdkBaichuanDeps = new SdkBaichuanDeps(port, account);
    deps.onInitFailed = onInitFailed;
    deps.lateToken = lateToken;
    // 适配层的诊断行（init 超时、logout_ms 等）：只有固定文案和毫秒数（D10-3882 F1 / F2）
    deps.diagnostics = (line: string): void => {
      hilog.info(DOMAIN, TAG, '%{public}s', line);
    };
    const logic: SdkBaichuanAdapter = new SdkBaichuanAdapter(deps);
    BaichuanVariant.port = port;
    BaichuanVariant.logic = logic;
    return logic;
  }

  /** EntryAbility.onWindowStageCreate：只存引用，不碰 SDK；SDK 初始化成功后才转给 Alibc.setAuthorizeWindowStage。 */
  static setWindowStage(windowStage: window.WindowStage): void {
    BaichuanVariant.windowStage = windowStage;
    BaichuanVariant.port?.windowStageChanged(windowStage);
  }

  /**
   * EntryAbility.onNewWant 先问这里：按 core 的 BaichuanWant（热启动、SDK 已就绪、是授权回跳）才交给 Alibc.onNewWant，返回 SDK 认没认。
   * 别的 want 一律 false，照现有顺序处理（D10-3762 (5)）。
   */
  static onNewWant(want: Want): boolean {
    const logic: SdkBaichuanAdapter | null = BaichuanVariant.logic;
    const port: AlibcSdkPort | null = BaichuanVariant.port;
    if (logic === null || port === null
      || !BaichuanWant.forwardToSdk(want.uri, AUTH_BACK_SCHEME_PREFIX, false, logic.isReady())) {
      return false;
    }
    const handled: boolean = port.onNewWant(want);
    hilog.info(DOMAIN, TAG, 'onNewWant auth back handled=%{public}s', String(handled));
    return handled;
  }
}
