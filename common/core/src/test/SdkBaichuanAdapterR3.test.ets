// HM-17（TB-APP-AUTH-HM）许可作废口径（D10-3946、D10-3952，与安卓 D10-3929 / D10-3935 一致）与安卓评审 r3 R3-1 对到鸿蒙的两条。夹具同
// SdkBaichuanAdapterR1 / R2.test。令牌、appKey、账号都是 fixture 假值。
// - p01 / p02 适配层：换人先 logout、等间隔期间进过后台（没回来 / 已回来）按 NOT_PERMITTED 交回，不调 authorize，放开单飞；p03 判断顺序：
//   发起页已离开、没就绪 / 换了账号都先于许可；
// - p04 流程层（百川结果由测试给）：第一轮 ABANDONED、第二轮 INTERRUPTED，不带 failedMethod / attemptData；页面已离开时先按 ABANDONED；
// - p05 / p06 购买页、p07 / p08 授权管理页，真适配层：logout / 等间隔 × 第一轮 / 第二轮 × 应用进后台 / 只是发起页被盖住 × 没回来 / 已回来；
// - v01–v04 发起页的许可（D10-3952）：只在拉起那一刻核、顺序、一直有效的照常拉起一次、拉起之后作废的不影响；
// - a01 / a02 授权管理页离开之后：令牌到不调 bindings、适配层以本端原因结束不出授权失败提示；a03 购买页离开之后令牌到不调 bindings；
// - l01–l04 端口 logout 已同步回过 onComplete 之后再抛错（安卓 r3 R3-4 的同形小缺口）：已往下走的授权不结掉、不拉起两次；会话结束 / 撤回
//   同意的 logout 同样抛错不外泄、不影响之后的授权；
// - w01 / w02（评审 r3 R3-3 / R3-4）换人先 logout 之前就清标记；上一次 logout 的晚到回调不吃掉这一次的结果。
import { describe, it, expect } from '@ohos/hypium';
import {
  AuthManageController, BaichuanAuthResult, BaichuanSdkPort, PurchaseDialogKind, SdkBaichuanAdapter, SdkBaichuanDeps, TaobaoAuthFlow,
  TaobaoAuthOutcome
} from '../../Index';
import {
  BAICHUAN_AUTHORIZE_INTERVAL_MILLIS, BAICHUAN_CANCEL_TIMEOUT_MILLIS, BAICHUAN_LOGOUT_TIMEOUT_MILLIS
} from '../main/ets/tradejump/SdkBaichuanAdapter';
import { flush } from './NetworkTestRig';
import { card, HeldCall, HeldPort } from './OpenPurchaseIntegration.test';
import { kindOf, R1Box, R1Harness, R1Port, retryAndAuthorize } from './SdkBaichuanAdapterR1.test';
import { LateBackedSdk } from './SdkBaichuanAdapterR2.test';
import {
  ACTIVE_TAOBAO, AUTH_URL, CountingWebCode, FakeSdkBaichuan, SDK_APP_KEY, SdkManageFixture, SdkPurchaseFixture, sdkAuthContext
} from './TbAuthSdkRig';

const TOKEN: string = 'fixture-sdk-token';
const LATE: string = 'fixture-late-sdk-token';
const OTHER_ACCOUNT: string = 'fixture-account-2002';
/** 等待的两种：换人先 logout、两次调用之间的间隔。 */
const WAITS: string[] = ['logout', 'interval'];
/** 许可作废的两种：应用进后台、只是发起页被盖住（应用没进后台）。 */
const HOWS: string[] = ['app', 'cover'];

/** 授权上下文：先 web_code 后 sdk_token（第一轮走 web_code，30104 恢复后本进程第一次走 sdk_token，要先 logout）。 */
function webFirstContext(state: string): string {
  return '{"auth_url":"' + AUTH_URL + '","state":"' + state + '","auth_methods":["web_code","sdk_token"],"sdk_app_key":"' + SDK_APP_KEY
    + '"}';
}

/** 授权结果由测试按时给的假百川（页面离开之后也照样交回）。 */
class HeldSdk extends FakeSdkBaichuan {
  private resolveFn: ((r: BaichuanAuthResult) => void) | null = null;

  authorize(appKey: string, _alive: () => boolean, _permitted: () => boolean): Promise<BaichuanAuthResult> {
    this.appKeys.push(appKey);
    return new Promise<BaichuanAuthResult>((resolve: (r: BaichuanAuthResult) => void) => {
      this.resolveFn = resolve;
    });
  }

  async answer(r: BaichuanAuthResult): Promise<void> {
    const fn: ((x: BaichuanAuthResult) => void) | null = this.resolveFn;
    this.resolveFn = null;
    if (fn !== null) {
      fn(r);
    }
    await flush();
  }
}

/** 等待结束：logout 回来，或间隔等满。 */
async function finishWait(h: R1Harness, wait: string): Promise<void> {
  if (wait === 'logout') {
    h.port.heldLogouts[h.port.heldLogouts.length - 1]();
    await flush();
  } else {
    await h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS);
  }
}

/** 购买夹具 + 真适配层。 */
class PurchaseCase {
  /** 许可怎么作废（HOWS）。 */
  how: string = 'app';
  readonly h: R1Harness = new R1Harness();
  readonly web: CountingWebCode = new CountingWebCode();
  readonly a: SdkBaichuanAdapter;
  readonly sdk: LateBackedSdk;
  readonly f: SdkPurchaseFixture;

  constructor() {
    this.a = this.h.adapter();
    this.a.initialize();
    this.h.init(0).onSuccess();
    this.sdk = new LateBackedSdk(this.a);
    this.f = new SdkPurchaseFixture(this.sdk, this.web);
    this.sdk.lateSink = (token: BaichuanAuthResult): boolean => this.f.controller.onLateSdkToken(token);
  }

  /** 第一次拉起就停在等待里；返回此前调到过端口 authorize 的次数。 */
  async waitInFirstRound(wait: string): Promise<number> {
    if (wait === 'logout') {
      this.h.port.holdLogout = true;
      await this.f.buyAndAuthorize('st_01');
      return 0;
    }
    // 先授权一次、用户在浮层里取消，马上再点：logout 当场回来，停在间隔里
    await this.f.buyAndAuthorize('st_00');
    this.h.lastAuth().onFailure(SdkBaichuanAdapter.AUTH_USER_CANCEL, 'fixture');
    await flush();
    await retryAndAuthorize(this.f, 'st_01');
    return 1;
  }

  /** 第一轮拿到凭证、bindings 回 30104、刷新授权上下文，第二轮停在等待里；返回此前调到过端口 authorize 的次数。 */
  async waitInSecondRound(wait: string): Promise<number> {
    if (wait === 'logout') {
      this.h.port.holdLogout = true;
      this.f.controller.buy(card(), null);
      this.f.opens()[0].fail(30101, webFirstContext('st_01'));
      await flush();
      this.f.controller.authorize();
      await flush();
    } else {
      await this.f.buyAndAuthorize('st_01');
      this.h.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
    }
    expect(this.f.binds().length).assertEqual(1);
    this.f.binds()[0].fail(30104, wait === 'logout' ? '{"reason":"credential_invalid"}' : '{}');
    await flush();
    this.f.port.ofOp('getUnionAuthUrl')[0].ok(wait === 'logout' ? webFirstContext('st_02') : sdkAuthContext('st_02'));
    await flush();
    return wait === 'logout' ? 0 : 1;
  }

  background(): void {
    if (this.how === 'app') {
      this.a.onAppBackground();
    }
    // 发起页被盖住时 AppTrade.pageVisible 也只调 controller.onBackground
    this.f.controller.onBackground();
  }

  foreground(): void {
    if (this.how === 'app') {
      this.a.onAppForeground();
    }
    this.f.controller.onForeground();
  }
}

/** 授权管理夹具 + 真适配层。 */
class ManageCase {
  /** 许可怎么作废（HOWS）。 */
  how: string = 'app';
  readonly h: R1Harness = new R1Harness();
  readonly web: CountingWebCode = new CountingWebCode();
  readonly a: SdkBaichuanAdapter;
  readonly f: SdkManageFixture;

  constructor() {
    this.a = this.h.adapter();
    this.a.initialize();
    this.h.init(0).onSuccess();
    this.f = new SdkManageFixture(new LateBackedSdk(this.a), this.web);
  }

  lists(): number {
    return this.f.port.ofOp('listUnionBindings').length;
  }

  binds(): HeldCall[] {
    return this.f.port.ofOp('bindUnion');
  }

  async waitInFirstRound(wait: string): Promise<number> {
    expect(await this.f.load()).assertTrue();
    if (wait === 'logout') {
      this.h.port.holdLogout = true;
      await this.f.authorizeTaobao('st_01');
      return 0;
    }
    await this.f.authorizeTaobao('st_00');
    this.h.lastAuth().onFailure(SdkBaichuanAdapter.AUTH_USER_CANCEL, 'fixture');
    await flush();
    await this.f.authorizeTaobao('st_01');
    return 1;
  }

  async waitInSecondRound(wait: string): Promise<number> {
    expect(await this.f.load()).assertTrue();
    if (wait === 'logout') {
      this.h.port.holdLogout = true;
      this.f.controller.authorize('taobao');
      this.f.port.ofOp('getUnionAuthUrl')[0].ok(webFirstContext('st_01'));
      await flush();
    } else {
      await this.f.authorizeTaobao('st_01');
      this.h.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
    }
    expect(this.binds().length).assertEqual(1);
    this.binds()[0].fail(30104, wait === 'logout' ? '{"reason":"credential_invalid"}' : '{}');
    await flush();
    this.f.port.ofOp('getUnionAuthUrl')[1].ok(wait === 'logout' ? webFirstContext('st_02') : sdkAuthContext('st_02'));
    await flush();
    return wait === 'logout' ? 0 : 1;
  }

  background(): void {
    if (this.how === 'app') {
      this.a.onAppBackground();
      this.f.controller.onBackground();
    } else {
      this.f.controller.pageVisible(false);
    }
  }

  foreground(): void {
    if (this.how === 'app') {
      this.a.onAppForeground();
      this.f.controller.onForeground();
    } else {
      this.f.controller.pageVisible(true);
    }
  }
}

/** 端口 logout 先同步回 completions 次 onComplete、再抛错；其余照 R1Port。 */
class ThrowingLogoutPort implements BaichuanSdkPort {
  private readonly inner: R1Port;
  completions: number = 1;
  /** 下一次 logout 抛错（否则照 inner）。 */
  throwing: boolean = true;
  /** logout 回 onComplete 之前要做的事。 */
  beforeComplete: () => void = (): void => {
  };
  readonly completes: (() => void)[] = [];

  constructor(inner: R1Port) {
    this.inner = inner;
  }

  init(onSuccess: () => void, onFailure: (code: number, msg: string) => void, onResolved: (started: boolean) => void,
    wanted: () => boolean): void {
    this.inner.init(onSuccess, onFailure, onResolved, wanted);
  }

  authorize(appKey: string, onSuccess: (accessToken: string, expireTime: string) => void,
    onFailure: (code: string, msg: string) => void): void {
    this.inner.authorize(appKey, onSuccess, onFailure);
  }

  logout(onComplete: () => void): void {
    if (!this.throwing) {
      this.inner.logout(onComplete);
      return;
    }
    this.inner.events.push('logout');
    this.completes.push(onComplete);
    this.beforeComplete();
    for (let i: number = 0; i < this.completions; i++) {
      onComplete();
    }
    throw new Error('fixture logout failure');
  }

  windowReady(): boolean {
    return this.inner.windowReady();
  }
}

/** R1Harness + 会抛错的 logout 端口。 */
class ThrowingLogoutCase {
  readonly h: R1Harness = new R1Harness();
  readonly port: ThrowingLogoutPort;
  readonly a: SdkBaichuanAdapter;
  accountThrows: boolean = false;

  constructor() {
    this.port = new ThrowingLogoutPort(this.h.port);
    const deps: SdkBaichuanDeps = new SdkBaichuanDeps(this.port, (): string | null => {
      if (this.accountThrows) {
        throw new Error('fixture account failure');
      }
      return this.h.account;
    });
    deps.diagnostics = (line: string): void => {
      this.h.diag.push(line);
    };
    deps.timers = this.h.timers;
    deps.clock = (): number => this.h.timers.now;
    this.a = new SdkBaichuanAdapter(deps);
    this.a.initialize();
    this.h.init(0).onSuccess();
  }

  /** 这一行诊断出现的次数。 */
  lines(line: string): number {
    return this.h.diag.filter((l: string) => l === line).length;
  }
}

class FlowBox {
  outcome: TaobaoAuthOutcome | null = null;
}

/** 流程层：百川结果、alive 由测试给。 */
class FlowCase {
  readonly port: HeldPort = new HeldPort();
  readonly sdk: HeldSdk = new HeldSdk();
  readonly box: FlowBox = new FlowBox();
  alive: boolean = true;

  async start(): Promise<void> {
    const owner: () => boolean = (): boolean => true;
    const flow: TaobaoAuthFlow = new TaobaoAuthFlow(this.port, new CountingWebCode(), this.sdk, (): string => 'k',
      (): (() => boolean) => owner, (): boolean => this.alive, (_p: string): string => 'unknown', (): boolean => true);
    flow.run('taobao', JSON.parse(sdkAuthContext('st_01')) as Record<string, Object>).then((o: TaobaoAuthOutcome) => {
      this.box.outcome = o;
    });
    await flush();
  }

  /** 第一轮拿到令牌、30104、刷新，第二轮已调到百川。 */
  async toSecondRound(): Promise<void> {
    await this.sdk.answer(new BaichuanAuthResult(BaichuanAuthResult.TOKEN, TOKEN, 7200));
    this.port.ofOp('bindUnion')[0].fail(30104);
    await flush();
    this.port.ofOp('getUnionAuthUrl')[0].ok(sdkAuthContext('st_02'));
    await flush();
    expect(this.sdk.calls).assertEqual(2);
  }
}

export default function sdkBaichuanAdapterR3Test() {
  describe('SdkBaichuanAdapterR3', () => {
    // ---------------------------------------------------------------- D10-3946 适配层
    it('p01_background_during_logout_is_not_permitted_and_never_opens', 0, async () => {
      for (const back of [true, false]) {
        const h: R1Harness = new R1Harness();
        h.port.holdLogout = true;
        const a: SdkBaichuanAdapter = await h.ready();
        const box: R1Box = await h.start(a);
        a.onAppBackground();
        if (back) {
          a.onAppForeground();
        }
        // 等待还没结束时不提前交回
        await h.advance(1000);
        expect(kindOf(box)).assertEqual('pending');
        h.port.heldLogouts[0]();
        await flush();
        expect(kindOf(box)).assertEqual(BaichuanAuthResult.NOT_PERMITTED);
        expect(box.result?.accessToken).assertEqual('');
        // 回到前台也不补拉起；用户在前台再点（放开了单飞）才拉起
        a.onAppForeground();
        await h.advance(BAICHUAN_LOGOUT_TIMEOUT_MILLIS + BAICHUAN_CANCEL_TIMEOUT_MILLIS);
        expect(h.port.count('authorize')).assertEqual(0);
        h.port.holdLogout = false;
        const again: R1Box = await h.start(a);
        expect(h.port.count('authorize')).assertEqual(1);
        expect(kindOf(again)).assertEqual('pending');
        expect(h.late.length).assertEqual(0);
      }
    });

    it('p02_background_during_the_interval_is_not_permitted_and_never_opens', 0, async () => {
      for (const back of [true, false]) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = await h.ready();
        await h.start(a);
        h.lastAuth().onFailure(SdkBaichuanAdapter.AUTH_USER_CANCEL, 'fixture');
        await flush();
        const box: R1Box = await h.start(a);
        expect(kindOf(box)).assertEqual('pending');
        expect(h.port.count('authorize')).assertEqual(1);
        a.onAppBackground();
        if (back) {
          a.onAppForeground();
        }
        await h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS);
        expect(kindOf(box)).assertEqual(BaichuanAuthResult.NOT_PERMITTED);
        a.onAppForeground();
        await h.advance(BAICHUAN_CANCEL_TIMEOUT_MILLIS);
        expect(h.port.count('authorize')).assertEqual(1);
        const again: R1Box = await h.start(a);
        expect(h.port.count('authorize')).assertEqual(2);
        expect(kindOf(again)).assertEqual('pending');
        expect(h.late.length).assertEqual(0);
      }
    });

    it('p03_page_left_and_local_reasons_come_before_the_permit', 0, async () => {
      for (const why of ['left', 'window', 'account']) {
        for (const wait of WAITS) {
          const h: R1Harness = new R1Harness();
          const a: SdkBaichuanAdapter = await h.ready();
          if (wait === 'interval') {
            await h.start(a);
            h.lastAuth().onFailure(SdkBaichuanAdapter.AUTH_USER_CANCEL, 'fixture');
            await flush();
          }
          h.port.holdLogout = wait === 'logout';
          const box: R1Box = await h.start(a);
          a.onAppBackground();
          if (why === 'left') {
            h.alive = false;
          } else if (why === 'window') {
            h.port.window = false;
          } else {
            h.account = OTHER_ACCOUNT;
          }
          await finishWait(h, wait);
          // 发起页已离开仍是 FAILED（流程层先判 ABANDONED，看不出差别）；本端原因仍是 NOT_LAUNCHED
          expect(kindOf(box)).assertEqual(why === 'left' ? BaichuanAuthResult.FAILED : BaichuanAuthResult.NOT_LAUNCHED);
        }
      }
    });

    // ---------------------------------------------------------------- D10-3946 流程层
    it('p04_flow_first_round_is_abandoned_second_round_is_interrupted_and_alive_comes_first', 0, async () => {
      for (const second of [false, true]) {
        for (const alive of [true, false]) {
          const c: FlowCase = new FlowCase();
          await c.start();
          if (second) {
            await c.toSecondRound();
          }
          c.alive = alive;
          await c.sdk.answer(new BaichuanAuthResult(BaichuanAuthResult.NOT_PERMITTED));
          expect(c.box.outcome?.kind).assertEqual(second && alive ? TaobaoAuthOutcome.INTERRUPTED : TaobaoAuthOutcome.ABANDONED);
          expect(c.box.outcome?.failedMethod === null).assertTrue();
          expect(c.box.outcome?.attemptData === null).assertTrue();
          expect(c.port.ofOp('bindUnion').length).assertEqual(second ? 1 : 0);
        }
      }
    });

    // ---------------------------------------------------------------- D10-3946 购买页
    it('p05_purchase_first_round_returns_the_sheet_to_tappable', 0, async () => {
      for (const how of HOWS) {
        for (const wait of WAITS) {
          for (const back of [true, false]) {
            const c: PurchaseCase = new PurchaseCase();
            c.how = how;
            const opened: number = await c.waitInFirstRound(wait);
            expect(c.f.controller.state.dialog?.busy).assertTrue();
            c.background();
            if (back) {
              c.foreground();
            }
            await finishWait(c.h, wait);
            expect(c.h.port.count('authorize')).assertEqual(opened);
            // AuthSheet 回到可点：不出二选一、不提示、不查询、不提交
            expect(c.f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_SHEET);
            expect(c.f.controller.state.dialog?.busy).assertFalse();
            expect(c.f.controller.state.toast === null).assertTrue();
            // 没有晚到候选：这时交来的令牌不接
            expect(c.f.controller.onLateSdkToken(new BaichuanAuthResult(BaichuanAuthResult.TOKEN, LATE, 3600))).assertFalse();
            if (!back) {
              c.foreground();
            }
            await flush();
            expect(c.f.port.ofOp('listUnionBindings').length).assertEqual(0);
            expect(c.f.binds().length).assertEqual(0);
            expect(c.f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_SHEET);
            // 用户在前台再点：仍走 sdk_token
            c.h.port.holdLogout = false;
            c.f.controller.authorize();
            await c.h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS);
            expect(c.h.port.count('authorize')).assertEqual(opened + 1);
            expect(c.web.calls).assertEqual(0);
          }
        }
      }
    });

    it('p06_purchase_second_round_hides_the_sheet_and_queries_in_foreground', 0, async () => {
      for (const how of HOWS) {
        for (const wait of WAITS) {
          for (const back of [true, false]) {
            for (const bound of [true, false]) {
              const c: PurchaseCase = new PurchaseCase();
              c.how = how;
              const opened: number = await c.waitInSecondRound(wait);
              const web: number = c.web.calls;
              expect(c.f.controller.state.dialog?.busy).assertTrue();
              c.background();
              if (back) {
                c.foreground();
              }
              await finishWait(c.h, wait);
              expect(c.h.port.count('authorize')).assertEqual(opened);
              // 弹层收起；在前台就立即查询，还在后台就等回前台
              expect(c.f.controller.state.dialog === null).assertTrue();
              expect(c.f.controller.state.toast === null).assertTrue();
              expect(c.f.port.ofOp('listUnionBindings').length).assertEqual(back ? 1 : 0);
              if (!back) {
                c.foreground();
                await flush();
              }
              const lists: HeldCall[] = c.f.port.ofOp('listUnionBindings');
              expect(lists.length).assertEqual(1);
              lists[0].ok(bound ? '{"items":[{"platform":"taobao","status":"active"}]}' : '{"items":[]}');
              await flush();
              expect(c.f.binds().length).assertEqual(1);
              if (bound) {
                // 服务端已授权：自动 open 一次
                expect(c.f.opens().length).assertEqual(2);
                continue;
              }
              // 没授权：二选一（不是授权失败），再点仍走 sdk_token
              expect(c.f.opens().length).assertEqual(1);
              expect(c.f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_DECLINED);
              expect(c.f.controller.state.dialog?.failed).assertFalse();
              expect(c.f.controller.onLateSdkToken(new BaichuanAuthResult(BaichuanAuthResult.TOKEN, LATE, 3600))).assertFalse();
              c.h.port.holdLogout = false;
              await retryAndAuthorize(c.f, 'st_03');
              await c.h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS);
              expect(c.h.port.count('authorize')).assertEqual(opened + 1);
              expect(c.web.calls).assertEqual(web);
            }
          }
        }
      }
    });

    // ---------------------------------------------------------------- D10-3946 授权管理页
    it('p07_manage_first_round_restores_the_button_without_toast_or_refresh', 0, async () => {
      for (const how of HOWS) {
        for (const wait of WAITS) {
          for (const back of [true, false]) {
            const c: ManageCase = new ManageCase();
            c.how = how;
            const opened: number = await c.waitInFirstRound(wait);
            expect(c.f.controller.state.busyPlatform).assertEqual('taobao');
            c.background();
            if (back) {
              c.foreground();
            }
            await finishWait(c.h, wait);
            expect(c.h.port.count('authorize')).assertEqual(opened);
            expect(c.f.controller.state.busyPlatform === null).assertTrue();
            if (!back) {
              c.foreground();
              await flush();
            }
            expect(c.f.controller.state.toast === null).assertTrue();
            expect(c.lists()).assertEqual(1);
            expect(c.binds().length).assertEqual(0);
            c.h.port.holdLogout = false;
            await c.f.authorizeTaobao('st_02');
            await c.h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS);
            expect(c.h.port.count('authorize')).assertEqual(opened + 1);
            expect(c.web.calls).assertEqual(0);
          }
        }
      }
    });

    it('p08_manage_second_round_restores_the_button_and_refreshes_in_foreground', 0, async () => {
      for (const how of HOWS) {
        for (const wait of WAITS) {
          for (const back of [true, false]) {
            const c: ManageCase = new ManageCase();
            c.how = how;
            const opened: number = await c.waitInSecondRound(wait);
            const web: number = c.web.calls;
            c.background();
            if (back) {
              c.foreground();
            }
            await finishWait(c.h, wait);
            expect(c.h.port.count('authorize')).assertEqual(opened);
            expect(c.f.controller.state.busyPlatform === null).assertTrue();
            expect(c.f.controller.state.toast === null).assertTrue();
            // 在前台立即刷新，还在后台等回前台
            expect(c.lists()).assertEqual(back ? 2 : 1);
            if (!back) {
              c.foreground();
              await flush();
            }
            expect(c.lists()).assertEqual(2);
            expect(c.binds().length).assertEqual(1);
            c.f.port.ofOp('listUnionBindings')[1].ok('{"items":[{"platform":"taobao","status":"unbound"}]}');
            await flush();
            expect(c.f.controller.state.toast === null).assertTrue();
            c.h.port.holdLogout = false;
            await c.f.authorizeTaobao('st_03');
            await c.h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS);
            expect(c.h.port.count('authorize')).assertEqual(opened + 1);
            expect(c.web.calls).assertEqual(web);
          }
        }
      }
    });

    // ---------------------------------------------------------------- D10-3952 发起页的许可
    it('v01_permit_revoked_while_waiting_is_not_permitted_and_never_opens', 0, async () => {
      for (const wait of WAITS) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = await h.ready();
        const opened: number = wait === 'interval' ? 1 : 0;
        if (wait === 'interval') {
          await h.start(a);
          h.lastAuth().onFailure(SdkBaichuanAdapter.AUTH_USER_CANCEL, 'fixture');
          await flush();
        }
        h.port.holdLogout = wait === 'logout';
        const box: R1Box = await h.start(a);
        // 应用没进后台：等待结束之前不提前交回，拉起那一刻才核
        h.permitted = false;
        await flush();
        expect(kindOf(box)).assertEqual('pending');
        await finishWait(h, wait);
        expect(kindOf(box)).assertEqual(BaichuanAuthResult.NOT_PERMITTED);
        expect(h.port.count('authorize')).assertEqual(opened);
        // 放开了单飞：新的一次（许可有效）照常拉起
        h.permitted = true;
        h.port.holdLogout = false;
        const again: R1Box = await h.start(a);
        await h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS);
        expect(kindOf(again)).assertEqual('pending');
        expect(h.port.count('authorize')).assertEqual(opened + 1);
        expect(h.late.length).assertEqual(0);
      }
      // 不用等待的也核
      const g: R1Harness = new R1Harness();
      const b: SdkBaichuanAdapter = await g.ready();
      g.permitted = false;
      expect(kindOf(await g.start(b))).assertEqual(BaichuanAuthResult.NOT_PERMITTED);
      // 不带晚到接收方的那个入口同样核
      const direct: R1Box = new R1Box();
      b.authorize(SDK_APP_KEY, (): boolean => true, (): boolean => false).then((r: BaichuanAuthResult) => {
        direct.result = r;
      });
      await flush();
      expect(kindOf(direct)).assertEqual(BaichuanAuthResult.NOT_PERMITTED);
      expect(g.port.count('authorize')).assertEqual(0);
    });

    it('v02_page_left_and_local_reasons_come_before_the_page_permit', 0, async () => {
      for (const why of ['left', 'window', 'account']) {
        const h: R1Harness = new R1Harness();
        const a: SdkBaichuanAdapter = await h.ready();
        h.port.holdLogout = true;
        const box: R1Box = await h.start(a);
        h.permitted = false;
        if (why === 'left') {
          h.alive = false;
        } else if (why === 'window') {
          h.port.window = false;
        } else {
          h.account = OTHER_ACCOUNT;
        }
        await finishWait(h, 'logout');
        expect(kindOf(box)).assertEqual(why === 'left' ? BaichuanAuthResult.FAILED : BaichuanAuthResult.NOT_LAUNCHED);
      }
    });

    it('v03_permit_revoked_after_opening_changes_nothing', 0, async () => {
      // 令牌照收
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      const box: R1Box = await h.start(a);
      expect(h.port.count('authorize')).assertEqual(1);
      h.permitted = false;
      h.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.TOKEN);
      // 进后台再回来静默 8 秒仍判取消，晚到令牌仍交；取消码、失败码照旧
      for (const how of ['silent', 'cancel', 'fail']) {
        const g: R1Harness = new R1Harness();
        const b: SdkBaichuanAdapter = await g.ready();
        const r: R1Box = await g.start(b);
        g.permitted = false;
        if (how === 'silent') {
          b.onAppBackground();
          b.onAppForeground();
          await g.advance(BAICHUAN_CANCEL_TIMEOUT_MILLIS);
        } else {
          g.lastAuth().onFailure(how === 'cancel' ? SdkBaichuanAdapter.AUTH_USER_CANCEL : 'AUTH_NETWORK_ERROR', 'fixture');
          await flush();
        }
        expect(kindOf(r)).assertEqual(how === 'fail' ? BaichuanAuthResult.FAILED : BaichuanAuthResult.CANCELLED);
        g.lastAuth().onSuccess(LATE, '3600');
        await flush();
        expect(g.late.length).assertEqual(how === 'silent' ? 1 : 0);
      }
    });

    it('v04_valid_permit_opens_exactly_once_on_both_pages', 0, async () => {
      for (const wait of WAITS) {
        for (const second of [false, true]) {
          const c: PurchaseCase = new PurchaseCase();
          const opened: number = second ? await c.waitInSecondRound(wait) : await c.waitInFirstRound(wait);
          expect(c.h.port.count('authorize')).assertEqual(opened);
          await finishWait(c.h, wait);
          await c.h.advance(BAICHUAN_LOGOUT_TIMEOUT_MILLIS);
          expect(c.h.port.count('authorize')).assertEqual(opened + 1);
          // 拉起之后页面被盖住：令牌照样提交
          const before: number = c.f.binds().length;
          c.how = 'cover';
          c.background();
          c.h.lastAuth().onSuccess(TOKEN, '7200');
          await flush();
          expect(c.f.binds().length).assertEqual(before + 1);
          const m: ManageCase = new ManageCase();
          const mOpened: number = second ? await m.waitInSecondRound(wait) : await m.waitInFirstRound(wait);
          expect(m.h.port.count('authorize')).assertEqual(mOpened);
          await finishWait(m.h, wait);
          await m.h.advance(BAICHUAN_LOGOUT_TIMEOUT_MILLIS);
          expect(m.h.port.count('authorize')).assertEqual(mOpened + 1);
          const mBefore: number = m.binds().length;
          m.how = 'cover';
          m.background();
          m.h.lastAuth().onSuccess(TOKEN, '7200');
          await flush();
          expect(m.binds().length).assertEqual(mBefore + 1);
        }
      }
    });

    // ---------------------------------------------------------------- 安卓 r3 R3-1：授权等到之后页面已离开
    it('a01_manage_left_before_the_token_never_binds', 0, async () => {
      // 百川照样交回令牌：流程层自己复核 alive
      const sdk: HeldSdk = new HeldSdk();
      const f: SdkManageFixture = new SdkManageFixture(sdk, new CountingWebCode());
      expect(await f.load()).assertTrue();
      await f.authorizeTaobao('st_01');
      expect(sdk.calls).assertEqual(1);
      f.controller.leave();
      await sdk.answer(new BaichuanAuthResult(BaichuanAuthResult.TOKEN, TOKEN, 7200));
      expect(f.port.ofOp('bindUnion').length).assertEqual(0);
      expect(f.controller.state.toast === null).assertTrue();
      // 真适配层：浮层开着时离开
      const c: ManageCase = new ManageCase();
      expect(await c.f.load()).assertTrue();
      await c.f.authorizeTaobao('st_01');
      expect(c.h.port.count('authorize')).assertEqual(1);
      c.f.controller.leave();
      c.h.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
      expect(c.binds().length).assertEqual(0);
      expect(c.f.controller.state.toast === null).assertTrue();
      // 对照：没离开就提交
      const d: ManageCase = new ManageCase();
      expect(await d.f.load()).assertTrue();
      await d.f.authorizeTaobao('st_01');
      d.h.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
      expect(d.binds().length).assertEqual(1);
    });

    it('a02_manage_left_before_a_local_reason_shows_no_failure', 0, async () => {
      for (const why of ['timeout', 'complete', 'reset']) {
        for (const left of [true, false]) {
          const c: ManageCase = new ManageCase();
          expect(await c.f.load()).assertTrue();
          c.h.port.holdLogout = true;
          await c.f.authorizeTaobao('st_01');
          if (left) {
            c.f.controller.leave();
          }
          if (why === 'timeout') {
            await c.h.advance(BAICHUAN_LOGOUT_TIMEOUT_MILLIS);
          } else if (why === 'complete') {
            // 没离开的对照：窗口没就绪才以本端原因结束
            c.h.port.window = left;
            c.h.port.heldLogouts[0]();
          } else {
            c.a.onSessionReset();
          }
          await flush();
          expect(c.h.port.count('authorize')).assertEqual(0);
          expect(c.f.controller.state.toast === null).assertEqual(left);
          if (!left) {
            expect(c.f.controller.state.toast?.key).assertEqual(AuthManageController.AUTH_FAILED_KEY);
          }
        }
      }
    });

    it('a03_purchase_left_before_the_token_never_binds', 0, async () => {
      const sdk: HeldSdk = new HeldSdk();
      const f: SdkPurchaseFixture = new SdkPurchaseFixture(sdk, new CountingWebCode());
      await f.buyAndAuthorize('st_01');
      expect(sdk.calls).assertEqual(1);
      f.controller.leave();
      await sdk.answer(new BaichuanAuthResult(BaichuanAuthResult.TOKEN, TOKEN, 7200));
      expect(f.binds().length).assertEqual(0);
      const c: PurchaseCase = new PurchaseCase();
      await c.f.buyAndAuthorize('st_01');
      expect(c.h.port.count('authorize')).assertEqual(1);
      c.f.controller.leave();
      c.h.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
      expect(c.f.binds().length).assertEqual(0);
      const d: PurchaseCase = new PurchaseCase();
      await d.f.buyAndAuthorize('st_01');
      d.h.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
      expect(d.f.binds().length).assertEqual(1);
      d.f.binds()[0].ok(ACTIVE_TAOBAO);
      await flush();
      expect(d.f.opens().length).assertEqual(2);
    });

    // ---------------------------------------------------------------- 端口 logout 先同步回 onComplete、再抛错
    it('l01_logout_throwing_after_completing_keeps_the_open_authorization', 0, async () => {
      for (const completions of [1, 2]) {
        const c: ThrowingLogoutCase = new ThrowingLogoutCase();
        c.port.completions = completions;
        const box: R1Box = await c.h.start(c.a);
        expect(c.h.port.events.join(',')).assertEqual('init,logout,authorize');
        expect(kindOf(box)).assertEqual('pending');
        expect(c.lines('auth logout threw after complete: ignored')).assertEqual(1);
        expect(c.lines('auth logout threw: not opening')).assertEqual(0);
        // 仍占着单飞；logout 的上限不再起作用；之后再来的 onComplete 不再拉起
        const second: R1Box = await c.h.start(c.a);
        expect(kindOf(second)).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
        c.port.completes[0]();
        await c.h.advance(BAICHUAN_LOGOUT_TIMEOUT_MILLIS * 2);
        expect(kindOf(box)).assertEqual('pending');
        expect(c.h.port.count('authorize')).assertEqual(1);
        // 令牌照收，只交回一次
        c.h.lastAuth().onSuccess(TOKEN, '7200');
        await flush();
        expect(kindOf(box)).assertEqual(BaichuanAuthResult.TOKEN);
        expect(box.result?.accessToken).assertEqual(TOKEN);
        c.h.lastAuth().onFailure('AUTH_NETWORK_ERROR', 'fixture');
        await flush();
        expect(kindOf(box)).assertEqual(BaichuanAuthResult.TOKEN);
        expect(c.h.diagClean()).assertTrue();
        // 账号标记照记：同一账号再授权不 logout
        await c.h.start(c.a);
        expect(c.h.port.count('logout')).assertEqual(1);
        expect(c.h.port.count('authorize')).assertEqual(2);
      }
    });

    it('l02_logout_throwing_after_completing_keeps_the_interval_wait', 0, async () => {
      const c: ThrowingLogoutCase = new ThrowingLogoutCase();
      c.port.throwing = false;
      await c.h.start(c.a);
      c.h.lastAuth().onFailure(SdkBaichuanAdapter.AUTH_USER_CANCEL, 'fixture');
      await flush();
      c.port.throwing = true;
      c.port.completions = 2;
      const box: R1Box = await c.h.start(c.a);
      expect(kindOf(box)).assertEqual('pending');
      expect(c.h.port.count('authorize')).assertEqual(1);
      await c.h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS * 3);
      expect(c.h.port.count('authorize')).assertEqual(2);
      c.h.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.TOKEN);
    });

    it('l03_other_logout_throws_are_settled_as_before', 0, async () => {
      // 没完成就抛、之后才回来；完成了但没能往下走（复核时出错）；超时之后才抛；完成时已在后台
      for (const why of ['early', 'stuck', 'timeout', 'background']) {
        const c: ThrowingLogoutCase = new ThrowingLogoutCase();
        c.port.completions = why === 'early' || why === 'timeout' ? 0 : 1;
        if (why === 'stuck') {
          c.port.beforeComplete = (): void => {
            c.accountThrows = true;
          };
        } else if (why === 'timeout') {
          c.port.beforeComplete = (): void => c.h.timers.advance(BAICHUAN_LOGOUT_TIMEOUT_MILLIS);
        } else if (why === 'background') {
          c.a.onAppBackground();
        }
        const box: R1Box = await c.h.start(c.a);
        const want: string = why === 'background' ? BaichuanAuthResult.NOT_PERMITTED : BaichuanAuthResult.NOT_LAUNCHED;
        expect(kindOf(box)).assertEqual(want);
        c.accountThrows = false;
        c.port.completes[0]();
        await c.h.advance(BAICHUAN_LOGOUT_TIMEOUT_MILLIS);
        expect(kindOf(box)).assertEqual(want);
        expect(c.h.port.count('authorize')).assertEqual(0);
        expect(c.lines('auth logout threw after complete: ignored')).assertEqual(0);
        // 放开了单飞：再点能拉起
        c.a.onAppForeground();
        c.port.throwing = false;
        const again: R1Box = await c.h.start(c.a);
        expect(kindOf(again)).assertEqual('pending');
        expect(c.h.port.count('authorize')).assertEqual(1);
      }
    });

    it('l04_session_end_logout_throwing_after_completing_does_not_leak', 0, async () => {
      for (const how of ['reset', 'withdraw']) {
        const c: ThrowingLogoutCase = new ThrowingLogoutCase();
        c.port.throwing = false;
        const box: R1Box = await c.h.start(c.a);
        c.port.throwing = true;
        c.port.completions = 2;
        if (how === 'reset') {
          c.a.onSessionReset();
        } else {
          c.a.onConsentWithdrawn();
        }
        await flush();
        expect(kindOf(box)).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
        expect(c.h.port.count('logout')).assertEqual(2);
        expect(c.h.port.count('authorize')).assertEqual(1);
        // 标记已清：下次授权照样先 logout；撤回之后不再用
        c.port.throwing = false;
        await c.h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS);
        await c.h.start(c.a);
        expect(c.h.port.count('logout')).assertEqual(how === 'reset' ? 3 : 2);
        expect(c.h.port.count('authorize')).assertEqual(how === 'reset' ? 2 : 1);
      }
    });

    // ---------------------------------------------------------------- 评审 r3 R3-3 / R3-4
    it('w01_switching_back_after_another_account_was_opened_logs_out_again', 0, async () => {
      const h: R1Harness = new R1Harness();
      const a: SdkBaichuanAdapter = await h.ready();
      const first: string | null = h.account;
      // A 授权成功
      const box: R1Box = await h.start(a);
      h.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
      expect(kindOf(box)).assertEqual(BaichuanAuthResult.TOKEN);
      expect(h.port.count('logout')).assertEqual(1);
      // 不经会话结束换成 B：先 logout、拉起，在浮层里取消
      h.account = OTHER_ACCOUNT;
      const other: R1Box = await h.start(a);
      expect(h.port.count('logout')).assertEqual(2);
      await h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS);
      expect(h.port.count('authorize')).assertEqual(2);
      h.lastAuth().onFailure(SdkBaichuanAdapter.AUTH_USER_CANCEL, 'fixture');
      await flush();
      expect(kindOf(other)).assertEqual(BaichuanAuthResult.CANCELLED);
      // 换回 A：浮层里可能是 B 的淘宝登录态，再 logout 一次才拉起
      h.account = first;
      await h.advance(BAICHUAN_AUTHORIZE_INTERVAL_MILLIS);
      h.port.events.length = 0;
      await h.start(a);
      expect(h.port.events.join(',')).assertEqual('logout,authorize');
    });

    it('w02_a_late_complete_of_an_earlier_logout_does_not_consume_the_next_one', 0, async () => {
      const h: R1Harness = new R1Harness();
      h.port.holdLogout = true;
      const a: SdkBaichuanAdapter = await h.ready();
      const first: R1Box = await h.start(a);
      await h.advance(BAICHUAN_LOGOUT_TIMEOUT_MILLIS);
      expect(kindOf(first)).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
      // 再点：第二次 logout 已发出，先到第一次的晚到回调
      const second: R1Box = await h.start(a);
      expect(h.port.heldLogouts.length).assertEqual(2);
      h.port.heldLogouts[0]();
      await flush();
      expect(h.port.count('authorize')).assertEqual(0);
      expect(kindOf(second)).assertEqual('pending');
      // 第二次自己的回来才拉起，恰一次
      h.port.heldLogouts[1]();
      await flush();
      expect(h.port.count('authorize')).assertEqual(1);
      h.port.heldLogouts[0]();
      h.port.heldLogouts[1]();
      await h.advance(BAICHUAN_LOGOUT_TIMEOUT_MILLIS * 2);
      expect(h.port.count('authorize')).assertEqual(1);
      h.lastAuth().onSuccess(TOKEN, '7200');
      await flush();
      expect(kindOf(second)).assertEqual(BaichuanAuthResult.TOKEN);
      expect(kindOf(first)).assertEqual(BaichuanAuthResult.NOT_LAUNCHED);
    });
  });
}
