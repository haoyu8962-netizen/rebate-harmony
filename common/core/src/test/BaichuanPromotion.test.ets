import { describe, expect, it } from '@ohos/hypium';
import { JumpTypes } from '../main/ets/trade/OpenTradeFlow';
import { JumpPorts, JumpOutcome, LinkJumpSink, PurchaseIdentity, TradeJumpExecutor } from '../main/ets/trade/TradeJump';
import { TradeTimers } from '../main/ets/trade/OpenPurchaseController';
import { BaichuanStepReport } from '../main/ets/tradejump/BaichuanInstruction';
import { BaichuanSdkPort, SdkBaichuanAdapter, SdkBaichuanDeps } from '../main/ets/tradejump/SdkBaichuanAdapter';

const LINK: string = 'https://s.click.taobao.com/t?e=keep%2Bthis%2Fexact';
const BROWSER: string = 'https://uland.taobao.com/coupon/test';
const COMMAND: string = '{"provider":"baichuan","open_by":"url","url":"' + LINK + '"}';
const CODE: string = '{"provider":"baichuan","open_by":"code","page":"detail","item_id":"item-a",' +
  '"taoke":{"pid":"mm_11_22_33","relation_id":"fixture"}}';

class OpenPort implements BaichuanSdkPort {
  readonly urls: string[] = [];
  mode: string = 'success';
  accept: () => void = (): void => {};
  reject: (code: number) => void = (_code: number): void => {};

  init(ok: () => void, fail: (code: number, msg: string) => void, _started: (value: boolean) => void,
    _wanted: () => boolean): void {
    if (this.mode === 'initError') {
      fail(3000, 'do not report ' + LINK);
    } else {
      ok();
    }
  }
  authorize(_key: string, _ok: (token: string, expire: string) => void,
    _fail: (code: string, msg: string) => void): void {}
  logout(done: () => void): void { done(); }
  windowReady(): boolean { return true; }

  openUrl(url: string, ok: () => void, fail: (code: number) => void): void {
    this.urls.push(url);
    this.accept = ok;
    this.reject = fail;
    if (this.mode === 'success') {
      ok();
      fail(1999);
    } else if (this.mode === 'failure') {
      fail(-202);
      ok();
    } else if (this.mode === 'throw') {
      throw new Error('private ' + LINK);
    }
  }
}

class OpenRig implements JumpPorts, LinkJumpSink, TradeTimers {
  readonly sdk: OpenPort = new OpenPort();
  readonly adapter: SdkBaichuanAdapter;
  readonly executor: TradeJumpExecutor;
  readonly browser: string[] = [];
  readonly details: string[] = [];
  readonly rows: Record<string, Object>[] = [];
  user: string | null = 'buyer';
  due: () => void = (): void => {};
  active: boolean = true;

  constructor(mode: string = 'success') {
    this.sdk.mode = mode;
    const deps: SdkBaichuanDeps = new SdkBaichuanDeps(this.sdk, (): string | null => this.user);
    deps.timers = this;
    deps.onInitFailed = (code?: number): void => this.executor.reportStartupInitFailed(code);
    this.adapter = new SdkBaichuanAdapter(deps);
    this.executor = new TradeJumpExecutor(this, this.adapter, this);
    this.adapter.initialize();
  }

  report(fields: Record<string, Object>, receipt?: BaichuanStepReport): void {
    this.rows.push(fields);
    this.details.push(receipt === undefined ? '' : receipt.mode + '/' + (receipt.error ?? ''));
  }
  set(_ms: number, due: () => void): number { this.due = due; return 1; }
  clear(_id: number): void { this.due = (): void => {}; }
  installed(_platform: string): string { return 'true'; }
  launchApp(_kind: string, _value: string): Promise<boolean> { return Promise.resolve(false); }
  copy(_value: string): Promise<boolean> { return Promise.resolve(false); }
  openBrowser(url: string): Promise<boolean> { this.browser.push(url); return Promise.resolve(true); }

  run(sdk: string = COMMAND, platform: string = 'taobao', shop: boolean = false): Promise<JumpOutcome> {
    const plan = JSON.parse('{"primary":{"type":"sdk","value":"https://evil.test/no","sdk":' + sdk +
      '},"fallbacks":[{"type":"h5","value":"' + BROWSER + '"}],"expire_at":"2099-01-01T00:00:00Z"}') as
      Record<string, Object>;
    return this.executor.execute(plan, platform, 'true', new PurchaseIdentity('attempt', 'link'),
      (): boolean => this.active, (): Promise<boolean> => Promise.resolve(true), (): boolean => this.active, shop);
  }
}

export default function baichuanPromotionTest() {
  describe('BaichuanPromotion', () => {
    it('executes_only_the_structured_url_without_rewriting_it', 0, async () => {
      const r: OpenRig = new OpenRig();
      const out = await r.run();
      expect(r.sdk.urls.join(',')).assertEqual(LINK);
      expect(r.details.join(',')).assertEqual('url/');
      expect(out.run.final).assertEqual(JumpTypes.FINAL_OPENED);
      expect(r.browser.length).assertEqual(0);
      expect(r.rows.length).assertEqual(1);
      expect(JSON.stringify(r.rows).includes('click.taobao')).assertFalse();
    });
    it('explicit_error_allows_only_the_supplied_fallback', 0, async () => {
      const r: OpenRig = new OpenRig('failure');
      expect((await r.run()).run.final).assertEqual(JumpTypes.FINAL_BROWSER);
      expect(r.rows[0]['result'] as string).assertEqual('failed');
      expect(r.details.join(',')).assertEqual('url/-202,');
      expect(r.browser.join(',')).assertEqual(BROWSER);
    });
    it('no_second_jump_on_missing_callback_or_late_success', 0, async () => {
      const r: OpenRig = new OpenRig('pending');
      const pending = r.run();
      r.due();
      await pending;
      r.sdk.accept();
      expect(r.rows[0]['result'] as string).assertEqual('unknown');
      expect(r.rows.length).assertEqual(1);
      expect(r.browser.length).assertEqual(0);
    });
    it('rejects_mixed_instructions_missing_object_and_spoofed_hosts', 0, async () => {
      const bad = [COMMAND.replace('taobao.com', 'taobao.com.evil.test'), COMMAND.replace('https:', 'http:'),
        COMMAND.replace('click.', 'click.x@'), COMMAND.replace('s.click.', 'shop12.'),
        COMMAND.replace('taobao.com', 'taobao.com:9443'), COMMAND.replace('baichuan', 'x'),
        COMMAND.replace('}', ',"taoke":{"pid":"mm_1_2_3"}}'), 'null', CODE];
      const r: OpenRig = new OpenRig();
      for (const value of bad) {
        await r.run(value);
      }
      await r.run(COMMAND, 'jd');
      expect(r.sdk.urls.length).assertEqual(0);
      expect(JSON.stringify(r.rows).includes('fixture')).assertFalse();
    });
    it('startup_failure_only_reports_the_numeric_code', 0, async () => {
      const r: OpenRig = new OpenRig('initError');
      expect(r.details[0]).assertEqual('/3000');
      await r.run();
      expect(r.rows[1]['result'] as string).assertEqual('sdk_init_failed');
      expect(r.details[1].startsWith('url/')).assertTrue();
      expect(JSON.stringify(r.rows).includes('click.taobao')).assertFalse();
    });
    it('code_is_recognised_but_never_opened_as_a_raw_link', 0, async () => {
      const r: OpenRig = new OpenRig();
      const outcome = await r.run(CODE);
      expect(outcome.sdkUnavailable).assertTrue();
      expect(r.details.join(',')).assertEqual('code/,');
      expect(r.sdk.urls.length).assertEqual(0);
    });
    it('same_time_requests_never_double_launch', 0, async () => {
      const r: OpenRig = new OpenRig('pending');
      const a = r.run();
      expect((await r.run()).stopped).assertTrue();
      r.sdk.accept();
      expect((await a).run.final).assertEqual(JumpTypes.FINAL_OPENED);
      expect(r.sdk.urls.length).assertEqual(1);
      expect(r.browser.length).assertEqual(0);
    });
    it('taobao_shop_does_not_open_browser_on_sdk_failure', 0, async () => {
      const r: OpenRig = new OpenRig('throw');
      const out = await r.run(COMMAND, 'taobao', true);
      expect(r.sdk.urls.length).assertEqual(1);
      expect(r.browser.length).assertEqual(0);
      expect(out.sdkUnavailable).assertTrue();
      expect(JSON.stringify(r.rows).includes('private')).assertFalse();
    });
    it('a_new_user_cannot_resume_the_previous_jump', 0, async () => {
      const r: OpenRig = new OpenRig('pending');
      const task = r.run();
      r.user = 'buyer2';
      r.adapter.onSessionReset();
      r.sdk.reject(2000);
      await task;
      expect(r.browser.length).assertEqual(0);
      expect(r.rows.length).assertEqual(0);
    });
    it('withdrawn_consent_drops_callbacks_and_telemetry', 0, async () => {
      const r: OpenRig = new OpenRig('pending');
      const task = r.run();
      r.adapter.onConsentWithdrawn();
      r.sdk.accept();
      await task;
      expect(r.browser.length).assertEqual(0);
      expect(r.rows.length).assertEqual(0);
    });
  });
}
