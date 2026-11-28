// HM-17（TB-APP-AUTH-HM）plan §4.3 / §7.1：TaobaoAuthFlow 看服务端下发的 sdk_app_key（D10-3711、D10-3717 Q11），以及 run 的 excluded
// 和 FAILED 时记下的方式（D10-3717 Q4 的前置）。
// - 有 sdk_app_key（非空字符串）才算 sdk_token 能执行，key 原样交给 BaichuanAdapter.authorize；
// - 没有、为空、不是字符串：退到下发列表里下一种本端能执行的方式；没有下一种就是不能执行（FAILED，不调 SDK）；
// - 30104 恢复后用刷新回来的 data 里的 key（新 state 新 key）；刷新回来没有 key 就退到下一种；
// - run 的 excluded 并入失效方式；TaobaoAuthOutcome.failedMethod 记下 FAILED 时用的方式，取消、绑定成功不记。
// 不连任何地址：沿用 OpenPurchaseIntegration 的假端口（按请求挂起）。令牌、appKey 都是 fixture 假值。
import { describe, it, expect } from '@ohos/hypium';
import {
  AuthStepResult, BaichuanAuthResult, TaobaoAuthFlow, TaobaoAuthOutcome, WebCodeAuthorizer
} from '../../Index';
import { flush } from './NetworkTestRig';
import { HeldCall, HeldPort } from './OpenPurchaseIntegration.test';
import { ACTIVE_TAOBAO, AUTH_URL, CountingWebCode, FakeSdkBaichuan, SDK_APP_KEY, sdkAuthContext } from './TbAuthSdkRig';

const SDK_TOKEN: string = 'fixture-sdk-token';
const SDK_APP_KEY_2: string = 'fixture-sdk-app-key-2';

/** 拿不到授权码的假 web_code（授权页失败）。 */
class FailingWebCode implements WebCodeAuthorizer {
  calls: number = 0;

  available(): boolean {
    return true;
  }

  authorize(_authUrl: string, _state: string): Promise<AuthStepResult> {
    this.calls++;
    return Promise.resolve(new AuthStepResult(AuthStepResult.FAILED));
  }
}

class Box {
  outcome: TaobaoAuthOutcome | null = null;
}

class Rig {
  readonly port: HeldPort = new HeldPort();
  readonly baichuan: FakeSdkBaichuan = new FakeSdkBaichuan();
  readonly webCode: WebCodeAuthorizer;
  readonly flow: TaobaoAuthFlow;
  private keySeq: number = 0;

  constructor(webCode: WebCodeAuthorizer = new CountingWebCode()) {
    this.webCode = webCode;
    this.baichuan.next = new BaichuanAuthResult(BaichuanAuthResult.TOKEN, SDK_TOKEN, 7200);
    const owner: () => boolean = (): boolean => true;
    this.flow = new TaobaoAuthFlow(this.port, webCode, this.baichuan, (): string => {
      this.keySeq++;
      return 'key-' + this.keySeq;
    }, (): (() => boolean) => owner, (): boolean => true, (_p: string): string => 'unknown', (): boolean => true);
  }

  binds(): HeldCall[] {
    return this.port.ofOp('bindUnion');
  }

  start(data: Record<string, Object>, excluded: string[] = []): Box {
    const box: Box = new Box();
    this.flow.run('taobao', data, excluded).then((o: TaobaoAuthOutcome) => {
      box.outcome = o;
    });
    return box;
  }
}

function data(json: string): Record<string, Object> {
  return JSON.parse(json) as Record<string, Object>;
}

/** 授权上下文：sdk_app_key 一项由测试给原文（keyJson 为空串时不带这个字段）。 */
function contextWithKey(state: string, keyJson: string, methods: string = '["sdk_token","web_code"]'): Record<string, Object> {
  const key: string = keyJson.length > 0 ? ',"sdk_app_key":' + keyJson : '';
  return data('{"auth_url":"' + AUTH_URL + '","state":"' + state + '","auth_methods":' + methods + key + '}');
}

function bodyOf(call: HeldCall | undefined): string {
  return call === undefined ? '' : call.request.body ?? '';
}

function sdkBody(state: string): string {
  return '{"state":"' + state + '","auth_method":"sdk_token","access_token":"' + SDK_TOKEN + '","expires_in":7200}';
}

function webBody(state: string): string {
  return '{"state":"' + state + '","auth_method":"web_code","code":"fake-code"}';
}

export default function taobaoAuthFlowSdkAppKeyTest() {
  describe('TaobaoAuthFlowSdkAppKey', () => {
    it('k01_sdk_app_key_present_picks_sdk_token_and_passes_key_to_authorize', 0, async () => {
      expect(TaobaoAuthFlow.SDK_APP_KEY_FIELD).assertEqual('sdk_app_key');
      const r: Rig = new Rig();
      const ctx: Record<string, Object> = data(sdkAuthContext('st_01'));
      expect(r.flow.pick('taobao', ctx)).assertEqual('sdk_token');
      const box: Box = r.start(ctx);
      await flush();
      expect(r.baichuan.appKeys.length).assertEqual(1);
      expect(r.baichuan.appKeys[0]).assertEqual(SDK_APP_KEY);
      expect(r.binds().length).assertEqual(1);
      expect(bodyOf(r.binds()[0])).assertEqual(sdkBody('st_01'));
      r.binds()[0].ok(ACTIVE_TAOBAO);
      await flush();
      expect(box.outcome?.kind).assertEqual(TaobaoAuthOutcome.BOUND);
    });

    it('k02_sdk_app_key_passed_verbatim_without_trim', 0, async () => {
      const r: Rig = new Rig();
      r.start(contextWithKey('st_01', '"  ' + SDK_APP_KEY + '  "'));
      await flush();
      expect(r.baichuan.appKeys.length).assertEqual(1);
      expect(r.baichuan.appKeys[0]).assertEqual('  ' + SDK_APP_KEY + '  ');
    });

    it('k03_missing_empty_or_non_string_key_falls_back_to_web_code', 0, async () => {
      const keys: string[] = ['', '""', '123', 'null', '{}', '["' + SDK_APP_KEY + '"]', 'true'];
      for (const k of keys) {
        const r: Rig = new Rig();
        const ctx: Record<string, Object> = contextWithKey('st_01', k);
        expect(r.flow.pick('taobao', ctx)).assertEqual('web_code');
        r.start(ctx);
        await flush();
        expect(r.baichuan.calls).assertEqual(0);
        expect(r.binds().length).assertEqual(1);
        expect(bodyOf(r.binds()[0])).assertEqual(webBody('st_01'));
      }
    });

    it('k04_only_sdk_token_without_key_is_not_executable_and_sdk_not_called', 0, async () => {
      const r: Rig = new Rig();
      const ctx: Record<string, Object> = contextWithKey('st_01', '', '["sdk_token"]');
      expect(r.flow.pick('taobao', ctx) === null).assertTrue();
      const box: Box = r.start(ctx);
      await flush();
      expect(box.outcome?.kind).assertEqual(TaobaoAuthOutcome.FAILED);
      expect(r.baichuan.calls).assertEqual(0);
      expect(r.binds().length).assertEqual(0);
    });

    it('k05_after_30104_the_refreshed_key_is_used', 0, async () => {
      const r: Rig = new Rig();
      const box: Box = r.start(data(sdkAuthContext('st_01')));
      await flush();
      expect(r.binds().length).assertEqual(1);
      r.binds()[0].fail(30104);
      await flush();
      const urls: HeldCall[] = r.port.ofOp('getUnionAuthUrl');
      expect(urls.length).assertEqual(1);
      urls[0].ok(sdkAuthContext('st_02', SDK_APP_KEY_2));
      await flush();
      expect(r.baichuan.appKeys.length).assertEqual(2);
      expect(r.baichuan.appKeys[1]).assertEqual(SDK_APP_KEY_2);
      expect(r.binds().length).assertEqual(2);
      expect(bodyOf(r.binds()[1])).assertEqual(sdkBody('st_02'));
      r.binds()[1].ok(ACTIVE_TAOBAO);
      await flush();
      expect(box.outcome?.kind).assertEqual(TaobaoAuthOutcome.BOUND);
    });

    it('k06_after_30104_a_refreshed_context_without_key_falls_back_to_web_code', 0, async () => {
      const r: Rig = new Rig();
      r.start(data(sdkAuthContext('st_01')));
      await flush();
      expect(r.binds().length).assertEqual(1);
      r.binds()[0].fail(30104);
      await flush();
      const urls: HeldCall[] = r.port.ofOp('getUnionAuthUrl');
      expect(urls.length).assertEqual(1);
      urls[0].ok('{"auth_url":"' + AUTH_URL + '","state":"st_02","auth_methods":["sdk_token","web_code"]}');
      await flush();
      expect(r.baichuan.appKeys.length).assertEqual(1);
      expect(r.binds().length).assertEqual(2);
      expect(bodyOf(r.binds()[1])).assertEqual(webBody('st_02'));
    });

    it('k07_run_excluded_skips_sdk_token', 0, async () => {
      const r: Rig = new Rig();
      const ctx: Record<string, Object> = data(sdkAuthContext('st_01'));
      expect(r.flow.pick('taobao', ctx, ['sdk_token'])).assertEqual('web_code');
      r.start(ctx, ['sdk_token']);
      await flush();
      expect(r.baichuan.calls).assertEqual(0);
      expect(r.binds().length).assertEqual(1);
      expect(bodyOf(r.binds()[0])).assertEqual(webBody('st_01'));
    });

    it('k08_run_excluded_everything_executable_is_failed_without_calling_anything', 0, async () => {
      const web: CountingWebCode = new CountingWebCode();
      const r: Rig = new Rig(web);
      const box: Box = r.start(data(sdkAuthContext('st_01')), ['sdk_token', 'web_code']);
      await flush();
      expect(box.outcome?.kind).assertEqual(TaobaoAuthOutcome.FAILED);
      expect(r.baichuan.calls).assertEqual(0);
      expect(web.calls).assertEqual(0);
    });

    it('k09_failed_outcome_records_the_method_used', 0, async () => {
      // sdk_token 授权步骤失败
      const r1: Rig = new Rig();
      r1.baichuan.next = new BaichuanAuthResult(BaichuanAuthResult.FAILED);
      const b1: Box = r1.start(data(sdkAuthContext('st_01')));
      await flush();
      expect(b1.outcome?.kind).assertEqual(TaobaoAuthOutcome.FAILED);
      expect(b1.outcome?.failedMethod).assertEqual('sdk_token');
      // web_code 授权步骤失败
      const web: FailingWebCode = new FailingWebCode();
      const r2: Rig = new Rig(web);
      const b2: Box = r2.start(contextWithKey('st_01', '', '["web_code"]'));
      await flush();
      expect(web.calls).assertEqual(1);
      expect(b2.outcome?.kind).assertEqual(TaobaoAuthOutcome.FAILED);
      expect(b2.outcome?.failedMethod).assertEqual('web_code');
    });

    it('k10_cancelled_bound_and_not_executable_do_not_record_a_failed_method', 0, async () => {
      const r1: Rig = new Rig();
      r1.baichuan.next = new BaichuanAuthResult(BaichuanAuthResult.CANCELLED);
      const b1: Box = r1.start(data(sdkAuthContext('st_01')));
      await flush();
      expect(b1.outcome?.kind).assertEqual(TaobaoAuthOutcome.CANCELLED);
      expect(b1.outcome?.failedMethod === null).assertTrue();
      const r2: Rig = new Rig();
      const b2: Box = r2.start(contextWithKey('st_01', '', '["sdk_token"]'));
      await flush();
      expect(b2.outcome?.kind).assertEqual(TaobaoAuthOutcome.FAILED);
      expect(b2.outcome?.failedMethod === null).assertTrue();
    });
  });
}
