// HM-17（TB-APP-AUTH-HM）：SDK 判了取消（超时兜底，D10-3742 Q1）之后晚到的 sdk_token 令牌，在两个控制器上的去向。
// 照安卓同单口径（D10-3738 Q1 乙、D10-3745），鸿蒙各写用例钉住。共用前置：点购买 → 30101 → AuthSheet →【去授权】→ SDK 判取消
// → 二选一（关闭授权：【重试】【仍去购买（无返利）】）。
// - l01：二选一还显示、用户还没点任何一项：接手，用判取消那次授权上下文的 state 提交 bindings，二选一收起；
// - l02：用户已点【仍去购买（无返利）】之后到的：丢弃；
// - l03：用户已点【重试】之后到的：丢弃，重试是新一次授权（重新调 SDK，提交新令牌和新 state）；
// - l04（D10-3745 ①）：晚到令牌绑定成功后不自动再发 open，只提示 auth.taobao.completed_tap_again，用户再点一次购买；
// - l05（D10-3745 ②）：提交期间复用「确认中」——鸿蒙没有 auth.confirming 键，等价的现有状态是 AuthSheet busy（按钮 loading）；
//   bindings 失败走现有失败分支（50001：授权结果查不到 + trace6，【重试】重新查授权状态）；
// - l06（D10-3745 ③）：返回键 / 遮罩关掉二选一之后到的：丢弃，也不存；
// - l07（D10-3742 Q1）：页面已离开之后到的：丢弃；
// - l08（D10-3772 (c)）：晚到令牌的 bindings 失败（l05 那条现有失败分支）后，用户点【重试】、查到已授权：和 l04 同口径——
//   提示 auth.taobao.completed_tap_again，不自动再发 open，弹层收起；
// - l09（对照）：同一条路径，【重试】没有查到已授权：照现有路径按授权失败给二选一，不出这个提示；
// - l10（对照）：不是晚到令牌的普通 sdk_token 绑定失败，【重试】查到已授权：照现有路径以新键自动 open 一次，不出这个提示；
// - l11（D10-3831）：l08 那次【重试】的查询本身又失败（授权结果查不到），用户再点【重试】、这次查到已授权：同一弹层口径一致——
//   仍提示 auth.taobao.completed_tap_again，不自动再发 open，弹层收起；
// - m01（D10-3745 ④）：授权管理页判取消后晚到的：直接丢弃，不提交、不刷新、不提示，用户再点一次【去授权】。
// 适配层那一侧（判取消、lateToken 返回 true 交出一次 / 返回 false 丢弃）见 SdkBaichuanAdapter.test 的 c05 / c06。
import { describe, it, expect } from '@ohos/hypium';
import { BaichuanAuthResult, PurchaseDialog, PurchaseDialogKind, PurchasePhase } from '../../Index';
import { flush } from './NetworkTestRig';
import { HeldCall } from './OpenPurchaseIntegration.test';
import {
  ACTIVE_TAOBAO, COMPLETED_TAP_AGAIN_KEY, CountingWebCode, FakeSdkBaichuan, LATE_TOKEN, NEW_TOKEN, SdkManageFixture,
  SdkPurchaseFixture, sdkAuthContext
} from './TbAuthSdkRig';

function lateToken(): BaichuanAuthResult {
  return new BaichuanAuthResult(BaichuanAuthResult.TOKEN, LATE_TOKEN, 7200);
}

function sdkBody(state: string, token: string, expiresIn: number): string {
  return '{"state":"' + state + '","auth_method":"sdk_token","access_token":"' + token + '","expires_in":' + expiresIn + '}';
}

function bodyOf(call: HeldCall | undefined): string {
  return call === undefined ? '' : call.request.body ?? '';
}

/** listUnionBindings 的回答：淘宝为给定状态。 */
function taobaoList(status: string): string {
  return '{"items":[{"platform":"taobao","status":"' + status + '"}]}';
}

/** 购买页：晚到令牌接手后 bindings 失败（50001，现有失败分支），停在「授权结果查不到」等用户点【重试】。 */
async function lateBindFailed(): Promise<SdkPurchaseFixture> {
  const f: SdkPurchaseFixture = await cancelledToChoice();
  expect(f.controller.onLateSdkToken(lateToken())).assertTrue();
  await flush();
  expect(f.binds().length).assertEqual(1);
  f.binds()[0].fail(50001);
  await flush();
  // 前置照现有代码成立（d97c1a9 上也绿）：现有失败分支，还没有任何提示，没有再发 open
  expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_CHECK_FAILED);
  expect(f.controller.state.dialog?.afterBind).assertTrue();
  expect(f.controller.state.toast === null).assertTrue();
  expect(f.opens().length).assertEqual(1);
  return f;
}

/** 购买页：SDK 判取消，换成二选一。 */
async function cancelledToChoice(): Promise<SdkPurchaseFixture> {
  const f: SdkPurchaseFixture = new SdkPurchaseFixture(new FakeSdkBaichuan(), new CountingWebCode());
  await f.buyAndAuthorize('st_01');
  // 前置本身照现有代码成立（骨架上也绿）：先走 sdk_token，判取消给二选一，不发 bindings
  expect(f.baichuan.calls).assertEqual(1);
  expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_DECLINED);
  expect(f.controller.state.dialog?.failed).assertFalse();
  expect(f.binds().length).assertEqual(0);
  return f;
}

export default function authSdkLateTokenTest() {
  describe('AuthSdkLateToken', () => {
    it('l01_late_token_while_choice_untouched_is_submitted_with_that_state_and_choice_closes', 0, async () => {
      const f: SdkPurchaseFixture = await cancelledToChoice();
      expect(f.controller.onLateSdkToken(lateToken())).assertTrue();
      await flush();
      expect(f.binds().length).assertEqual(1);
      expect(bodyOf(f.binds()[0])).assertEqual(sdkBody('st_01', LATE_TOKEN, 7200));
      expect(f.controller.state.dialog?.kind === PurchaseDialogKind.AUTH_DECLINED).assertFalse();
      f.binds()[0].ok(ACTIVE_TAOBAO);
      await flush();
      expect(f.controller.state.dialog === null).assertTrue();
      expect(f.baichuan.calls).assertEqual(1);
    });

    it('l02_late_token_after_buy_without_rebate_is_dropped', 0, async () => {
      const f: SdkPurchaseFixture = await cancelledToChoice();
      f.controller.buyWithoutRebate();
      await flush();
      expect(f.opens().length).assertEqual(2);
      expect(bodyOf(f.opens()[1]).indexOf('"no_rebate":true') >= 0).assertTrue();
      expect(f.controller.onLateSdkToken(lateToken())).assertFalse();
      await flush();
      expect(f.binds().length).assertEqual(0);
      // 无返利那次 open 照常在途，不受晚到令牌影响
      expect(f.controller.state.phase).assertEqual(PurchasePhase.LOADING);
      expect(f.controller.state.dialog === null).assertTrue();
      expect(f.port.calls.length).assertEqual(2);
    });

    it('l03_late_token_after_retry_is_dropped_and_retry_is_a_new_authorization', 0, async () => {
      const f: SdkPurchaseFixture = await cancelledToChoice();
      f.controller.retryPurchase();
      await flush();
      expect(f.opens().length).assertEqual(2);
      f.opens()[1].fail(30101, sdkAuthContext('st_02'));
      await flush();
      expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_SHEET);
      expect(f.controller.onLateSdkToken(lateToken())).assertFalse();
      await flush();
      expect(f.binds().length).assertEqual(0);
      // AuthSheet 不受影响，仍可点
      expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_SHEET);
      expect(f.controller.state.dialog?.busy).assertFalse();
      // 新的一次授权：重新调 SDK，提交的是新令牌和新 state，旧令牌没有被存下来用
      f.baichuan.next = new BaichuanAuthResult(BaichuanAuthResult.TOKEN, NEW_TOKEN, 3600);
      f.controller.authorize();
      await flush();
      expect(f.baichuan.calls).assertEqual(2);
      expect(f.binds().length).assertEqual(1);
      expect(bodyOf(f.binds()[0])).assertEqual(sdkBody('st_02', NEW_TOKEN, 3600));
    });

    it('l04_bound_late_token_only_asks_to_tap_buy_again_and_opens_nothing', 0, async () => {
      const f: SdkPurchaseFixture = await cancelledToChoice();
      expect(f.controller.onLateSdkToken(lateToken())).assertTrue();
      await flush();
      expect(f.binds().length).assertEqual(1);
      f.binds()[0].ok(ACTIVE_TAOBAO);
      await flush();
      await flush();
      // 不自动再发 open，只提示授权完成、请再点一次购买（已有键，不新增）
      expect(f.opens().length).assertEqual(1);
      expect(f.controller.state.toast?.key).assertEqual(COMPLETED_TAP_AGAIN_KEY);
      expect(f.controller.state.dialog === null).assertTrue();
      expect(f.baichuan.calls).assertEqual(1);
      // 用户再点一次购买：才发一次普通的 open（不是无返利）
      f.controller.buy(f.env.card, null);
      await flush();
      expect(f.opens().length).assertEqual(2);
      expect(bodyOf(f.opens()[1]).indexOf('no_rebate') < 0).assertTrue();
    });

    it('l05_late_token_submits_under_busy_sheet_and_bind_failure_takes_existing_branch', 0, async () => {
      const f: SdkPurchaseFixture = await cancelledToChoice();
      expect(f.controller.onLateSdkToken(lateToken())).assertTrue();
      await flush();
      expect(f.binds().length).assertEqual(1);
      // 提交期间：AuthSheet 确认中（busy：按钮 loading、不可关闭、不可再点）
      const during: PurchaseDialog | null = f.controller.state.dialog;
      expect(during?.kind).assertEqual(PurchaseDialogKind.AUTH_SHEET);
      expect(during?.busy).assertTrue();
      f.controller.dismissDialog();
      expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_SHEET);
      f.binds()[0].fail(50001);
      await flush();
      // bindings 5xxxx：现有失败分支（授权结果查不到，带 trace6，不当成没授权）
      const failed: PurchaseDialog | null = f.controller.state.dialog;
      expect(failed?.kind).assertEqual(PurchaseDialogKind.AUTH_CHECK_FAILED);
      expect(failed?.textKey).assertEqual('error.50001');
      expect(failed?.traceId).assertEqual('trace-000000abcdef');
      expect(failed?.afterBind).assertTrue();
      expect(f.opens().length).assertEqual(1);
      // 【重试】照现有分支重新查授权状态，不再调 SDK
      f.controller.recheckAuth();
      await flush();
      expect(f.port.ofOp('listUnionBindings').length).assertEqual(1);
      expect(f.baichuan.calls).assertEqual(1);
    });

    it('l06_late_token_after_choice_dismissed_is_dropped_and_not_kept', 0, async () => {
      const f: SdkPurchaseFixture = await cancelledToChoice();
      f.controller.dismissDialog();
      await flush();
      expect(f.controller.state.dialog === null).assertTrue();
      expect(f.controller.onLateSdkToken(lateToken())).assertFalse();
      await flush();
      expect(f.binds().length).assertEqual(0);
      expect(f.controller.state.dialog === null).assertTrue();
      expect(f.port.calls.length).assertEqual(1);
      // 不存：再点购买 → 30101 → AuthSheet，没点【去授权】之前不提交；点了重新调 SDK，提交新令牌和新 state
      f.controller.buy(f.env.card, null);
      await flush();
      expect(f.opens().length).assertEqual(2);
      f.opens()[1].fail(30101, sdkAuthContext('st_02'));
      await flush();
      expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_SHEET);
      expect(f.binds().length).assertEqual(0);
      f.baichuan.next = new BaichuanAuthResult(BaichuanAuthResult.TOKEN, NEW_TOKEN, 3600);
      f.controller.authorize();
      await flush();
      expect(f.baichuan.calls).assertEqual(2);
      expect(f.binds().length).assertEqual(1);
      expect(bodyOf(f.binds()[0])).assertEqual(sdkBody('st_02', NEW_TOKEN, 3600));
    });

    it('l07_late_token_after_page_left_is_dropped', 0, async () => {
      const f: SdkPurchaseFixture = await cancelledToChoice();
      f.controller.leave();
      expect(f.controller.onLateSdkToken(lateToken())).assertFalse();
      await flush();
      expect(f.binds().length).assertEqual(0);
    });

    it('l08_retry_after_late_bind_failure_finding_authorized_asks_to_tap_buy_again_and_opens_nothing', 0, async () => {
      const f: SdkPurchaseFixture = await lateBindFailed();
      // 【重试】照现有分支重新查授权状态，不再调 SDK、不再提交 bindings
      f.controller.recheckAuth();
      await flush();
      const lists: HeldCall[] = f.port.ofOp('listUnionBindings');
      expect(lists.length).assertEqual(1);
      lists[0].ok(taobaoList('active'));
      await flush();
      await flush();
      // D10-3772 (c)：和 l04 同口径——只提示授权完成、请再点一次购买（已有键，不新增），不自动再发 open，弹层收起
      expect(f.controller.state.toast?.key).assertEqual(COMPLETED_TAP_AGAIN_KEY);
      expect(f.opens().length).assertEqual(1);
      expect(f.controller.state.dialog === null).assertTrue();
      expect(f.baichuan.calls).assertEqual(1);
      expect(f.binds().length).assertEqual(1);
      // 用户再点一次购买：才发一次普通的 open（不是无返利）
      f.controller.buy(f.env.card, null);
      await flush();
      expect(f.opens().length).assertEqual(2);
      expect(bodyOf(f.opens()[1]).indexOf('no_rebate') < 0).assertTrue();
    });

    it('l09_retry_after_late_bind_failure_not_finding_authorized_keeps_existing_path_without_tap_again', 0, async () => {
      const f: SdkPurchaseFixture = await lateBindFailed();
      f.controller.recheckAuth();
      await flush();
      const lists: HeldCall[] = f.port.ofOp('listUnionBindings');
      expect(lists.length).assertEqual(1);
      lists[0].ok(taobaoList('unbound'));
      await flush();
      await flush();
      // 现有路径：绑定之后查得没授权按授权失败，给二选一（failed）；不出「已完成请再点」提示，不发 open
      expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_DECLINED);
      expect(f.controller.state.dialog?.failed).assertTrue();
      expect(f.controller.state.toast === null).assertTrue();
      expect(f.opens().length).assertEqual(1);
      expect(f.baichuan.calls).assertEqual(1);
    });

    it('l10_retry_after_ordinary_sdk_bind_failure_finding_authorized_still_auto_opens_without_tap_again', 0, async () => {
      const f: SdkPurchaseFixture = new SdkPurchaseFixture(new FakeSdkBaichuan(), new CountingWebCode());
      f.baichuan.next = new BaichuanAuthResult(BaichuanAuthResult.TOKEN, NEW_TOKEN, 3600);
      await f.buyAndAuthorize('st_01');
      // 不是晚到令牌：SDK 当场给了令牌，照常提交 bindings
      expect(f.baichuan.calls).assertEqual(1);
      expect(f.binds().length).assertEqual(1);
      expect(bodyOf(f.binds()[0])).assertEqual(sdkBody('st_01', NEW_TOKEN, 3600));
      f.binds()[0].fail(50001);
      await flush();
      expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_CHECK_FAILED);
      f.controller.recheckAuth();
      await flush();
      f.port.ofOp('listUnionBindings')[0].ok(taobaoList('active'));
      await flush();
      await flush();
      // 现有路径：待办还在，以新键自动 open 一次；不出「已完成请再点」提示
      expect(f.opens().length).assertEqual(2);
      expect(f.opens()[1].request.idempotencyKey === f.opens()[0].request.idempotencyKey).assertFalse();
      expect(f.controller.state.toast === null).assertTrue();
    });

    it('l11_second_retry_after_late_retry_query_failure_finding_authorized_still_asks_to_tap_buy_again', 0, async () => {
      const f: SdkPurchaseFixture = await lateBindFailed();
      // 第一次【重试】：查询本身又失败（50001），照现有分支再给「授权结果查不到」，不提示、不发 open
      f.controller.recheckAuth();
      await flush();
      expect(f.port.ofOp('listUnionBindings').length).assertEqual(1);
      f.port.ofOp('listUnionBindings')[0].fail(50001);
      await flush();
      expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_CHECK_FAILED);
      expect(f.controller.state.toast === null).assertTrue();
      expect(f.opens().length).assertEqual(1);
      // 再点【重试】：这次查到已授权
      f.controller.recheckAuth();
      await flush();
      const lists: HeldCall[] = f.port.ofOp('listUnionBindings');
      expect(lists.length).assertEqual(2);
      lists[1].ok(taobaoList('active'));
      await flush();
      await flush();
      // D10-3831：和 l08 同口径——只提示授权完成、请再点一次购买，不自动再发 open，弹层收起
      expect(f.controller.state.toast?.key).assertEqual(COMPLETED_TAP_AGAIN_KEY);
      expect(f.opens().length).assertEqual(1);
      expect(f.controller.state.dialog === null).assertTrue();
      expect(f.baichuan.calls).assertEqual(1);
      expect(f.binds().length).assertEqual(1);
    });

    it('m01_auth_manage_drops_a_late_token_after_cancel_and_user_taps_again', 0, async () => {
      const f: SdkManageFixture = new SdkManageFixture(new FakeSdkBaichuan(), new CountingWebCode());
      expect(await f.load()).assertTrue();
      await f.authorizeTaobao('st_01');
      // 前置照现有代码成立：走了 sdk_token、判取消、按钮复原
      expect(f.baichuan.calls).assertEqual(1);
      expect(f.controller.state.busyPlatform === null).assertTrue();
      expect(f.controller.onLateSdkToken(lateToken())).assertFalse();
      await flush();
      expect(f.port.ofOp('bindUnion').length).assertEqual(0);
      // 不刷新本页、不提示
      expect(f.port.ofOp('listUnionBindings').length).assertEqual(1);
      expect(f.controller.state.toast === null).assertTrue();
      // 用户再点一次【去授权】：重新取授权上下文、重新调 SDK
      f.baichuan.next = new BaichuanAuthResult(BaichuanAuthResult.TOKEN, NEW_TOKEN, 3600);
      await f.authorizeTaobao('st_02');
      expect(f.baichuan.calls).assertEqual(2);
      const binds: HeldCall[] = f.port.ofOp('bindUnion');
      expect(binds.length).assertEqual(1);
      expect(bodyOf(binds[0])).assertEqual(sdkBody('st_02', NEW_TOKEN, 3600));
    });
  });
}
