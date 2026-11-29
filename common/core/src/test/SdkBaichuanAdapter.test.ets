// HM-17（TB-APP-AUTH-HM）plan §4.2 / §7.1；D10-3742 Q1（以 AUTH_USER_CANCEL 为准、超时只作兜底）、Q13（账号标记只放内存、冷启动后
// 第一次授权一律先 logout）；晚到令牌两种去向对齐安卓 D10-3717 Q1 / D10-3738。只测逻辑层 SdkBaichuanAdapter，SDK 用假端口代替，
// 计时走手动计时器。令牌、appKey、账号都是 fixture 假值。
// - 初始化：异步，回调到了才就绪；失败经 onInitFailed 报出；只重试 1 次；没失败过不重试；windowStage 没交给 SDK 不算支持；撤回同意后
//   本进程不再用 SDK；
// - 授权前置：appKey 为空、没就绪、没有 windowStage、没有会话账号都直接 FAILED，不调 SDK；同一时刻只允许一次；两次调用间隔不少于
//   1 秒（等的时候页面离开就放弃）；页面离开之后到的回调丢弃；
// - 码映射：AUTH_USER_CANCEL → CANCELLED，其余 4 个码与未知码 → FAILED；expireTime 正整数秒才是 TOKEN；
// - 超时兜底：进过后台、回前台 T 秒没回调 → CANCELLED；没进后台不计时；超时后晚到的成功回调交给 lateToken（接手 / 丢弃），晚到的
//   失败与解析不了的令牌不交；
// - 用户兜底 logout：本进程第一次授权、换了账号、上次没成功都先 logout，等 onComplete 再授权；同一账号不再 logout；onSessionReset 清标记。
import { describe, it, expect } from '@ohos/hypium';
import {
  BAICHUAN_CANCEL_TIMEOUT_MILLIS, BaichuanAuthResult, BaichuanOpenResult, BaichuanSdkPort, SdkBaichuanAdapter,
  SdkBaichuanDeps
} from '../../Index';
import { flush } from './NetworkTestRig';
import { ManualTimers } from './OpenPurchaseIntegration.test';

const APP_KEY: string = 'fixture-sdk-app-key';
const TOKEN: string = 'fixture-sdk-token';
const LATE: string = 'fixture-late-sdk-token';
const ACCOUNT: string = 'fixture-account-1001';
const OTHER_ACCOUNT: string = 'fixture-account-2002';

class InitCall {
  readonly onSuccess: () => void;
  readonly onFailure: (code: number, msg: string) => void;

  constructor(onSuccess: () => void, onFailure: (code: number, msg: string) => void) {
    this.onSuccess = onSuccess;
    this.onFailure = onFailure;
  }
}

class AuthCall {
  readonly appKey: string;
  readonly onSuccess: (accessToken: string, expireTime: string) => void;
  readonly onFailure: (code: string, msg: string) => void;

  constructor(appKey: string, onSuccess: (accessToken: string, expireTime: string) => void,
    onFailure: (code: string, msg: string) => void) {
    this.appKey = appKey;
    this.onSuccess = onSuccess;
    this.onFailure = onFailure;
  }
}

/** 端口还没被调到时的占位（前面的断言已经报红，这里只防止测试自己崩在 undefined 上）。 */
const NO_INIT: InitCall = new InitCall((): void => {
}, (_c: number, _m: string): void => {
});
const NO_AUTH: AuthCall = new AuthCall('', (_t: string, _e: string): void => {
}, (_c: string, _m: string): void => {
});

/** 假端口：记下每次调用；回调由测试手动触发。logout 默认当场完成，hold 时挂起。 */
class FakePort implements BaichuanSdkPort {
  readonly events: string[] = [];
  readonly inits: InitCall[] = [];
  readonly auths: AuthCall[] = [];
  readonly heldLogouts: (() => void)[] = [];
  holdLogout: boolean = false;
  window: boolean = true;

  init(onSuccess: () => void, onFailure: (code: number, msg: string) => void): void {
    this.events.push('init');
    this.inits.push(new InitCall(onSuccess, onFailure));
  }

  authorize(appKey: string, onSuccess: (accessToken: string, expireTime: string) => void,
    onFailure: (code: string, msg: string) => void): void {
    this.events.push('authorize:' + appKey);
    this.auths.push(new AuthCall(appKey, onSuccess, onFailure));
  }

  logout(onComplete: () => void): void {
    this.events.push('logout');
    if (this.holdLogout) {
      this.heldLogouts.push(onComplete);
    } else {
      onComplete();
    }
  }

  windowReady(): boolean {
    return this.window;
  }

  count(prefix: string): number {
    return this.events.filter((e: string) => e.startsWith(prefix)).length;
  }
}

class Box {
  result: BaichuanAuthResult | null = null;
}

class Harness {
  readonly port: FakePort = new FakePort();
  readonly timers: ManualTimers = new ManualTimers();
  account: string | null = ACCOUNT;
  initFailures: number = 0;
  readonly late: BaichuanAuthResult[] = [];
  acceptLate: boolean = true;
  alive: boolean = true;

  adapter(timeoutMillis: number = BAICHUAN_CANCEL_TIMEOUT_MILLIS): SdkBaichuanAdapter {
    const deps: SdkBaichuanDeps = new SdkBaichuanDeps(this.port, (): string | null => this.account);
    deps.onInitFailed = (): void => {
      this.initFailures++;
    };
    deps.lateToken = (t: BaichuanAuthResult): boolean => {
      this.late.push(t);
      return this.acceptLate;
    };
    deps.timers = this.timers;
    deps.clock = (): number => this.timers.now;
    deps.cancelTimeoutMillis = timeoutMillis;
    return new SdkBaichuanAdapter(deps);
  }

  init(index: number): InitCall {
    return index < this.port.inits.length ? this.port.inits[index] : NO_INIT;
  }

  auth(index: number): AuthCall {
    return index < this.port.auths.length ? this.port.auths[index] : NO_AUTH;
  }

  lastAuth(): AuthCall {
    return this.auth(this.port.auths.length - 1);
  }

  /** 同意隐私后初始化成功、就绪的适配层。 */
  async ready(timeoutMillis: number = BAICHUAN_CANCEL_TIMEOUT_MILLIS): Promise<SdkBaichuanAdapter> {
    const a: SdkBaichuanAdapter = this.adapter(timeoutMillis);
    expect(a.initialize()).assertTrue();
    expect(this.port.inits.length).assertEqual(1);
    this.init(0).onSuccess();
    await flush();
    expect(a.isReady()).assertTrue();
    return a;
  }

  async start(a: SdkBaichuanAdapter, appKey: string = APP_KEY): Promise<Box> {
    const box: Box = new Box();
    a.authorize(appKey, (): boolean => this.alive, (): boolean => true).then((r: BaichuanAuthResult) => {
      box.result = r;
    });
    await flush();
    return box;
  }

  /** 授权期间跳了淘宝（进后台）又回到前台。 */
  roundTrip(a: SdkBaichuanAdapter): void {
    a.onAppBackground();
    a.onAppForeground();
  }
}

function kindOf(box: Box): string {
  return box.result === null ? 'pending' : box.result.kind;
}

export default function sdkBaichuanAdapterTest() {
  describe('SdkBaichuanAdapter', () => {
    // ---------------------------------------------------------------- 初始化
    it('i01_initialize_is_async_and_ready_only_after_callback', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = h.adapter();
      expect(a.isReady()).assertFalse();
      expect(a.initialize()).assertTrue();
      expect(h.port.events.join(',')).assertEqual('init');
      expect(a.isReady()).assertFalse();
      expect(a.supportsSdkToken()).assertFalse();
      h.init(0).onSuccess();
      await flush();
      expect(a.isReady()).assertTrue();
      expect(a.supportsSdkToken()).assertTrue();
      expect(h.initFailures).assertEqual(0);
    });

    it('i02_async_init_failure_is_reported_and_leaves_unavailable', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = h.adapter();
      expect(a.initialize()).assertTrue();
      expect(h.port.inits.length).assertEqual(1);
      h.init(0).onFailure(1000, 'fixture init failure');
      await flush();
      expect(h.initFailures).assertEqual(1);
      expect(a.isReady()).assertFalse();
      expect(a.supportsSdkToken()).assertFalse();
    });

    it('i03_retry_initializes_exactly_once_more', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = h.adapter();
      expect(a.initialize()).assertTrue();
      h.init(0).onFailure(1000, 'fixture init failure');
      await flush();
      a.retryInitIfFailed();
      expect(h.port.inits.length).assertEqual(2);
      h.init(1).onFailure(1000, 'fixture init failure');
      await flush();
      expect(a.retryInitIfFailed()).assertFalse();
      expect(h.port.inits.length).assertEqual(2);
      expect(a.supportsSdkToken()).assertFalse();
    });

    it('i04_successful_retry_makes_ready', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = h.adapter();
      expect(a.initialize()).assertTrue();
      h.init(0).onFailure(2000, 'fixture init failure');
      await flush();
      a.retryInitIfFailed();
      expect(h.port.inits.length).assertEqual(2);
      h.init(1).onSuccess();
      await flush();
      expect(a.isReady()).assertTrue();
      expect(a.supportsSdkToken()).assertTrue();
      expect(a.retryInitIfFailed()).assertTrue();
      expect(h.port.inits.length).assertEqual(2);
    });

    it('i05_no_retry_before_consent_and_initialize_not_repeated', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = h.adapter();
      expect(a.retryInitIfFailed()).assertFalse();
      expect(h.port.inits.length).assertEqual(0);
      expect(a.initialize()).assertTrue();
      a.initialize();
      expect(h.port.inits.length).assertEqual(1);
    });

    it('i06_without_window_stage_sdk_token_is_not_supported', 0, async () => {
      const h: Harness = new Harness();
      h.port.window = false;
      const a: SdkBaichuanAdapter = await h.ready();
      expect(a.supportsSdkToken()).assertFalse();
      h.port.window = true;
      expect(a.supportsSdkToken()).assertTrue();
    });

    it('i07_consent_withdrawal_without_opening_never_logs_out_and_stops_using_sdk_in_this_process', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      expect(a.supportsSdkToken()).assertTrue();
      a.onConsentWithdrawn();
      await flush();
      expect(h.port.count('logout')).assertEqual(0);
      expect(a.supportsSdkToken()).assertFalse();
      const box: Box = await h.start(a);
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
      expect(h.port.count('authorize:')).assertEqual(0);
      // 本进程不再初始化（再同意要等下次冷启动）
      a.initialize();
      a.retryInitIfFailed();
      expect(h.port.inits.length).assertEqual(1);
    });

    it('i08_sdk_steps_are_not_opened_by_this_adapter', 0, async () => {
      // 本单不接 openByUrl：sdk 步骤照旧报 INIT_FAILED，执行器按 fallbacks 继续（骨架上就绿，钉住不改行为）
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = h.adapter();
      expect(await a.open('https://s.click.example.test/t?e=abc')).assertEqual(BaichuanOpenResult.INIT_FAILED);
      expect(h.port.events.length).assertEqual(0);
    });

    // ---------------------------------------------------------------- 授权前置
    it('a01_preconditions_fail_without_calling_the_sdk', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      expect(kindOf(await h.start(a, ''))).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
      expect(kindOf(await h.start(a, '   '))).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
      h.port.window = false;
      expect(kindOf(await h.start(a))).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
      h.port.window = true;
      h.account = null;
      expect(kindOf(await h.start(a))).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
      expect(h.port.count('authorize:')).assertEqual(0);
      expect(h.port.count('logout')).assertEqual(0);
      // 没就绪
      const other: Harness = new Harness();
      const notReady: SdkBaichuanAdapter = other.adapter();
      expect(kindOf(await other.start(notReady))).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
      expect(other.port.events.length).assertEqual(0);
      // 对照：条件都满足时调 SDK（证明上面不是恒 FAILED 才绿）
      h.account = ACCOUNT;
      await h.start(a);
      expect(h.port.count('authorize:')).assertEqual(1);
    });

    it('a02_app_key_is_passed_verbatim', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      await h.start(a, '  ' + APP_KEY + '  ');
      expect(h.port.auths.length).assertEqual(1);
      expect(h.lastAuth().appKey).assertEqual('  ' + APP_KEY + '  ');
    });

    it('a03_only_one_authorization_at_a_time', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      const first: Box = await h.start(a);
      const second: Box = await h.start(a);
      expect(kindOf(second)).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
      expect(h.port.count('authorize:')).assertEqual(1);
      h.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
      expect(kindOf(first)).assertEqual(BaichuanAuthResult.TOKEN);
      expect(first.result?.accessToken).assertEqual(TOKEN);
    });

    it('a04_calls_are_at_least_one_second_apart', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      await h.start(a);
      expect(h.port.count('authorize:')).assertEqual(1);
      h.lastAuth().onFailure(SdkBaichuanAdapter.AUTH_USER_CANCEL, 'fixture');
      await flush();
      h.timers.advance(300);
      const second: Box = await h.start(a);
      expect(h.port.count('authorize:')).assertEqual(1);
      h.timers.advance(799);
      await flush();
      expect(h.port.count('authorize:')).assertEqual(1);
      h.timers.advance(1);
      await flush();
      expect(h.port.count('authorize:')).assertEqual(2);
      expect(kindOf(second)).assertEqual('pending');
    });

    it('a05_leaving_while_waiting_for_the_interval_abandons', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      await h.start(a);
      expect(h.port.count('authorize:')).assertEqual(1);
      h.lastAuth().onFailure(SdkBaichuanAdapter.AUTH_USER_CANCEL, 'fixture');
      await flush();
      h.timers.advance(300);
      const second: Box = await h.start(a);
      h.alive = false;
      h.timers.advance(5000);
      await flush();
      expect(h.port.count('authorize:')).assertEqual(1);
      expect(kindOf(second)).assertEqual(BaichuanAuthResult.FAILED);
    });

    it('a06_callbacks_after_the_page_left_are_dropped', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      const box: Box = await h.start(a);
      expect(h.port.auths.length).assertEqual(1);
      h.alive = false;
      h.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.FAILED);
      expect(box.result?.accessToken).assertEqual('');
      expect(h.late.length).assertEqual(0);
    });

    // ---------------------------------------------------------------- 码映射与 expire
    it('m01_user_cancel_code_is_cancelled', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      const box: Box = await h.start(a);
      expect(h.port.auths.length).assertEqual(1);
      h.lastAuth().onFailure('AUTH_USER_CANCEL', 'fixture');
      await flush();
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.CANCELLED);
    });

    it('m02_other_codes_are_failed', 0, async () => {
      const codes: string[] = ['AUTH_NOT_INIT', 'AUTH_UI_ERROR', 'AUTH_NETWORK_ERROR', 'AUTH_FREQUENCY_LIMIT', 'AUTH_SOMETHING_NEW',
        'auth_user_cancel', ''];
      for (const code of codes) {
        const h: Harness = new Harness();
        const a: SdkBaichuanAdapter = await h.ready();
        const box: Box = await h.start(a);
        expect(h.port.auths.length).assertEqual(1);
        h.lastAuth().onFailure(code, 'fixture');
        await flush();
        expect(kindOf(box)).assertEqual(BaichuanAuthResult.FAILED);
      }
    });

    it('m03_positive_integer_seconds_is_a_token', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      const box: Box = await h.start(a);
      expect(h.port.auths.length).assertEqual(1);
      h.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.TOKEN);
      expect(box.result?.accessToken).assertEqual(TOKEN);
      expect(box.result?.expiresIn).assertEqual(7200);
    });

    it('m04_unparseable_or_non_positive_expire_is_failed', 0, async () => {
      const values: string[] = ['0', '-1', 'abc', '', '72.5', '2026-11-28T16:00:00+08:00', '2026-11-28 16:00:00'];
      for (const v of values) {
        const h: Harness = new Harness();
        const a: SdkBaichuanAdapter = await h.ready();
        const box: Box = await h.start(a);
        expect(h.port.auths.length).assertEqual(1);
        h.lastAuth().onSuccess(TOKEN, v);
        await flush();
        expect(kindOf(box)).assertEqual(BaichuanAuthResult.FAILED);
        expect(box.result?.accessToken).assertEqual('');
      }
    });

    it('m05_empty_token_is_failed', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      const box: Box = await h.start(a);
      expect(h.port.auths.length).assertEqual(1);
      h.lastAuth().onSuccess('', '7200');
      await flush();
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.FAILED);
    });

    // ---------------------------------------------------------------- 超时兜底（Q1）
    it('c01_back_from_background_and_silent_for_t_is_cancelled', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      const box: Box = await h.start(a);
      expect(h.port.auths.length).assertEqual(1);
      h.roundTrip(a);
      h.timers.advance(BAICHUAN_CANCEL_TIMEOUT_MILLIS - 1);
      await flush();
      expect(kindOf(box)).assertEqual('pending');
      h.timers.advance(1);
      await flush();
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.CANCELLED);
    });

    it('c02_without_going_to_background_there_is_no_countdown', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      const box: Box = await h.start(a);
      expect(h.port.auths.length).assertEqual(1);
      a.onAppForeground();
      h.timers.advance(60000);
      await flush();
      expect(kindOf(box)).assertEqual('pending');
      h.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.TOKEN);
    });

    it('c03_going_to_background_again_stops_and_coming_back_restarts_the_countdown', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      const box: Box = await h.start(a);
      expect(h.port.auths.length).assertEqual(1);
      h.roundTrip(a);
      h.timers.advance(5000);
      a.onAppBackground();
      h.timers.advance(60000);
      await flush();
      expect(kindOf(box)).assertEqual('pending');
      a.onAppForeground();
      h.timers.advance(BAICHUAN_CANCEL_TIMEOUT_MILLIS - 1);
      await flush();
      expect(kindOf(box)).assertEqual('pending');
      h.timers.advance(1);
      await flush();
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.CANCELLED);
    });

    it('c04_t_is_injectable', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = await h.ready(3000);
      const box: Box = await h.start(a);
      expect(h.port.auths.length).assertEqual(1);
      h.roundTrip(a);
      h.timers.advance(2999);
      await flush();
      expect(kindOf(box)).assertEqual('pending');
      h.timers.advance(1);
      await flush();
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.CANCELLED);
    });

    it('c05_late_token_after_timeout_goes_to_late_sink_once', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      const box: Box = await h.start(a);
      expect(h.port.auths.length).assertEqual(1);
      h.roundTrip(a);
      h.timers.advance(BAICHUAN_CANCEL_TIMEOUT_MILLIS);
      await flush();
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.CANCELLED);
      h.lastAuth().onSuccess(LATE, '7200');
      await flush();
      expect(h.late.length).assertEqual(1);
      expect(h.late[0].kind).assertEqual(BaichuanAuthResult.TOKEN);
      expect(h.late[0].accessToken).assertEqual(LATE);
      expect(h.late[0].expiresIn).assertEqual(7200);
      // 结局不改写
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.CANCELLED);
      // 同一次授权的重复回调不再交
      h.lastAuth().onSuccess(LATE, '7200');
      await flush();
      expect(h.late.length).assertEqual(1);
    });

    it('c06_late_token_the_page_no_longer_takes_is_dropped_and_not_kept', 0, async () => {
      const h: Harness = new Harness();
      h.acceptLate = false;
      const a: SdkBaichuanAdapter = await h.ready();
      await h.start(a);
      expect(h.port.auths.length).assertEqual(1);
      h.roundTrip(a);
      h.timers.advance(BAICHUAN_CANCEL_TIMEOUT_MILLIS);
      await flush();
      h.lastAuth().onSuccess(LATE, '7200');
      await flush();
      expect(h.late.length).assertEqual(1);
      // 下一次授权是新的一次：不拿旧令牌顶替，等新回调
      h.timers.advance(1000);
      const next: Box = await h.start(a);
      expect(h.port.count('authorize:')).assertEqual(2);
      expect(kindOf(next)).assertEqual('pending');
      h.lastAuth().onSuccess(TOKEN, '3600');
      await flush();
      expect(next.result?.accessToken).assertEqual(TOKEN);
    });

    it('c07_late_failures_and_unparseable_late_tokens_are_not_handed_over', 0, async () => {
      const results: string[] = ['fail:AUTH_NETWORK_ERROR', 'fail:AUTH_USER_CANCEL', 'ok:abc', 'ok:0'];
      for (const r of results) {
        const h: Harness = new Harness();
        const a: SdkBaichuanAdapter = await h.ready();
        const box: Box = await h.start(a);
        expect(h.port.auths.length).assertEqual(1);
        h.roundTrip(a);
        h.timers.advance(BAICHUAN_CANCEL_TIMEOUT_MILLIS);
        await flush();
        expect(kindOf(box)).assertEqual(BaichuanAuthResult.CANCELLED);
        if (r.startsWith('fail:')) {
          h.lastAuth().onFailure(r.substring(5), 'fixture');
        } else {
          h.lastAuth().onSuccess(LATE, r.substring(3));
        }
        await flush();
        expect(h.late.length).assertEqual(0);
      }
    });

    it('c08_a_callback_before_t_clears_the_countdown', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      const box: Box = await h.start(a);
      expect(h.port.auths.length).assertEqual(1);
      h.roundTrip(a);
      h.timers.advance(3000);
      h.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.TOKEN);
      h.timers.advance(60000);
      await flush();
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.TOKEN);
      expect(h.late.length).assertEqual(0);
    });

    // ---------------------------------------------------------------- 用户兜底 logout（Q13）
    it('u01_first_authorization_in_process_logs_out_first_and_waits', 0, async () => {
      const h: Harness = new Harness();
      h.port.holdLogout = true;
      const a: SdkBaichuanAdapter = await h.ready();
      await h.start(a);
      expect(h.port.events.join(',')).assertEqual('init,logout');
      expect(h.port.heldLogouts.length).assertEqual(1);
      h.port.heldLogouts[0]();
      await flush();
      expect(h.port.events.join(',')).assertEqual('init,logout,authorize:' + APP_KEY);
    });

    it('u02_same_account_after_success_does_not_log_out_again', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      await h.start(a);
      expect(h.port.auths.length).assertEqual(1);
      h.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
      h.timers.advance(1100);
      await h.start(a);
      await flush();
      expect(h.port.count('logout')).assertEqual(1);
      expect(h.port.count('authorize:')).assertEqual(2);
    });

    it('u03_another_account_logs_out_before_authorizing', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      await h.start(a);
      expect(h.port.auths.length).assertEqual(1);
      h.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
      h.account = OTHER_ACCOUNT;
      h.timers.advance(1100);
      await h.start(a);
      await flush();
      expect(h.port.events.join(',')).assertEqual('init,logout,authorize:' + APP_KEY + ',logout,authorize:' + APP_KEY);
    });

    it('u04_no_mark_after_cancel_or_failure_so_next_logs_out_again', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      await h.start(a);
      expect(h.port.auths.length).assertEqual(1);
      h.lastAuth().onFailure('AUTH_USER_CANCEL', 'fixture');
      await flush();
      h.timers.advance(1100);
      await h.start(a);
      expect(h.port.auths.length).assertEqual(2);
      h.lastAuth().onFailure('AUTH_NETWORK_ERROR', 'fixture');
      await flush();
      h.timers.advance(1100);
      await h.start(a);
      await flush();
      expect(h.port.count('logout')).assertEqual(3);
      expect(h.port.count('authorize:')).assertEqual(3);
    });

    it('u05_session_reset_logs_out_and_clears_the_mark', 0, async () => {
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      await h.start(a);
      expect(h.port.auths.length).assertEqual(1);
      h.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
      a.onSessionReset();
      await flush();
      expect(h.port.count('logout')).assertEqual(2);
      // 会话结束不等于撤回同意：SDK 照常可用
      expect(a.supportsSdkToken()).assertTrue();
      h.timers.advance(1100);
      await h.start(a);
      await flush();
      // 标记已清：同一账号也要先 logout
      expect(h.port.count('logout')).assertEqual(3);
      expect(h.port.count('authorize:')).assertEqual(2);
    });

    it('u06_cold_start_with_the_same_account_logs_out_first', 0, async () => {
      // 标记只放内存（Q13）：上一个进程（实例）授权成功过，新进程第一次授权照样先 logout
      const before: Harness = new Harness();
      const old: SdkBaichuanAdapter = await before.ready();
      await before.start(old);
      expect(before.port.auths.length).assertEqual(1);
      before.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
      const h: Harness = new Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      await h.start(a);
      expect(h.port.events.join(',')).assertEqual('init,logout,authorize:' + APP_KEY);
    });
  });
}
