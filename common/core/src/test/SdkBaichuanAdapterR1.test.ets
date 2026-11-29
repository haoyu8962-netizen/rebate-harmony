// HM-17（TB-APP-AUTH-HM）评审 r1 修复（D10-3882）：SdkBaichuanAdapter 与两个控制器补的用例。原 SdkBaichuanAdapter.test.ets 的断言只按
// #24 逐行改（D10-3888 ①、D10-3890、D10-3926 ②、D10-3927；D10-3952 起另给夹具补许可参数），这里另起假端口（多了 init 的 Promise 结果、logout 抛错）与带诊断行、
// 可拨墙钟的夹具；夹具给 SdkBaichuanAdapterR2.test 共用。令牌、appKey、账号都是 fixture 假值。
// - F1 初始化：Promise 给 true 或 onSuccess 谁先到就就绪；Promise 给 false、onFailure、15 秒没结论判失败，同意后那次只报一次、照常可重试
//   1 次；失败（含超时）之后才到的成功照样就绪（D10-3888 ②）；
// - F2 换人先 logout 最多等 10 秒：超时按 NOT_LAUNCHED，不拉起，诊断行 logout_ms=timeout；控制器按失败，但本会话不排除 sdk_token；
// - F3 五条安全分支：等待期间进过后台按许可作废（NOT_PERMITTED，D10-3946）、等待期间换了账号不拉起、会话结束 / 撤回同意作废在途那次、发起页离开后下一次作废旧的、
//   logout 抛错不授权（每条都断言端口有没有被调到）；
// - F4 SDK 成功回调到了再核账号（正常与晚到两条路）；
// - F5 晚到令牌只交给被接受的那次授权自己的接收方，单飞拒绝不顶替；单飞被拒按 NOT_LAUNCHED，同页再点仍走 sdk_token（D10-3888 ③）；
// - F6 间隔 1100 毫秒，最多等 1100 毫秒（墙钟往回调时不会等几小时）。
import { describe, it, expect } from '@ohos/hypium';
import {
  AuthManageController, BaichuanAuthResult, BaichuanSdkPort, PurchaseDialogKind, SdkBaichuanAdapter, SdkBaichuanDeps
} from '../../Index';
import {
  BAICHUAN_AUTHORIZE_INTERVAL_MILLIS, BAICHUAN_CANCEL_TIMEOUT_MILLIS, BAICHUAN_INIT_TIMEOUT_MILLIS, BAICHUAN_LOGOUT_TIMEOUT_MILLIS
} from '../main/ets/tradejump/SdkBaichuanAdapter';
import { flush } from './NetworkTestRig';
import { HeldCall, ManualTimers } from './OpenPurchaseIntegration.test';
import { CountingWebCode, FakeSdkBaichuan, SdkManageFixture, SdkPurchaseFixture, sdkAuthContext } from './TbAuthSdkRig';

const APP_KEY: string = 'fixture-sdk-app-key';
const TOKEN: string = 'fixture-sdk-token';
const LATE: string = 'fixture-late-sdk-token';
const ACCOUNT: string = 'fixture-account-1001';
const OTHER_ACCOUNT: string = 'fixture-account-2002';
/** 诊断行只许固定的小写英文、数字、空格和 :=_ （不含令牌、appKey、账号）。 */
const DIAG_LINE: RegExp = /^[a-z0-9 :=_]+$/;

export class R1Init {
  readonly onSuccess: () => void;
  readonly onFailure: (code: number, msg: string) => void;
  readonly onResolved: (started: boolean) => void;
  readonly wanted: () => boolean;

  constructor(onSuccess: () => void, onFailure: (code: number, msg: string) => void, onResolved: (started: boolean) => void,
    wanted: () => boolean) {
    this.onSuccess = onSuccess;
    this.onFailure = onFailure;
    this.onResolved = onResolved;
    this.wanted = wanted;
  }
}

export class R1Auth {
  readonly onSuccess: (accessToken: string, expireTime: string) => void;
  readonly onFailure: (code: string, msg: string) => void;

  constructor(onSuccess: (accessToken: string, expireTime: string) => void, onFailure: (code: string, msg: string) => void) {
    this.onSuccess = onSuccess;
    this.onFailure = onFailure;
  }
}

const NO_INIT: R1Init = new R1Init((): void => {
}, (_c: number, _m: string): void => {
}, (_s: boolean): void => {
}, (): boolean => true);
const NO_AUTH: R1Auth = new R1Auth((_t: string, _e: string): void => {
}, (_c: string, _m: string): void => {
});

/** 假端口：记下每次调用，回调由测试触发。logout 默认当场完成；holdLogout 时挂起；throw* 时抛错。 */
export class R1Port implements BaichuanSdkPort {
  readonly events: string[] = [];
  readonly inits: R1Init[] = [];
  readonly auths: R1Auth[] = [];
  readonly heldLogouts: (() => void)[] = [];
  holdLogout: boolean = false;
  throwLogout: boolean = false;
  throwInit: boolean = false;
  throwAuthorize: boolean = false;
  readonly appKeys: string[] = [];
  window: boolean = true;

  init(onSuccess: () => void, onFailure: (code: number, msg: string) => void, onResolved: (started: boolean) => void,
    wanted: () => boolean): void {
    this.events.push('init');
    this.inits.push(new R1Init(onSuccess, onFailure, onResolved, wanted));
    if (this.throwInit) {
      throw new Error('fixture init failure');
    }
  }

  authorize(appKey: string, onSuccess: (accessToken: string, expireTime: string) => void,
    onFailure: (code: string, msg: string) => void): void {
    this.events.push('authorize');
    this.appKeys.push(appKey);
    this.auths.push(new R1Auth(onSuccess, onFailure));
    if (this.throwAuthorize) {
      throw new Error('fixture authorize failure');
    }
  }

  logout(onComplete: () => void): void {
    this.events.push('logout');
    if (this.throwLogout) {
      throw new Error('fixture logout failure');
    }
    if (this.holdLogout) {
      this.heldLogouts.push(onComplete);
    } else {
      onComplete();
    }
  }

  windowReady(): boolean {
    return this.window;
  }

  count(name: string): number {
    return this.events.filter((e: string) => e === name).length;
  }
}

export class R1Box {
  result: BaichuanAuthResult | null = null;
}

export class R1Harness {
  readonly port: R1Port = new R1Port();
  readonly timers: ManualTimers = new ManualTimers();
  readonly diag: string[] = [];
  readonly late: BaichuanAuthResult[] = [];
  account: string | null = ACCOUNT;
  initFailures: number = 0;
  alive: boolean = true;
  /** 发起页的外跳许可仍有效（D10-3952）。 */
  permitted: boolean = true;
  /** 墙钟相对手动计时器的偏移（模拟系统时间被调）。 */
  skew: number = 0;

  adapter(): SdkBaichuanAdapter {
    const deps: SdkBaichuanDeps = new SdkBaichuanDeps(this.port, (): string | null => this.account);
    deps.onInitFailed = (): void => {
      this.initFailures++;
    };
    deps.lateToken = (t: BaichuanAuthResult): boolean => {
      this.late.push(t);
      return true;
    };
    deps.diagnostics = (line: string): void => {
      this.diag.push(line);
    };
    deps.timers = this.timers;
    deps.clock = (): number => this.timers.now + this.skew;
    return new SdkBaichuanAdapter(deps);
  }

  init(index: number): R1Init {
    return index < this.port.inits.length ? this.port.inits[index] : NO_INIT;
  }

  lastAuth(): R1Auth {
    return this.port.auths.length > 0 ? this.port.auths[this.port.auths.length - 1] : NO_AUTH;
  }

  async ready(): Promise<SdkBaichuanAdapter> {
    const a: SdkBaichuanAdapter = this.adapter();
    expect(a.initialize()).assertTrue();
    this.init(0).onSuccess();
    await flush();
    expect(a.isReady()).assertTrue();
    return a;
  }

  async start(a: SdkBaichuanAdapter, alive: (() => boolean) | null = null,
    sink: ((t: BaichuanAuthResult) => boolean) | null = null): Promise<R1Box> {
    // ArkTS 方法默认参数里的箭头函数拿不到实例的 this（锁内 hvigor 报 Cannot read property alive of undefined），在方法体里再取
    const live: () => boolean = alive !== null ? alive : (): boolean => this.alive;
    const box: R1Box = new R1Box();
    a.authorizeFor(APP_KEY, live, (): boolean => this.permitted, sink).then((r: BaichuanAuthResult) => {
      box.result = r;
    });
    await flush();
    return box;
  }

  async advance(millis: number): Promise<void> {
    this.timers.advance(millis);
    await flush();
  }

  /** 诊断行里没有令牌、appKey、账号，只有固定文案和数字。 */
  diagClean(): boolean {
    for (const line of this.diag) {
      if (!DIAG_LINE.test(line) || line.includes('fixture')) {
        return false;
      }
    }
    return true;
  }
}

export function kindOf(box: R1Box): string {
  return box.result === null ? 'pending' : box.result.kind;
}

/** 授权失败的二选一里点【重试】→ 新的 open → 30101 → AuthSheet →【去授权】。 */
export async function retryAndAuthorize(f: SdkPurchaseFixture, state: string): Promise<void> {
  f.controller.retryPurchase();
  await flush();
  const opens: HeldCall[] = f.opens();
  opens[opens.length - 1].fail(30101, sdkAuthContext(state));
  await flush();
  expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_SHEET);
  f.controller.authorize();
  await flush();
}

/** 购买夹具用的百川：记下 appKey（同 FakeSdkBaichuan），授权交给真的 SdkBaichuanAdapter（单飞、logout、间隔都照实走）。 */
class AdapterBackedSdk extends FakeSdkBaichuan {
  private readonly real: SdkBaichuanAdapter;

  constructor(real: SdkBaichuanAdapter) {
    super();
    this.real = real;
  }

  supportsSdkToken(): boolean {
    return this.real.supportsSdkToken();
  }

  authorize(appKey: string, alive: () => boolean, permitted: () => boolean): Promise<BaichuanAuthResult> {
    this.appKeys.push(appKey);
    return this.real.authorize(appKey, alive, permitted);
  }
}

function notLaunchedSdk(): FakeSdkBaichuan {
  const b: FakeSdkBaichuan = new FakeSdkBaichuan();
  b.next = new BaichuanAuthResult(BaichuanAuthResult.NOT_LAUNCHED);
  return b;
}

export default function sdkBaichuanAdapterR1Test() {
  describe('SdkBaichuanAdapterR1', () => {
    // ---------------------------------------------------------------- F1 初始化
    it('f1_01_promise_true_alone_makes_ready', 0, async () => {
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = h.adapter();
      expect(a.initialize()).assertTrue();
      expect(a.isReady()).assertFalse();
      h.init(0).onResolved(true);
      await flush();
      expect(a.isReady()).assertTrue();
      expect(a.supportsSdkToken()).assertTrue();
      await h.advance(BAICHUAN_INIT_TIMEOUT_MILLIS * 2);
      expect(a.isReady()).assertTrue();
      expect(h.initFailures).assertEqual(0);
      // 之后才到的 onSuccess 不改结论
      h.init(0).onSuccess();
      expect(a.isReady()).assertTrue();
      expect(h.port.inits.length).assertEqual(1);
    });

    it('f1_02_on_success_alone_makes_ready', 0, async () => {
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = h.adapter();
      expect(a.initialize()).assertTrue();
      h.init(0).onSuccess();
      await flush();
      expect(a.isReady()).assertTrue();
      await h.advance(BAICHUAN_INIT_TIMEOUT_MILLIS * 2);
      expect(a.isReady()).assertTrue();
      expect(h.initFailures).assertEqual(0);
      // Promise 之后再给 false 也不改：只认第一个结论
      h.init(0).onResolved(false);
      expect(a.isReady()).assertTrue();
      expect(h.initFailures).assertEqual(0);
    });

    it('f1_03_no_conclusion_within_15s_fails_reports_once_and_retries_once', 0, async () => {
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = h.adapter();
      expect(a.initialize()).assertTrue();
      await h.advance(BAICHUAN_INIT_TIMEOUT_MILLIS - 1);
      expect(a.isReady()).assertFalse();
      expect(h.initFailures).assertEqual(0);
      // 还在等结论：不重试
      expect(a.retryInitIfFailed()).assertFalse();
      expect(h.port.inits.length).assertEqual(1);
      await h.advance(1);
      expect(h.initFailures).assertEqual(1);
      expect(a.supportsSdkToken()).assertFalse();
      expect(h.diag.filter((l: string) => l.startsWith('init timeout')).length).assertEqual(1);
      // 超时判了失败，照常能重试 1 次
      a.retryInitIfFailed();
      expect(h.port.inits.length).assertEqual(2);
      await h.advance(BAICHUAN_INIT_TIMEOUT_MILLIS);
      // 重试也超时：不再经 onInitFailed 报（那一步由执行器报 purchase），也不再重试
      expect(h.initFailures).assertEqual(1);
      expect(a.retryInitIfFailed()).assertFalse();
      expect(h.port.inits.length).assertEqual(2);
      // 超时之后才到的失败也不重复报
      h.init(0).onFailure(1000, 'fixture');
      h.init(0).onResolved(false);
      expect(h.initFailures).assertEqual(1);
      expect(h.diagClean()).assertTrue();
    });

    it('f1_04_late_success_after_timeout_still_makes_ready', 0, async () => {
      for (const via of ['callback', 'promise']) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = h.adapter();
        expect(a.initialize()).assertTrue();
        await h.advance(BAICHUAN_INIT_TIMEOUT_MILLIS);
        expect(h.initFailures).assertEqual(1);
        expect(a.isReady()).assertFalse();
        if (via === 'callback') {
          h.init(0).onSuccess();
        } else {
          h.init(0).onResolved(true);
        }
        await flush();
        expect(a.isReady()).assertTrue();
        expect(a.supportsSdkToken()).assertTrue();
        expect(h.initFailures).assertEqual(1);
        // 就绪了就不再重试
        expect(a.retryInitIfFailed()).assertTrue();
        expect(h.port.inits.length).assertEqual(1);
      }
    });

    it('f1_05_promise_false_or_on_failure_fails_reports_once_and_a_later_success_still_makes_ready', 0, async () => {
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = h.adapter();
      expect(a.initialize()).assertTrue();
      h.init(0).onResolved(false);
      h.init(0).onFailure(1000, 'fixture');
      await flush();
      expect(h.initFailures).assertEqual(1);
      expect(a.isReady()).assertFalse();
      await h.advance(BAICHUAN_INIT_TIMEOUT_MILLIS * 2);
      expect(h.initFailures).assertEqual(1);
      // 明确失败之后又给的成功：照样就绪，和超时后迟到的成功同口径（D10-3888 ②）；已报的失败不撤回、不再报
      h.init(0).onSuccess();
      await flush();
      expect(a.isReady()).assertTrue();
      expect(a.supportsSdkToken()).assertTrue();
      expect(h.initFailures).assertEqual(1);
      expect(h.diag.indexOf('init late success after failure: ready') >= 0).assertTrue();
      // 就绪了就不再重试
      expect(a.retryInitIfFailed()).assertTrue();
      expect(h.port.inits.length).assertEqual(1);
    });

    it('f1_06_late_success_of_the_timed_out_init_is_not_undone_by_the_retry_failing', 0, async () => {
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = h.adapter();
      expect(a.initialize()).assertTrue();
      await h.advance(BAICHUAN_INIT_TIMEOUT_MILLIS);
      a.retryInitIfFailed();
      expect(h.port.inits.length).assertEqual(2);
      h.init(0).onSuccess();
      await flush();
      expect(a.isReady()).assertTrue();
      h.init(1).onFailure(2000, 'fixture');
      await h.advance(BAICHUAN_INIT_TIMEOUT_MILLIS);
      expect(a.isReady()).assertTrue();
      expect(h.initFailures).assertEqual(1);
    });

    it('f1_07_late_failure_of_the_timed_out_init_does_not_fail_the_retry_or_report_again', 0, async () => {
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = h.adapter();
      expect(a.initialize()).assertTrue();
      await h.advance(BAICHUAN_INIT_TIMEOUT_MILLIS);
      expect(h.initFailures).assertEqual(1);
      a.retryInitIfFailed();
      expect(h.port.inits.length).assertEqual(2);
      // 重试还在等，超时那次的失败才到：不算重试的结论，也不再报
      h.init(0).onFailure(1000, 'fixture');
      h.init(0).onResolved(false);
      await flush();
      expect(h.initFailures).assertEqual(1);
      h.init(1).onResolved(true);
      await flush();
      expect(a.isReady()).assertTrue();
    });

    // ---------------------------------------------------------------- F2 换人先 logout 的上限
    it('f2_01_logout_without_complete_for_10s_is_not_launched_and_never_opens', 0, async () => {
      const h: R1Harness = new R1Harness();
      h.port.holdLogout = true;
      const a: SdkBaichuanAdapter = await h.ready();
      const box: R1Box = await h.start(a);
      expect(h.port.count('logout')).assertEqual(1);
      await h.advance(BAICHUAN_LOGOUT_TIMEOUT_MILLIS - 1);
      expect(kindOf(box)).assertEqual('pending');
      await h.advance(1);
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
      expect(box.result?.accessToken).assertEqual('');
      expect(h.port.count('authorize')).assertEqual(0);
      expect(h.diag.indexOf('auth logout timeout: not opening logout_ms=timeout') >= 0).assertTrue();
      // 上限之后才回来的 onComplete：只记实际毫秒数，不拉起
      await h.advance(2500);
      h.port.heldLogouts[0]();
      await flush();
      expect(h.port.count('authorize')).assertEqual(0);
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
      expect(h.diag.indexOf('auth logout late logout_ms=' + (BAICHUAN_LOGOUT_TIMEOUT_MILLIS + 2500) + ': not opening') >= 0)
        .assertTrue();
      expect(h.diagClean()).assertTrue();
      // 不占着单飞：下一次照常先 logout 再授权
      h.port.holdLogout = false;
      const next: R1Box = await h.start(a);
      expect(h.port.count('authorize')).assertEqual(1);
      expect(kindOf(next)).assertEqual('pending');
    });

    it('f2_02_logout_complete_before_the_limit_opens_and_logs_the_millis', 0, async () => {
      const h: R1Harness = new R1Harness();
      h.port.holdLogout = true;
      const a: SdkBaichuanAdapter = await h.ready();
      const box: R1Box = await h.start(a);
      await h.advance(3000);
      h.port.heldLogouts[0]();
      await flush();
      expect(h.port.count('authorize')).assertEqual(1);
      expect(h.diag.indexOf('auth logout complete logout_ms=3000') >= 0).assertTrue();
      // 上限的计时已清：过了 10 秒也不改结局
      await h.advance(BAICHUAN_LOGOUT_TIMEOUT_MILLIS * 3);
      expect(kindOf(box)).assertEqual('pending');
      h.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.TOKEN);
      expect(h.diagClean()).assertTrue();
    });

    it('f2_03_purchase_not_launched_is_a_failure_but_keeps_sdk_token', 0, async () => {
      const web: CountingWebCode = new CountingWebCode();
      const f: SdkPurchaseFixture = new SdkPurchaseFixture(notLaunchedSdk(), web);
      await f.buyAndAuthorize('st_01');
      expect(f.baichuan.calls).assertEqual(1);
      // 按授权失败（不拉起）
      expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_DECLINED);
      expect(f.controller.state.dialog?.failed).assertTrue();
      expect(f.binds().length).assertEqual(0);
      // 本会话不排除 sdk_token：再点照样走 sdk_token，不退到 web_code
      await retryAndAuthorize(f, 'st_02');
      expect(f.baichuan.calls).assertEqual(2);
      expect(web.calls).assertEqual(0);
    });

    it('f2_04_auth_manage_not_launched_is_a_failure_but_keeps_sdk_token', 0, async () => {
      const web: CountingWebCode = new CountingWebCode();
      const f: SdkManageFixture = new SdkManageFixture(notLaunchedSdk(), web);
      expect(await f.load()).assertTrue();
      await f.authorizeTaobao('st_01');
      expect(f.baichuan.calls).assertEqual(1);
      expect(f.controller.state.toast?.key).assertEqual(AuthManageController.AUTH_FAILED_KEY);
      await f.authorizeTaobao('st_02');
      expect(f.baichuan.calls).assertEqual(2);
      expect(web.calls).assertEqual(0);
    });

    // ---------------------------------------------------------------- F3 五条安全分支
    it('f3_01_background_during_logout_is_not_permitted_and_never_opens', 0, async () => {
      for (const back of [true, false]) {
        const h: R1Harness = new R1Harness();
        h.port.holdLogout = true;
        const a: SdkBaichuanAdapter = await h.ready();
        const box: R1Box = await h.start(a);
        a.onAppBackground();
        if (back) {
          a.onAppForeground();
        }
        h.port.heldLogouts[0]();
        await flush();
        expect(kindOf(box)).assertEqual(BaichuanAuthResult.NOT_PERMITTED);
        expect(h.port.count('authorize')).assertEqual(0);
      }
    });

    it('f3_02_account_changed_during_logout_never_opens', 0, async () => {
      const h: R1Harness = new R1Harness();
      h.port.holdLogout = true;
      const a: SdkBaichuanAdapter = await h.ready();
      const box: R1Box = await h.start(a);
      h.account = OTHER_ACCOUNT;
      h.port.heldLogouts[0]();
      await flush();
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
      expect(h.port.count('authorize')).assertEqual(0);
    });

    it('f3_03_session_end_or_withdrawal_voids_the_attempt_in_flight', 0, async () => {
      for (const how of ['reset', 'withdraw']) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = await h.ready();
        const box: R1Box = await h.start(a);
        expect(h.port.count('authorize')).assertEqual(1);
        if (how === 'reset') {
          a.onSessionReset();
        } else {
          a.onConsentWithdrawn();
        }
        await flush();
        expect(kindOf(box)).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
        // 之后到的成功回调不交令牌：结局不改、不当晚到
        h.lastAuth().onSuccess(TOKEN, '7200');
        await flush();
        expect(kindOf(box)).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
        expect(box.result?.accessToken).assertEqual('');
        expect(h.late.length).assertEqual(0);
      }
    });

    it('f3_04_after_the_page_left_the_next_authorization_voids_the_old_one', 0, async () => {
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      let firstAlive: boolean = true;
      const first: R1Box = await h.start(a, (): boolean => firstAlive);
      expect(h.port.count('authorize')).assertEqual(1);
      const oldAuth: R1Auth = h.lastAuth();
      firstAlive = false;
      await h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS);
      const second: R1Box = await h.start(a, (): boolean => true);
      expect(kindOf(first)).assertEqual(BaichuanAuthResult.FAILED);
      expect(h.port.count('authorize')).assertEqual(2);
      // 旧那次之后到的回调丢弃，不影响新的那次
      oldAuth.onSuccess(LATE, '7200');
      await flush();
      expect(kindOf(second)).assertEqual('pending');
      h.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
      expect(second.result?.accessToken).assertEqual(TOKEN);
      expect(h.late.length).assertEqual(0);
    });

    it('f3_05_logout_throwing_never_authorizes', 0, async () => {
      const h: R1Harness = new R1Harness();
      h.port.throwLogout = true;
      const a: SdkBaichuanAdapter = await h.ready();
      const box: R1Box = await h.start(a);
      await h.advance(BAICHUAN_LOGOUT_TIMEOUT_MILLIS * 2);
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
      expect(h.port.count('logout')).assertEqual(1);
      expect(h.port.count('authorize')).assertEqual(0);
    });

    // ---------------------------------------------------------------- F4 回调到了再核账号
    it('f4_01_account_changed_before_the_success_callback_drops_the_token', 0, async () => {
      for (const next of [OTHER_ACCOUNT, '']) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = await h.ready();
        const box: R1Box = await h.start(a);
        expect(h.port.count('authorize')).assertEqual(1);
        h.account = next.length > 0 ? next : null;
        h.lastAuth().onSuccess(TOKEN, '7200');
        await flush();
        expect(kindOf(box)).assertEqual(BaichuanAuthResult.FAILED);
        expect(box.result?.accessToken).assertEqual('');
        expect(h.late.length).assertEqual(0);
        // 没记成成功：换回原账号也要先 logout
        h.account = ACCOUNT;
        await h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS);
        await h.start(a);
        expect(h.port.count('logout')).assertEqual(2);
      }
    });

    it('f4_02_account_changed_before_a_late_token_drops_it', 0, async () => {
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      const box: R1Box = await h.start(a);
      a.onAppBackground();
      a.onAppForeground();
      await h.advance(BAICHUAN_CANCEL_TIMEOUT_MILLIS);
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.CANCELLED);
      h.account = OTHER_ACCOUNT;
      h.lastAuth().onSuccess(LATE, '7200');
      await flush();
      expect(h.late.length).assertEqual(0);
      // 对照：账号没变时同样的晚到令牌照交
      const g: R1Harness = new R1Harness();
      const b: SdkBaichuanAdapter = await g.ready();
      await g.start(b);
      b.onAppBackground();
      b.onAppForeground();
      await g.advance(BAICHUAN_CANCEL_TIMEOUT_MILLIS);
      g.lastAuth().onSuccess(LATE, '7200');
      await flush();
      expect(g.late.length).assertEqual(1);
    });

    // ---------------------------------------------------------------- F5 晚到令牌的接收方随被接受的那次授权
    it('f5_01_a_single_flight_rejection_does_not_take_over_the_late_token', 0, async () => {
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      const toA: BaichuanAuthResult[] = [];
      const toB: BaichuanAuthResult[] = [];
      const boxA: R1Box = await h.start(a, (): boolean => true, (t: BaichuanAuthResult): boolean => {
        toA.push(t);
        return true;
      });
      expect(h.port.count('authorize')).assertEqual(1);
      // A 被盖住没出栈，B 发起：单飞拒绝
      const boxB: R1Box = await h.start(a, (): boolean => true, (t: BaichuanAuthResult): boolean => {
        toB.push(t);
        return true;
      });
      // 单飞被拒按 NOT_LAUNCHED（D10-3888 ③：不排除 sdk_token）
      expect(kindOf(boxB)).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
      expect(h.port.count('authorize')).assertEqual(1);
      a.onAppBackground();
      a.onAppForeground();
      await h.advance(BAICHUAN_CANCEL_TIMEOUT_MILLIS);
      expect(kindOf(boxA)).assertEqual(BaichuanAuthResult.CANCELLED);
      h.lastAuth().onSuccess(LATE, '7200');
      await flush();
      expect(toA.length).assertEqual(1);
      expect(toA[0].accessToken).assertEqual(LATE);
      expect(toB.length).assertEqual(0);
      expect(h.late.length).assertEqual(0);
    });

    it('f5_02_an_accepted_new_authorization_ends_the_old_late_window', 0, async () => {
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      const toA: BaichuanAuthResult[] = [];
      const toB: BaichuanAuthResult[] = [];
      await h.start(a, (): boolean => true, (t: BaichuanAuthResult): boolean => {
        toA.push(t);
        return true;
      });
      const oldAuth: R1Auth = h.lastAuth();
      a.onAppBackground();
      a.onAppForeground();
      await h.advance(BAICHUAN_CANCEL_TIMEOUT_MILLIS);
      // B 被接受（A 已判取消，不在途）：A 的晚到窗口关掉
      const boxB: R1Box = await h.start(a, (): boolean => true, (t: BaichuanAuthResult): boolean => {
        toB.push(t);
        return true;
      });
      expect(h.port.count('authorize')).assertEqual(2);
      oldAuth.onSuccess(LATE, '7200');
      await flush();
      expect(toA.length).assertEqual(0);
      expect(toB.length).assertEqual(0);
      expect(kindOf(boxB)).assertEqual('pending');
    });

    it('f5_03_single_flight_rejection_on_a_purchase_page_keeps_sdk_token_for_the_next_tap', 0, async () => {
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      // 别的页面（A）的授权在途
      const other: R1Box = await h.start(a);
      expect(h.port.count('authorize')).assertEqual(1);
      const web: CountingWebCode = new CountingWebCode();
      const f: SdkPurchaseFixture = new SdkPurchaseFixture(new AdapterBackedSdk(a), web);
      await f.buyAndAuthorize('st_01');
      // 本页被单飞拒绝：给授权失败，没拉起
      expect(f.baichuan.calls).assertEqual(1);
      expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_DECLINED);
      expect(f.controller.state.dialog?.failed).assertTrue();
      expect(h.port.count('authorize')).assertEqual(1);
      // A 结束、过了间隔；本页再点：仍走 sdk_token（没被排除），真的调到 SDK，不退到 web_code
      h.lastAuth().onFailure(SdkBaichuanAdapter.AUTH_USER_CANCEL, 'fixture');
      await flush();
      expect(kindOf(other)).assertEqual(BaichuanAuthResult.CANCELLED);
      await h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS);
      await retryAndAuthorize(f, 'st_02');
      await h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS);
      expect(f.baichuan.calls).assertEqual(2);
      expect(web.calls).assertEqual(0);
      expect(h.port.count('authorize')).assertEqual(2);
    });

    // ---------------------------------------------------------------- F6 间隔 1100 毫秒、等待有上限
    it('f6_01_calls_are_at_least_1100_ms_apart', 0, async () => {
      expect(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS).assertEqual(1100);
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      await h.start(a);
      h.lastAuth().onFailure(SdkBaichuanAdapter.AUTH_USER_CANCEL, 'fixture');
      await flush();
      await h.advance(1000);
      const second: R1Box = await h.start(a);
      await h.advance(99);
      expect(h.port.count('authorize')).assertEqual(1);
      await h.advance(1);
      expect(h.port.count('authorize')).assertEqual(2);
      expect(kindOf(second)).assertEqual('pending');
    });

    it('f6_02_wall_clock_set_back_waits_at_most_1100_ms', 0, async () => {
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      await h.start(a);
      h.lastAuth().onFailure(SdkBaichuanAdapter.AUTH_USER_CANCEL, 'fixture');
      await flush();
      // 系统时间往回调了 3 小时
      h.skew = -3 * 3600 * 1000;
      const box: R1Box = await h.start(a);
      await h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS - 1);
      expect(h.port.count('authorize')).assertEqual(1);
      await h.advance(1);
      expect(h.port.count('authorize')).assertEqual(2);
      expect(kindOf(box)).assertEqual('pending');
    });
  });
}
