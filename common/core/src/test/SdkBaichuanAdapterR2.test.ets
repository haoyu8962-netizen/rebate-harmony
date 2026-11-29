// HM-17（TB-APP-AUTH-HM）评审 r2 修复补的用例（夹具同 SdkBaichuanAdapterR1.test）。令牌、appKey、账号都是 fixture 假值。
// - N1 30104 恢复后判取消、晚到的令牌配最近一次拉起所用的授权上下文（购买夹具 + 真适配层，端到端到 bindings 的请求体）；
// - N2 撤回同意之后不再碰 SDK：再来的会话结束 / 再次撤回不 logout；初始化在途时撤回、之后才成功，不置就绪、wanted 为 false（端口据此不再
//   交 windowStage，真绑定那一侧由 tools/ci/hm17/test_hm17.py 的 W7 钉）；撤回后初始化的失败 / 超时不上报；
// - N3 评审列的不等价变异逐个补：x01 会话结束 / 撤回关晚到窗口、x02 晚到时核发起页还在、x03 已在后台发起不拉起、x04 logout 的 onComplete
//   回两次、x05 authorize 同步抛错、x06 没就绪时会话结束不 logout、x07 会话结束的 logout 抛错不外泄、x08 init 同步抛错；撤回后超时不上报
//   并在 n2_03；x09 拉起前第二道 supportsSdkToken（安卓 r2 N3 对到鸿蒙）；
// - N4（D10-3926 ②）本端原因一律 NOT_LAUNCHED、不排除 sdk_token，同页再点仍走 sdk_token；SDK 那边的失败照旧 FAILED、照旧排除；
// - D10-3933 ② 退回未就绪时已开着的浮层不收（b01–b04）；明确失败之后只有 onSuccess 能翻回就绪（n6_01 / n6_02）；
// - D10-3927 会话结束 / 撤回同意只在本进程调起过授权时 logout（o01–o04）；
// - N6（D10-3926 ③）Promise true 之后又来 onFailure 退回未就绪、照报一次、走现有重试：与 D10-3888、只报一次、重试 1 次、撤回逐种交错。
import { describe, it, expect } from '@ohos/hypium';
import { AuthManageController, BaichuanAuthResult, PurchaseDialogKind, SdkBaichuanAdapter } from '../../Index';
import {
  BAICHUAN_AUTHORIZE_INTERVAL_MILLIS, BAICHUAN_CANCEL_TIMEOUT_MILLIS, BAICHUAN_INIT_TIMEOUT_MILLIS, BAICHUAN_LOGOUT_TIMEOUT_MILLIS
} from '../main/ets/tradejump/SdkBaichuanAdapter';
import { flush } from './NetworkTestRig';
import { HeldCall } from './OpenPurchaseIntegration.test';
import { kindOf, R1Box, R1Harness, retryAndAuthorize } from './SdkBaichuanAdapterR1.test';
import {
  ACTIVE_TAOBAO, COMPLETED_TAP_AGAIN_KEY, CountingWebCode, FakeSdkBaichuan, SDK_APP_KEY, SdkManageFixture, SdkPurchaseFixture,
  sdkAuthContext
} from './TbAuthSdkRig';

const TOKEN: string = 'fixture-sdk-token';
const LATE: string = 'fixture-late-sdk-token';
const ACCOUNT: string = 'fixture-account-1001';
const OTHER_ACCOUNT: string = 'fixture-account-2002';

/** N6 的一种交错顺序：steps 逐步执行，之后核就绪、startup 上报次数、init 调用次数。 */
class InitOrder {
  readonly steps: string;
  readonly ready: boolean;
  readonly reports: number;
  readonly inits: number;

  constructor(steps: string, ready: boolean, reports: number, inits: number) {
    this.steps = steps;
    this.ready = ready;
    this.reports = reports;
    this.inits = inits;
  }
}

/**
 * 步骤：T = Promise true、N = Promise false、S = onSuccess、F = onFailure（后面的数字是第几次 init，0 起）；O = 过 15 秒；R = retryInitIfFailed；
 * W = 撤回同意。
 */
async function runInitSteps(h: R1Harness, a: SdkBaichuanAdapter, steps: string): Promise<void> {
  for (const step of steps.split(' ')) {
    const kind: string = step.charAt(0);
    const index: number = step.length > 1 ? Number(step.charAt(1)) : 0;
    if (kind === 'T') {
      h.init(index).onResolved(true);
    } else if (kind === 'N') {
      h.init(index).onResolved(false);
    } else if (kind === 'S') {
      h.init(index).onSuccess();
    } else if (kind === 'F') {
      h.init(index).onFailure(1000, 'fixture init failure');
    } else if (kind === 'O') {
      await h.advance(BAICHUAN_INIT_TIMEOUT_MILLIS);
    } else if (kind === 'R') {
      a.retryInitIfFailed();
    } else if (kind === 'W') {
      a.onConsentWithdrawn();
    }
    await flush();
  }
}

/** 购买夹具用的百川：授权交给真的 SdkBaichuanAdapter，晚到令牌的接收方随每次授权带上（同 AppTrade 的 InitiatorBaichuan）。 */
export class LateBackedSdk extends FakeSdkBaichuan {
  private readonly real: SdkBaichuanAdapter;
  lateSink: (token: BaichuanAuthResult) => boolean = (_t: BaichuanAuthResult): boolean => false;

  constructor(real: SdkBaichuanAdapter) {
    super();
    this.real = real;
  }

  supportsSdkToken(): boolean {
    return this.real.supportsSdkToken();
  }

  authorize(appKey: string, alive: () => boolean, permitted: () => boolean): Promise<BaichuanAuthResult> {
    this.appKeys.push(appKey);
    return this.real.authorizeFor(appKey, alive, permitted, (token: BaichuanAuthResult): boolean => this.lateSink(token));
  }
}

function sdkBody(state: string, token: string, expiresIn: number): string {
  return '{"state":"' + state + '","auth_method":"sdk_token","access_token":"' + token + '","expires_in":' + expiresIn + '}';
}

function bodyOf(call: HeldCall | undefined): string {
  return call === undefined ? '' : call.request.body ?? '';
}

/** 授权期间进过后台又回来，静默到上限：判取消（超时兜底）。 */
async function cancelByTimeout(h: R1Harness, a: SdkBaichuanAdapter): Promise<void> {
  a.onAppBackground();
  a.onAppForeground();
  await h.advance(BAICHUAN_CANCEL_TIMEOUT_MILLIS);
}

export default function sdkBaichuanAdapterR2Test() {
  describe('SdkBaichuanAdapterR2', () => {
    // ---------------------------------------------------------------- N1 30104 恢复后判取消，晚到令牌配最近一次拉起的授权上下文
    it('n1_01_late_token_after_30104_recovery_is_submitted_with_the_latest_state', 0, async () => {
      for (const recoveries of [0, 1, 2]) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = await h.ready();
        const sdk: LateBackedSdk = new LateBackedSdk(a);
        const web: CountingWebCode = new CountingWebCode();
        const f: SdkPurchaseFixture = new SdkPurchaseFixture(sdk, web);
        sdk.lateSink = (token: BaichuanAuthResult): boolean => f.controller.onLateSdkToken(token);
        await f.buyAndAuthorize('st_01');
        expect(h.port.count('authorize')).assertEqual(1);
        for (let i: number = 1; i <= recoveries; i++) {
          // App 内拿到令牌（没进过后台，许可还在）→ bindings 回 30104（没有 reason：state 过期或已用）→ auth-url 给新的 state 与 appkey
          h.lastAuth().onSuccess(TOKEN, '7200');
          await flush();
          expect(f.binds().length).assertEqual(i);
          expect(bodyOf(f.binds()[i - 1])).assertEqual(sdkBody('st_0' + i, TOKEN, 7200));
          f.binds()[i - 1].fail(30104);
          await flush();
          const urls: HeldCall[] = f.port.ofOp('getUnionAuthUrl');
          expect(urls.length).assertEqual(i);
          urls[i - 1].ok(sdkAuthContext('st_0' + (i + 1), 'fixture-key-0' + (i + 1)));
          await flush();
          await h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS);
          expect(h.port.count('authorize')).assertEqual(i + 1);
          expect(h.port.appKeys[i]).assertEqual('fixture-key-0' + (i + 1));
        }
        expect(h.port.appKeys[0]).assertEqual(SDK_APP_KEY);
        // 最近一次进过后台、静默判取消 → 二选一；晚到的令牌是用最近一次的 state 与 appkey 授权的
        f.controller.onBackground();
        a.onAppBackground();
        a.onAppForeground();
        f.controller.onForeground();
        await h.advance(BAICHUAN_CANCEL_TIMEOUT_MILLIS);
        expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_DECLINED);
        expect(f.controller.state.dialog?.failed).assertFalse();
        h.lastAuth().onSuccess(LATE, '3600');
        await flush();
        expect(f.binds().length).assertEqual(recoveries + 1);
        expect(bodyOf(f.binds()[recoveries])).assertEqual(sdkBody('st_0' + (recoveries + 1), LATE, 3600));
        f.binds()[recoveries].ok(ACTIVE_TAOBAO);
        await flush();
        expect(f.controller.state.toast?.key).assertEqual(COMPLETED_TAP_AGAIN_KEY);
        expect(f.opens().length).assertEqual(1);
        expect(h.port.count('authorize')).assertEqual(recoveries + 1);
        expect(web.calls).assertEqual(0);
      }
    });

    // ---------------------------------------------------------------- N2 撤回同意之后不再碰 SDK
    it('n2_01_session_end_after_withdrawal_never_logs_out_again', 0, async () => {
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      expect(h.init(0).wanted()).assertTrue();
      // 调起过授权
      await h.start(a);
      expect(h.port.events.join(',')).assertEqual('init,logout,authorize');
      h.port.events.length = 0;
      // 对照：没撤回时每次会话结束都 logout，SDK 还要用
      a.onSessionReset();
      a.onSessionReset();
      expect(h.port.count('logout')).assertEqual(2);
      expect(h.init(0).wanted()).assertTrue();
      // 撤回那次 logout 一次
      a.onConsentWithdrawn();
      expect(h.port.count('logout')).assertEqual(3);
      expect(h.init(0).wanted()).assertFalse();
      // 之后的会话结束、再次撤回都不再碰
      a.onSessionReset();
      a.onSessionReset();
      a.onConsentWithdrawn();
      await flush();
      expect(h.port.events.join(',')).assertEqual('logout,logout,logout');
    });

    it('n2_02_init_succeeding_after_withdrawal_is_ignored', 0, async () => {
      for (const how of ['callback', 'promise']) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = h.adapter();
        expect(a.initialize()).assertTrue();
        expect(h.init(0).wanted()).assertTrue();
        a.onConsentWithdrawn();
        // 端口据此不再交 windowStage、不再调 Alibc.init
        expect(h.init(0).wanted()).assertFalse();
        if (how === 'callback') {
          h.init(0).onSuccess();
        } else {
          h.init(0).onResolved(true);
        }
        await flush();
        expect(a.isReady()).assertFalse();
        expect(a.supportsSdkToken()).assertFalse();
        expect(h.diag.filter((l: string) => l === 'init success after withdrawal: ignored').length).assertEqual(1);
        expect(h.diag.filter((l: string) => l.indexOf('ready') >= 0).length).assertEqual(0);
        a.onSessionReset();
        a.onConsentWithdrawn();
        expect(a.initialize()).assertFalse();
        expect(a.retryInitIfFailed()).assertFalse();
        await flush();
        expect(h.port.events.join(',')).assertEqual('init');
        expect(h.diagClean()).assertTrue();
      }
    });

    it('n2_03_init_failing_or_timing_out_after_withdrawal_is_not_reported', 0, async () => {
      for (const how of ['timeout', 'callback', 'promise']) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = h.adapter();
        expect(a.initialize()).assertTrue();
        a.onConsentWithdrawn();
        if (how === 'timeout') {
          await h.advance(BAICHUAN_INIT_TIMEOUT_MILLIS);
        } else if (how === 'callback') {
          h.init(0).onFailure(1000, 'fixture init failure');
        } else {
          h.init(0).onResolved(false);
        }
        await flush();
        expect(h.initFailures).assertEqual(0);
        expect(a.isReady()).assertFalse();
        expect(h.port.events.join(',')).assertEqual('init');
      }
    });

    // ---------------------------------------------------------------- N3 评审 r2 的不等价变异
    it('x01_session_end_or_withdrawal_closes_the_late_window', 0, async () => {
      for (const how of ['reset', 'withdraw']) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = await h.ready();
        const mine: BaichuanAuthResult[] = [];
        const box: R1Box = await h.start(a, null, (t: BaichuanAuthResult): boolean => {
          mine.push(t);
          return true;
        });
        await cancelByTimeout(h, a);
        expect(kindOf(box)).assertEqual(BaichuanAuthResult.CANCELLED);
        if (how === 'reset') {
          a.onSessionReset();
        } else {
          a.onConsentWithdrawn();
        }
        // 同一账号、页面还在：晚到令牌也不交
        h.lastAuth().onSuccess(LATE, '7200');
        await flush();
        expect(mine.length).assertEqual(0);
        expect(h.late.length).assertEqual(0);
      }
    });

    it('x02_late_token_after_the_page_left_is_dropped_by_the_adapter', 0, async () => {
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      const box: R1Box = await h.start(a);
      await cancelByTimeout(h, a);
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.CANCELLED);
      h.alive = false;
      h.lastAuth().onSuccess(LATE, '7200');
      await flush();
      expect(h.late.length).assertEqual(0);
    });

    it('x03_started_while_already_in_background_never_opens', 0, async () => {
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      a.onAppBackground();
      const box: R1Box = await h.start(a);
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.NOT_PERMITTED);
      expect(h.port.count('authorize')).assertEqual(0);
      // 回到前台也不会补拉起；用户在前台再点才拉起
      a.onAppForeground();
      await h.advance(BAICHUAN_CANCEL_TIMEOUT_MILLIS);
      expect(h.port.count('authorize')).assertEqual(0);
      const again: R1Box = await h.start(a);
      expect(h.port.count('authorize')).assertEqual(1);
      expect(kindOf(again)).assertEqual('pending');
    });

    it('x04_logout_completing_twice_authorizes_once', 0, async () => {
      const h: R1Harness = new R1Harness();
      h.port.holdLogout = true;
      const a: SdkBaichuanAdapter = await h.ready();
      const box: R1Box = await h.start(a);
      h.port.heldLogouts[0]();
      h.port.heldLogouts[0]();
      await h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS * 2);
      expect(h.port.count('authorize')).assertEqual(1);
      expect(kindOf(box)).assertEqual('pending');
    });

    it('x05_authorize_throwing_settles_and_frees_the_single_flight', 0, async () => {
      const h: R1Harness = new R1Harness();
      h.port.throwAuthorize = true;
      const a: SdkBaichuanAdapter = await h.ready();
      const first: R1Box = await h.start(a);
      expect(h.port.count('authorize')).assertEqual(1);
      expect(kindOf(first)).assertEqual(BaichuanAuthResult.FAILED);
      // 抛错之后才到的回调不交令牌
      h.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
      expect(kindOf(first)).assertEqual(BaichuanAuthResult.FAILED);
      expect(h.late.length).assertEqual(0);
      h.port.throwAuthorize = false;
      await h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS);
      const second: R1Box = await h.start(a);
      expect(h.port.count('authorize')).assertEqual(2);
      expect(kindOf(second)).assertEqual('pending');
    });

    it('x06_session_end_before_the_sdk_is_ready_never_logs_out', 0, async () => {
      for (const stage of ['idle', 'pending', 'failed']) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = h.adapter();
        if (stage !== 'idle') {
          expect(a.initialize()).assertTrue();
        }
        if (stage === 'failed') {
          h.init(0).onFailure(1000, 'fixture init failure');
        }
        a.onSessionReset();
        a.onConsentWithdrawn();
        await flush();
        expect(h.port.count('logout')).assertEqual(0);
      }
    });

    it('x07_session_end_logout_throwing_does_not_leak_to_the_caller', 0, async () => {
      for (const how of ['reset', 'withdraw']) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = await h.ready();
        await h.start(a);
        expect(h.port.events.join(',')).assertEqual('init,logout,authorize');
        h.port.throwLogout = true;
        let thrown: boolean = false;
        try {
          if (how === 'reset') {
            a.onSessionReset();
          } else {
            a.onConsentWithdrawn();
          }
        } catch (e) {
          thrown = true;
        }
        expect(thrown).assertFalse();
        expect(h.port.count('logout')).assertEqual(2);
        expect(h.diag.indexOf('session end logout threw') >= 0).assertTrue();
      }
    });

    it('x08_init_throwing_fails_at_once_without_waiting_for_the_timeout', 0, async () => {
      const h: R1Harness = new R1Harness();
      h.port.throwInit = true;
      const a: SdkBaichuanAdapter = h.adapter();
      expect(a.initialize()).assertTrue();
      expect(h.initFailures).assertEqual(1);
      expect(a.initialize()).assertFalse();
      // 马上就能重试那一次；过了 15 秒也不再报
      h.port.throwInit = false;
      expect(a.retryInitIfFailed()).assertFalse();
      expect(h.port.count('init')).assertEqual(2);
      h.init(1).onSuccess();
      await h.advance(BAICHUAN_INIT_TIMEOUT_MILLIS * 2);
      expect(a.isReady()).assertTrue();
      expect(h.initFailures).assertEqual(1);
    });

    it('x09_sdk_becoming_unavailable_while_waiting_never_opens', 0, async () => {
      // 等 logout 期间窗口没就绪了；等间隔期间初始化退回未就绪了
      const h: R1Harness = new R1Harness();
      h.port.holdLogout = true;
      const a: SdkBaichuanAdapter = await h.ready();
      const box: R1Box = await h.start(a);
      h.port.window = false;
      h.port.heldLogouts[0]();
      await flush();
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
      expect(h.port.count('authorize')).assertEqual(0);

      const g: R1Harness = new R1Harness();
      const b: SdkBaichuanAdapter = g.adapter();
      expect(b.initialize()).assertTrue();
      g.init(0).onResolved(true);
      await g.start(b);
      expect(g.port.count('authorize')).assertEqual(1);
      g.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
      const second: R1Box = await g.start(b);
      expect(kindOf(second)).assertEqual('pending');
      g.init(0).onFailure(1000, 'fixture init failure');
      await g.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS);
      expect(kindOf(second)).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
      expect(g.port.count('authorize')).assertEqual(1);
    });

    // ---------------------------------------------------------------- N4 本端原因不算 sdk_token 失败（D10-3926 ②）
    it('n4_01_preconditions_are_not_launched_and_never_touch_the_sdk', 0, async () => {
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      for (const key of ['', '   ']) {
        const r: BaichuanAuthResult = await a.authorize(key, (): boolean => true, (): boolean => true);
        expect(r.kind).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
      }
      h.port.window = false;
      expect(kindOf(await h.start(a))).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
      h.port.window = true;
      for (const account of ['', 'guest']) {
        h.account = account.length === 0 ? '' : null;
        expect(kindOf(await h.start(a))).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
      }
      h.account = ACCOUNT;
      expect(h.port.events.join(',')).assertEqual('init');
      a.onConsentWithdrawn();
      expect(kindOf(await h.start(a))).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
      const g: R1Harness = new R1Harness();
      expect(kindOf(await g.start(g.adapter()))).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
      expect(g.port.events.length).assertEqual(0);
    });

    it('n4_02_session_end_or_withdrawal_while_waiting_or_open_is_not_launched', 0, async () => {
      for (const how of ['reset', 'withdraw']) {
        for (const waiting of [true, false]) {
          const h: R1Harness = new R1Harness();
          h.port.holdLogout = waiting;
          const a: SdkBaichuanAdapter = await h.ready();
          const box: R1Box = await h.start(a);
          if (how === 'reset') {
            a.onSessionReset();
          } else {
            a.onConsentWithdrawn();
          }
          if (waiting) {
            h.port.heldLogouts[0]();
          } else {
            h.lastAuth().onSuccess(TOKEN, '7200');
          }
          await flush();
          expect(kindOf(box)).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
          expect(box.result?.accessToken).assertEqual('');
          expect(h.late.length).assertEqual(0);
          expect(h.port.count('authorize')).assertEqual(waiting ? 0 : 1);
        }
      }
    });

    it('n4_03_purchase_after_a_local_reason_the_same_page_still_uses_sdk_token', 0, async () => {
      for (const why of ['throw', 'account', 'window', 'reset', 'reset_open', 'guest']) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = await h.ready();
        const web: CountingWebCode = new CountingWebCode();
        const f: SdkPurchaseFixture = new SdkPurchaseFixture(new LateBackedSdk(a), web);
        h.port.throwLogout = why === 'throw';
        h.port.holdLogout = why === 'account' || why === 'window' || why === 'reset';
        if (why === 'guest') {
          h.account = null;
        }
        await f.buyAndAuthorize('st_01');
        if (why === 'account') {
          h.account = OTHER_ACCOUNT;
        } else if (why === 'window') {
          h.port.window = false;
        } else if (why === 'reset' || why === 'reset_open') {
          a.onSessionReset();
        }
        if (h.port.heldLogouts.length > 0) {
          h.port.heldLogouts[0]();
        }
        await flush();
        const opened: number = why === 'reset_open' ? 1 : 0;
        expect(h.port.count('authorize')).assertEqual(opened);
        // 给授权失败，不提交
        expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_DECLINED);
        expect(f.controller.state.dialog?.failed).assertTrue();
        expect(f.binds().length).assertEqual(0);
        // 原因消失后同页再点：仍走 sdk_token，真的调到 SDK，不退到 web_code
        h.port.throwLogout = false;
        h.port.holdLogout = false;
        h.port.window = true;
        h.account = ACCOUNT;
        await retryAndAuthorize(f, 'st_02');
        await h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS);
        expect(f.baichuan.calls).assertEqual(2);
        expect(h.port.count('authorize')).assertEqual(opened + 1);
        expect(web.calls).assertEqual(0);
      }
    });

    it('n4_04_auth_manage_after_a_local_reason_still_uses_sdk_token', 0, async () => {
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      const web: CountingWebCode = new CountingWebCode();
      const f: SdkManageFixture = new SdkManageFixture(new LateBackedSdk(a), web);
      expect(await f.load()).assertTrue();
      h.port.throwLogout = true;
      await f.authorizeTaobao('st_01');
      expect(f.controller.state.toast?.key).assertEqual(AuthManageController.AUTH_FAILED_KEY);
      h.port.throwLogout = false;
      await f.authorizeTaobao('st_02');
      expect(h.port.count('authorize')).assertEqual(1);
      expect(web.calls).assertEqual(0);
    });

    it('n4_05_sdk_side_failures_are_still_failed_and_still_exclude_sdk_token', 0, async () => {
      for (const why of ['code', 'expire', 'throw']) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = await h.ready();
        const web: CountingWebCode = new CountingWebCode();
        const f: SdkPurchaseFixture = new SdkPurchaseFixture(new LateBackedSdk(a), web);
        h.port.throwAuthorize = why === 'throw';
        await f.buyAndAuthorize('st_01');
        if (why === 'code') {
          h.lastAuth().onFailure('AUTH_NETWORK_ERROR', 'fixture');
        } else if (why === 'expire') {
          h.lastAuth().onSuccess(TOKEN, 'soon');
        }
        await flush();
        expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_DECLINED);
        expect(f.controller.state.dialog?.failed).assertTrue();
        h.port.throwAuthorize = false;
        await retryAndAuthorize(f, 'st_02');
        await h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS);
        expect(h.port.count('authorize')).assertEqual(1);
        expect(web.calls).assertEqual(1);
      }
    });

    // ---------------------------------------------------------------- N6 Promise true 之后又来 onFailure（D10-3926 ③）
    it('n6_01_orders_within_one_init', 0, async () => {
      const orders: InitOrder[] = [
        // Promise true 之后的明确失败退回，照报一次；同一个失败再来不重复报；过了 15 秒才来也一样
        new InitOrder('T0 F0', false, 1, 1),
        new InitOrder('T0 F0 F0', false, 1, 1),
        new InitOrder('T0 O F0', false, 1, 1),
        new InitOrder('T0 F0 O', false, 1, 1),
        // 超时报过、迟到的 true 就绪，再来明确失败：退回，不再报
        new InitOrder('O T0 F0', false, 1, 1),
        // 明确失败（onFailure）之后 Promise true 不能翻回（D10-3933 ②，收窄 D10-3888），onSuccess 能，且不再被推翻
        new InitOrder('F0 T0', false, 1, 1),
        new InitOrder('F0 T0 F0', false, 1, 1),
        new InitOrder('F0 T0 S0', true, 1, 1),
        new InitOrder('F0 S0', true, 1, 1),
        new InitOrder('F0 S0 T0', true, 1, 1),
        new InitOrder('N0 F0 S0', true, 1, 1),
        // 超时之后的 true / onSuccess 都能翻回（D10-3882，不收窄）；超时之后又来过 onFailure 的，true 不能
        new InitOrder('O T0', true, 1, 1),
        new InitOrder('O S0', true, 1, 1),
        new InitOrder('O F0 T0', false, 1, 1),
        new InitOrder('O F0 T0 S0', true, 1, 1),
        new InitOrder('F0 O T0', false, 1, 1),
        new InitOrder('N0 S0 F0', true, 1, 1),
        new InitOrder('F0 S0 F0', true, 1, 1),
        // 退回之后又来 onSuccess：就绪，且不再被推翻
        new InitOrder('T0 F0 S0', true, 1, 1),
        new InitOrder('T0 F0 S0 F0', true, 1, 1),
        // onSuccess 到过（不论在 true 之前还是之后）：失败不推翻、不报
        new InitOrder('S0 F0', true, 0, 1),
        new InitOrder('T0 S0 F0', true, 0, 1),
        new InitOrder('S0 T0 F0', true, 0, 1),
        // Promise true 之后的超时、Promise false 不算明确失败
        new InitOrder('T0 O N0', true, 0, 1)
      ];
      for (const o of orders) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = h.adapter();
        expect(a.initialize()).assertTrue();
        await runInitSteps(h, a, o.steps);
        expect(o.steps + ' ready=' + a.isReady() + ' support=' + a.supportsSdkToken() + ' reports=' + h.initFailures + ' inits=' + h.port.inits.length)
          .assertEqual(o.steps + ' ready=' + o.ready + ' support=' + o.ready + ' reports=' + o.reports + ' inits=' + o.inits);
        // 退回就绪之后 initialize 不会重新发起，只走那 1 次重试
        expect(a.initialize()).assertEqual(o.ready);
        expect(h.port.inits.length).assertEqual(o.inits);
        expect(h.diagClean()).assertTrue();
      }
    });

    it('n6_02_orders_with_the_single_retry', 0, async () => {
      const orders: InitOrder[] = [
        // 退回之后走现有的 1 次重试；重试成功就绪；重试也退回：不再报、不再重试
        new InitOrder('T0 F0 R', false, 1, 2),
        new InitOrder('T0 F0 R S1', true, 1, 2),
        new InitOrder('T0 F0 R T1', true, 1, 2),
        new InitOrder('T0 F0 R T1 F1 R R', false, 1, 2),
        new InitOrder('T0 F0 R F1 R', false, 1, 2),
        new InitOrder('T0 F0 R O R', false, 1, 2),
        // 收窄只看同一次 init：第一次明确失败过，重试的 true 照样就绪；第一次的 true 不行
        new InitOrder('F0 R T1', true, 1, 2),
        new InitOrder('F0 R T0', false, 1, 2),
        new InitOrder('F0 R T0 T1', true, 1, 2),
        new InitOrder('F0 R F1 T1', false, 1, 2),
        new InitOrder('F0 R F1 T0 S1', true, 1, 2),
        new InitOrder('O R F0 T1', true, 1, 2),
        new InitOrder('O R F0 T0', false, 1, 2),
        new InitOrder('F0 R O T1', true, 1, 2),
        // 重试用掉之后，第一次迟到的 true 又退回：不另加次数；重试还在途就等它的结论
        new InitOrder('O R T0 F0 R', false, 1, 2),
        new InitOrder('O R T0 F0 S1', true, 1, 2),
        new InitOrder('O R T0 F0 F1 R', false, 1, 2),
        // 一次的失败只收回它自己给的就绪
        new InitOrder('O R T0 F1', true, 1, 2),
        new InitOrder('O R T1 F0', true, 1, 2),
        new InitOrder('O R T0 T1 F0', true, 1, 2),
        new InitOrder('O R T0 T1 F0 F1 R', false, 1, 2),
        new InitOrder('O R S0 T1 F1', true, 1, 2),
        new InitOrder('T0 F0 R S0 F1', true, 1, 2)
      ];
      for (const o of orders) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = h.adapter();
        expect(a.initialize()).assertTrue();
        await runInitSteps(h, a, o.steps);
        expect(o.steps + ' ready=' + a.isReady() + ' reports=' + h.initFailures + ' inits=' + h.port.inits.length)
          .assertEqual(o.steps + ' ready=' + o.ready + ' reports=' + o.reports + ' inits=' + o.inits);
      }
    });

    it('n6_05_taken_back_while_the_retry_is_pending_is_pending_not_failed', 0, async () => {
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = h.adapter();
      expect(a.initialize()).assertTrue();
      await runInitSteps(h, a, 'O R T0 F0');
      // 重试还在途：照「在途」报 true，不算失败；重试也失败了才是失败
      expect(a.isReady()).assertFalse();
      expect(a.initialize()).assertTrue();
      await runInitSteps(h, a, 'F1');
      expect(a.initialize()).assertFalse();
      expect(h.port.inits.length).assertEqual(2);
    });

    it('n6_03_nothing_changes_after_withdrawal', 0, async () => {
      const orders: InitOrder[] = [
        new InitOrder('T0 W F0', false, 0, 1),
        new InitOrder('W T0 F0', false, 0, 1),
        new InitOrder('T0 F0 W S0 R', false, 1, 1),
        new InitOrder('T0 F0 R W F1 T1 F1', false, 1, 2),
        new InitOrder('W O F0 S0 R', false, 0, 1)
      ];
      for (const o of orders) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = h.adapter();
        expect(a.initialize()).assertTrue();
        await runInitSteps(h, a, o.steps);
        const logouts: number = h.port.count('logout');
        a.onSessionReset();
        await flush();
        expect(o.steps + ' ready=' + a.isReady() + ' reports=' + h.initFailures + ' inits=' + h.port.inits.length + ' more=' +
          (h.port.count('logout') - logouts)).assertEqual(o.steps + ' ready=' + o.ready + ' reports=' + o.reports + ' inits=' + o.inits + ' more=0');
        expect(h.diag.filter((l: string) => l.startsWith('init failure after promise true') || l.startsWith('init timeout')).length)
          .assertEqual(o.steps.startsWith('T0 F0') ? 1 : 0);
      }
    });

    it('n6_04_init_taken_back_while_the_purchase_page_waits_keeps_sdk_token', 0, async () => {
      const h: R1Harness = new R1Harness();
      h.port.holdLogout = true;
      const a: SdkBaichuanAdapter = h.adapter();
      expect(a.initialize()).assertTrue();
      h.init(0).onResolved(true);
      const web: CountingWebCode = new CountingWebCode();
      const f: SdkPurchaseFixture = new SdkPurchaseFixture(new LateBackedSdk(a), web);
      await f.buyAndAuthorize('st_01');
      h.init(0).onFailure(1000, 'fixture init failure');
      h.port.heldLogouts[0]();
      await flush();
      expect(h.port.count('authorize')).assertEqual(0);
      expect(f.controller.state.dialog?.failed).assertTrue();
      expect(h.initFailures).assertEqual(1);
      // 现有的 1 次重试成功之后，同页再点仍走 sdk_token
      expect(a.retryInitIfFailed()).assertFalse();
      h.init(1).onSuccess();
      h.port.holdLogout = false;
      await retryAndAuthorize(f, 'st_02');
      expect(h.port.count('authorize')).assertEqual(1);
      expect(web.calls).assertEqual(0);
    });

    // ---------------------------------------------------------------- D10-3927 本进程调起过授权才 logout
    it('o01_never_opened_never_logs_out_on_session_end_or_withdrawal', 0, async () => {
      for (const how of ['reset', 'withdraw']) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = await h.ready();
        if (how === 'reset') {
          a.onSessionReset();
        } else {
          a.onConsentWithdrawn();
        }
        await flush();
        expect(h.port.events.join(',')).assertEqual('init');
        expect(h.diag.join(',')).assertEqual('session end: sdk never opened in this process: no logout');
        expect(h.diagClean()).assertTrue();
      }
    });

    it('o02_opened_logs_out_whatever_the_outcome_was', 0, async () => {
      // 成功、用户取消、失败、authorize 抛错、浮层还开着：都调起过，会话结束 / 撤回各 logout 一次
      for (const how of ['reset', 'withdraw']) {
        for (const outcome of ['token', 'cancel', 'failure', 'throw', 'open']) {
          const h: R1Harness = new R1Harness();
          const a: SdkBaichuanAdapter = await h.ready();
          h.port.throwAuthorize = outcome === 'throw';
          await h.start(a);
          if (outcome === 'token') {
            h.lastAuth().onSuccess(TOKEN, '7200');
          } else if (outcome === 'cancel') {
            h.lastAuth().onFailure(SdkBaichuanAdapter.AUTH_USER_CANCEL, 'fixture');
          } else if (outcome === 'failure') {
            h.lastAuth().onFailure('AUTH_UI_ERROR', 'fixture');
          }
          await flush();
          if (how === 'reset') {
            a.onSessionReset();
          } else {
            a.onConsentWithdrawn();
          }
          await flush();
          expect(h.port.events.join(',')).assertEqual('init,logout,authorize,logout');
        }
      }
    });

    it('o03_only_logging_out_first_is_not_opened', 0, async () => {
      // 换人先 logout 之后没拉起：等待期间会话结束、进过后台、logout 超时、logout 抛错
      for (const why of ['reset', 'background', 'timeout', 'throw']) {
        const h: R1Harness = new R1Harness();
        h.port.holdLogout = true;
        h.port.throwLogout = why === 'throw';
        const a: SdkBaichuanAdapter = await h.ready();
        await h.start(a);
        if (why === 'background') {
          a.onAppBackground();
          a.onAppForeground();
          h.port.heldLogouts[0]();
        } else if (why === 'timeout') {
          await h.advance(BAICHUAN_LOGOUT_TIMEOUT_MILLIS);
        }
        await flush();
        h.port.throwLogout = false;
        a.onSessionReset();
        a.onConsentWithdrawn();
        await flush();
        expect(h.port.events.join(',')).assertEqual('init,logout');
      }
    });

    it('o04_taken_back_init_keeps_the_mark_and_withdrawal_still_ends_it', 0, async () => {
      for (const how of ['reset', 'withdraw', 'retry_pending']) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = h.adapter();
        expect(a.initialize()).assertTrue();
        h.init(0).onResolved(true);
        await h.start(a);
        h.lastAuth().onSuccess(TOKEN, '7200');
        await flush();
        h.init(0).onFailure(1000, 'fixture init failure');
        expect(a.isReady()).assertFalse();
        if (how === 'retry_pending') {
          a.retryInitIfFailed();
        }
        h.port.events.length = 0;
        // 授权过、之后退回未就绪：会话结束照样 logout 一次
        if (how !== 'withdraw') {
          a.onSessionReset();
          expect(h.port.events.join(',')).assertEqual('logout');
        }
        // 撤回那次 logout 一次，之后不再碰 SDK（N2）
        h.port.events.length = 0;
        a.onConsentWithdrawn();
        a.onSessionReset();
        a.onConsentWithdrawn();
        await flush();
        expect(h.port.events.join(',')).assertEqual('logout');
      }
    });

    it('o05_taken_back_while_the_overlay_is_open_keeps_the_mark', 0, async () => {
      for (const how of ['reset', 'withdraw']) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = h.adapter();
        expect(a.initialize()).assertTrue();
        h.init(0).onResolved(true);
        const box: R1Box = await h.start(a);
        expect(h.port.count('authorize')).assertEqual(1);
        // 浮层还开着时退回未就绪：会话结束 / 撤回照样 logout 一次
        h.init(0).onFailure(1000, 'fixture init failure');
        expect(a.isReady()).assertFalse();
        h.port.events.length = 0;
        if (how === 'reset') {
          a.onSessionReset();
        } else {
          a.onConsentWithdrawn();
        }
        await flush();
        expect(h.port.events.join(',')).assertEqual('logout');
        expect(kindOf(box)).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
      }
    });

    // ---------------------------------------------------------------- D10-3933 ② 退回未就绪时已开着的浮层不收
    it('b01_open_overlay_survives_taken_back_and_a_success_is_still_used', 0, async () => {
      for (const account of [ACCOUNT, OTHER_ACCOUNT]) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = h.adapter();
        expect(a.initialize()).assertTrue();
        h.init(0).onResolved(true);
        const web: CountingWebCode = new CountingWebCode();
        const f: SdkPurchaseFixture = new SdkPurchaseFixture(new LateBackedSdk(a), web);
        await f.buyAndAuthorize('st_01');
        expect(h.port.count('authorize')).assertEqual(1);
        h.init(0).onFailure(1000, 'fixture init failure');
        await flush();
        expect(a.isReady()).assertFalse();
        // 浮层不收：还在等 SDK
        expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_SHEET);
        expect(f.controller.state.dialog?.busy).assertTrue();
        h.account = account;
        h.lastAuth().onSuccess(TOKEN, '7200');
        await flush();
        // 成功照收；账号核对不变
        if (account === ACCOUNT) {
          expect(f.binds().length).assertEqual(1);
          expect(bodyOf(f.binds()[0])).assertEqual(sdkBody('st_01', TOKEN, 7200));
        } else {
          expect(f.binds().length).assertEqual(0);
        }
        expect(h.port.count('logout')).assertEqual(1);
      }
    });

    it('b02_failure_code_after_taken_back_is_not_launched_and_keeps_sdk_token', 0, async () => {
      // 退回之后重试已经就绪（retry）的也一样：这次浮层是退回那次开的
      for (const why of ['AUTH_NOT_INIT', 'AUTH_NETWORK_ERROR', 'retry']) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = h.adapter();
        expect(a.initialize()).assertTrue();
        h.init(0).onResolved(true);
        const web: CountingWebCode = new CountingWebCode();
        const f: SdkPurchaseFixture = new SdkPurchaseFixture(new LateBackedSdk(a), web);
        await f.buyAndAuthorize('st_01');
        h.init(0).onFailure(1000, 'fixture init failure');
        a.retryInitIfFailed();
        if (why === 'retry') {
          h.init(1).onSuccess();
        }
        h.lastAuth().onFailure(why === 'retry' ? 'AUTH_UI_ERROR' : why, 'fixture');
        await flush();
        expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_DECLINED);
        expect(f.controller.state.dialog?.failed).assertTrue();
        expect(f.binds().length).assertEqual(0);
        // 重试成功之后同页再点：仍走 sdk_token
        h.init(1).onSuccess();
        await retryAndAuthorize(f, 'st_02');
        await h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS);
        expect(h.port.count('authorize')).assertEqual(2);
        expect(web.calls).assertEqual(0);
        // 新开的这次没赶上退回：失败码照旧算 sdk_token 失败
        h.lastAuth().onFailure('AUTH_NETWORK_ERROR', 'fixture');
        await flush();
        await retryAndAuthorize(f, 'st_03');
        expect(h.port.count('authorize')).assertEqual(2);
        expect(web.calls).assertEqual(1);
      }
    });

    it('b05_unusable_success_after_taken_back_is_still_failed_and_excludes_sdk_token', 0, async () => {
      for (const expire of ['soon', '0', '']) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = h.adapter();
        expect(a.initialize()).assertTrue();
        h.init(0).onResolved(true);
        const box: R1Box = await h.start(a);
        h.init(0).onFailure(1000, 'fixture init failure');
        expect(a.isReady()).assertFalse();
        h.lastAuth().onSuccess(TOKEN, expire);
        await flush();
        // SDK 回了成功但令牌不能用：是这种方式的失败，不归本端原因
        expect(kindOf(box)).assertEqual(BaichuanAuthResult.FAILED);
        expect(box.result?.accessToken).assertEqual('');
      }
      const g: R1Harness = new R1Harness();
      const b: SdkBaichuanAdapter = g.adapter();
      expect(b.initialize()).assertTrue();
      g.init(0).onResolved(true);
      const web: CountingWebCode = new CountingWebCode();
      const f: SdkPurchaseFixture = new SdkPurchaseFixture(new LateBackedSdk(b), web);
      await f.buyAndAuthorize('st_01');
      g.init(0).onFailure(1000, 'fixture init failure');
      g.lastAuth().onSuccess(TOKEN, 'soon');
      await flush();
      expect(f.controller.state.dialog?.failed).assertTrue();
      b.retryInitIfFailed();
      g.init(1).onSuccess();
      await retryAndAuthorize(f, 'st_02');
      await g.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS);
      expect(g.port.count('authorize')).assertEqual(1);
      expect(web.calls).assertEqual(1);
    });

    it('b03_cancel_timeout_and_late_token_after_taken_back_are_unchanged', 0, async () => {
      // 用户取消码照旧是取消
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = h.adapter();
      expect(a.initialize()).assertTrue();
      h.init(0).onResolved(true);
      const box: R1Box = await h.start(a);
      h.init(0).onFailure(1000, 'fixture init failure');
      h.lastAuth().onFailure(SdkBaichuanAdapter.AUTH_USER_CANCEL, 'fixture');
      await flush();
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.CANCELLED);
      // 一直不回调：照 D10-3742 Q1——没进过后台不计时；进过后台回来 8 秒判取消
      const g: R1Harness = new R1Harness();
      const b: SdkBaichuanAdapter = g.adapter();
      expect(b.initialize()).assertTrue();
      g.init(0).onResolved(true);
      const silent: R1Box = await g.start(b);
      g.init(0).onFailure(1000, 'fixture init failure');
      await g.advance(BAICHUAN_CANCEL_TIMEOUT_MILLIS * 2);
      expect(kindOf(silent)).assertEqual('pending');
      await cancelByTimeout(g, b);
      expect(kindOf(silent)).assertEqual(BaichuanAuthResult.CANCELLED);
      g.lastAuth().onSuccess(LATE, '7200');
      await flush();
      expect(g.late.length).assertEqual(1);
      // 判了取消在等晚到时才退回：晚到令牌照交
      const k: R1Harness = new R1Harness();
      const c: SdkBaichuanAdapter = k.adapter();
      expect(c.initialize()).assertTrue();
      k.init(0).onResolved(true);
      const cancelled: R1Box = await k.start(c);
      await cancelByTimeout(k, c);
      expect(kindOf(cancelled)).assertEqual(BaichuanAuthResult.CANCELLED);
      k.init(0).onFailure(1000, 'fixture init failure');
      k.lastAuth().onSuccess(LATE, '7200');
      await flush();
      expect(k.late.length).assertEqual(1);
      expect(k.late[0].accessToken).assertEqual(LATE);
    });

    it('b04_another_init_still_ready_means_not_taken_back', 0, async () => {
      // 第二次 init 也就绪着：第一次的失败没有让 SDK 退回，失败码照旧 FAILED
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = h.adapter();
      expect(a.initialize()).assertTrue();
      await runInitSteps(h, a, 'O R T0 T1');
      const box: R1Box = await h.start(a);
      await runInitSteps(h, a, 'F0');
      expect(a.isReady()).assertTrue();
      h.lastAuth().onFailure('AUTH_NETWORK_ERROR', 'fixture');
      await flush();
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.FAILED);
      // 退回时还在等 logout、之后重试就绪了才拉起的：浮层不是退回时开着的，失败码照旧 FAILED
      const g: R1Harness = new R1Harness();
      g.port.holdLogout = true;
      const b: SdkBaichuanAdapter = g.adapter();
      expect(b.initialize()).assertTrue();
      g.init(0).onResolved(true);
      const waited: R1Box = await g.start(b);
      await runInitSteps(g, b, 'F0 R S1');
      g.port.heldLogouts[0]();
      await flush();
      expect(g.port.count('authorize')).assertEqual(1);
      g.lastAuth().onFailure('AUTH_NETWORK_ERROR', 'fixture');
      await flush();
      expect(kindOf(waited)).assertEqual(BaichuanAuthResult.FAILED);
    });
  });
}
