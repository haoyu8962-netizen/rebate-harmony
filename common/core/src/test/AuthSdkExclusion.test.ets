// HM-17（TB-APP-AUTH-HM）plan §4.4 / §7.1：两个控制器的「本会话 sdk_token 失败过」（对齐 D10-3717 Q4）。
// 「本会话」= 发起页的控制器实例：上一次结局是 FAILED 且方式是 sdk_token 就置位，之后这个实例每次 pick / run 都把 sdk_token 当 excluded；
// 新实例不排除；用户取消不置位。结局到页面的映射不改（CANCELLED → auth_declined，FAILED → auth_failed，BR-ID-18）。
// x02 / x03 / x05 / x06 在骨架上就绿（守住「不能做成全局排除、取消不算」），x01 / x04 由断言变红。
import { describe, it, expect } from '@ohos/hypium';
import { AuthManageController, BaichuanAuthResult, PurchaseDialogKind } from '../../Index';
import { flush } from './NetworkTestRig';
import { HeldCall } from './OpenPurchaseIntegration.test';
import { CountingWebCode, FakeSdkBaichuan, SdkManageFixture, SdkPurchaseFixture, sdkAuthContext } from './TbAuthSdkRig';

function failingSdk(): FakeSdkBaichuan {
  const b: FakeSdkBaichuan = new FakeSdkBaichuan();
  b.next = new BaichuanAuthResult(BaichuanAuthResult.FAILED);
  return b;
}

function cancellingSdk(): FakeSdkBaichuan {
  const b: FakeSdkBaichuan = new FakeSdkBaichuan();
  b.next = new BaichuanAuthResult(BaichuanAuthResult.CANCELLED);
  return b;
}

function bodyOf(call: HeldCall | undefined): string {
  return call === undefined ? '' : call.request.body ?? '';
}

/** 二选一里点【重试】→ 新的 open → 30101 → AuthSheet →【去授权】。 */
async function retryAndAuthorize(f: SdkPurchaseFixture, state: string): Promise<void> {
  f.controller.retryPurchase();
  await flush();
  const opens: HeldCall[] = f.opens();
  opens[opens.length - 1].fail(30101, sdkAuthContext(state));
  await flush();
  expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_SHEET);
  f.controller.authorize();
  await flush();
}

export default function authSdkExclusionTest() {
  describe('AuthSdkExclusion', () => {
    it('x01_purchase_retry_after_sdk_failure_excludes_sdk_token_on_the_same_controller', 0, async () => {
      const web: CountingWebCode = new CountingWebCode();
      const f: SdkPurchaseFixture = new SdkPurchaseFixture(failingSdk(), web);
      await f.buyAndAuthorize('st_01');
      expect(f.baichuan.calls).assertEqual(1);
      // FAILED → 授权失败的二选一（映射不改）
      expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_DECLINED);
      expect(f.controller.state.dialog?.failed).assertTrue();
      await retryAndAuthorize(f, 'st_02');
      expect(f.baichuan.calls).assertEqual(1);
      expect(web.calls).assertEqual(1);
      expect(f.binds().length).assertEqual(1);
      expect(bodyOf(f.binds()[0])).assertEqual('{"state":"st_02","auth_method":"web_code","code":"fake-code"}');
    });

    it('x02_purchase_new_controller_instance_does_not_exclude', 0, async () => {
      const sdk: FakeSdkBaichuan = failingSdk();
      const web: CountingWebCode = new CountingWebCode();
      const first: SdkPurchaseFixture = new SdkPurchaseFixture(sdk, web);
      await first.buyAndAuthorize('st_01');
      expect(sdk.calls).assertEqual(1);
      // 换一个发起页（新的控制器实例）即新会话
      const second: SdkPurchaseFixture = new SdkPurchaseFixture(sdk, web);
      await second.buyAndAuthorize('st_02');
      expect(sdk.calls).assertEqual(2);
      expect(web.calls).assertEqual(0);
    });

    it('x03_purchase_cancel_does_not_exclude', 0, async () => {
      const web: CountingWebCode = new CountingWebCode();
      const f: SdkPurchaseFixture = new SdkPurchaseFixture(cancellingSdk(), web);
      await f.buyAndAuthorize('st_01');
      expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_DECLINED);
      expect(f.controller.state.dialog?.failed).assertFalse();
      await retryAndAuthorize(f, 'st_02');
      expect(f.baichuan.calls).assertEqual(2);
      expect(web.calls).assertEqual(0);
    });

    it('x04_auth_manage_tap_again_after_sdk_failure_excludes_sdk_token_on_the_same_controller', 0, async () => {
      const web: CountingWebCode = new CountingWebCode();
      const f: SdkManageFixture = new SdkManageFixture(failingSdk(), web);
      expect(await f.load()).assertTrue();
      await f.authorizeTaobao('st_01');
      expect(f.baichuan.calls).assertEqual(1);
      expect(f.controller.state.toast?.key).assertEqual(AuthManageController.AUTH_FAILED_KEY);
      expect(f.controller.state.busyPlatform === null).assertTrue();
      await f.authorizeTaobao('st_02');
      expect(f.baichuan.calls).assertEqual(1);
      expect(web.calls).assertEqual(1);
      const binds: HeldCall[] = f.port.ofOp('bindUnion');
      expect(binds.length).assertEqual(1);
      expect(bodyOf(binds[0])).assertEqual('{"state":"st_02","auth_method":"web_code","code":"fake-code"}');
    });

    it('x05_auth_manage_new_controller_instance_does_not_exclude', 0, async () => {
      const sdk: FakeSdkBaichuan = failingSdk();
      const web: CountingWebCode = new CountingWebCode();
      const first: SdkManageFixture = new SdkManageFixture(sdk, web);
      expect(await first.load()).assertTrue();
      await first.authorizeTaobao('st_01');
      expect(sdk.calls).assertEqual(1);
      const second: SdkManageFixture = new SdkManageFixture(sdk, web);
      expect(await second.load()).assertTrue();
      await second.authorizeTaobao('st_02');
      expect(sdk.calls).assertEqual(2);
      expect(web.calls).assertEqual(0);
    });

    it('x06_auth_manage_cancel_does_not_exclude', 0, async () => {
      const web: CountingWebCode = new CountingWebCode();
      const f: SdkManageFixture = new SdkManageFixture(cancellingSdk(), web);
      expect(await f.load()).assertTrue();
      await f.authorizeTaobao('st_01');
      expect(f.controller.state.busyPlatform === null).assertTrue();
      await f.authorizeTaobao('st_02');
      expect(f.baichuan.calls).assertEqual(2);
      expect(web.calls).assertEqual(0);
    });
  });
}
