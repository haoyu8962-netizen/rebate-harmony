import { describe, expect, it } from '@ohos/hypium';
import {
  ApiClientSearchPort, ApiRequest, CashierDeps, CashierPhase, NativeCashier, NetworkHeaders, NetworkTimer,
  PayChannel, PayLaunch, PayOrder, PayProvider, PaySubject, SearchApiPort, TransportFailure, TransportRequest, TransportResponse
} from '../../Index';
import { envelope, flush, header, Rig } from './NetworkTestRig';
import { HeldPort } from './OpenPurchaseIntegration.test';

const ALI: string = PayChannel.ALIPAY;
const WX: string = PayChannel.WECHAT;
const EXPIRES: number = Date.parse('2026-12-06T18:30:00Z');
const SUBJECT = new PaySubject('test_item', 'one');

class FastTimer implements NetworkTimer {
  delay(_millis: number): Promise<void> {
    return Promise.resolve();
  }
}

function response(channel: string, state: string = 'PENDING', launch: boolean = false): string {
  const issued = channel === ALI ? '{"order_str":"opaque"}' :
    '{"appid":"a","partnerid":"m","prepayid":"p","package":"Sign=WXPay","noncestr":"nonce","timestamp":"1","sign":"s"}';
  return '{"pay_order_id":"abc","biz_type":"test_item","biz_ref":"one","amount_fen":1590,"refunded_fen":0,'
    + '"pay_channel":"' + channel + '","status":"' + state + '","created_at":"2026-12-06T18:15:00Z",'
    + '"expire_at":"2026-12-06T18:30:00Z","paid_at":' + (state === 'PAID' ? '"2026-12-06T18:18:00Z"' : 'null')
    + ',"closed_at":' + (state === 'CLOSED' ? '"2026-12-06T18:20:00Z"' : 'null')
    + (launch ? ',"launch":' + issued : '') + '}';
}

class TestPay implements PayProvider {
  readonly channel: string;
  calls: number = 0;
  fail: boolean = false;
  held: boolean = false;
  resume: () => void = (): void => {};

  constructor(channel: string) {
    this.channel = channel;
  }

  available(): boolean {
    return true;
  }

  launch(args: PayLaunch): Promise<void> {
    this.calls++;
    if (args.channel !== this.channel || this.fail) {
      return Promise.reject(new Error('channel stopped'));
    }
    if (!this.held) {
      return Promise.resolve();
    }
    return new Promise<void>((done: () => void): void => { this.resume = done; });
  }
}

class PayFixture {
  readonly requests = new HeldPort();
  readonly wx = new TestPay(WX);
  readonly ali = new TestPay(ALI);
  readonly deps: CashierDeps;
  readonly client: NativeCashier;
  now: number = EXPIRES - 10000;
  owner: string = 'first';
  enable: boolean = true;

  constructor(transport: SearchApiPort | null = null) {
    this.deps = new CashierDeps(transport ?? this.requests, [this.wx, this.ali], (): string => this.owner);
    this.deps.allowed = (type: string, _channel: string): boolean => this.enable && type === SUBJECT.type;
    this.deps.now = (): number => this.now;
    this.deps.timer = new FastTimer();
    this.client = new NativeCashier(SUBJECT, this.deps);
  }

  async prepare(channel: string = ALI): Promise<void> {
    const pending = this.client.choose(channel);
    this.requests.calls[0].ok(response(channel, 'PENDING', true));
    await pending;
  }
}

export default function cashierTest(): void {
  describe('NativeCashier', () => {
    it('cashier_no_offer_or_unavailable_channel_does_nothing', 0, async () => {
      const f = new PayFixture();
      f.enable = false;
      await f.client.choose(WX);
      await f.client.choose(ALI);
      f.enable = true;
      await f.client.choose('balance');
      await new NativeCashier(new PaySubject('other', 'one'), f.deps).choose(WX);
      await new NativeCashier(new PaySubject('test_item', ''), f.deps).choose(ALI);
      await new NativeCashier(SUBJECT, new CashierDeps(f.requests, [f.wx], (): string => 'u')).choose(WX);
      expect(f.requests.calls.length).assertEqual(0);
    });

    it('cashier_subject_and_launch_strict_non_interchangeable_and_redacted', 0, () => {
      expect(SUBJECT.body(WX)).assertEqual('{"biz_type":"test_item","biz_ref":"one","pay_channel":"wechat_pay"}');
      expect(new PaySubject('not valid', 'r').body(WX)).assertEqual('');
      const wx = JSON.parse(response(WX, 'PENDING', true)) as Record<string, Object>;
      const ali = JSON.parse(response(ALI, 'PENDING', true)) as Record<string, Object>;
      expect(PayLaunch.read(WX, ali['launch'])).assertNull();
      expect(PayLaunch.read(ALI, wx['launch'])).assertNull();
      expect(PayLaunch.read(ALI, ali['launch'])?.toString().includes('opaque')).assertFalse();
      expect(PayLaunch.read(WX, wx['launch'])?.value('prepayid')).assertEqual('p');
      ali['amount_fen'] = 1.4;
      expect(PayOrder.read(ali, SUBJECT)).assertNull();
      wx['refunded_fen'] = 1;
      expect(PayOrder.read(wx, SUBJECT)).assertNull();
    });

    it('cashier_credit_only_verified_by_server_no_early_sdk_or_duplicate_click', 0, async () => {
      const f = new PayFixture();
      const c = f.client;
      const calls = f.requests.calls;
      const choosing = c.choose(WX);
      await c.choose(WX);
      expect(calls.length).assertEqual(1);
      expect(calls[0].request.body).assertEqual(SUBJECT.body(WX));
      calls[0].ok(response(WX, 'PENDING', true));
      await choosing;
      expect(c.phase).assertEqual(CashierPhase.REVIEW);
      expect(c.order?.amountFen).assertEqual(1590);
      expect(f.wx.calls).assertEqual(0);
      const paying = c.launch();
      await c.launch();
      await flush();
      expect(f.wx.calls).assertEqual(1);
      expect(f.ali.calls).assertEqual(0);
      expect(calls[1].request.operationId).assertEqual('payOrderReturned');
      expect(calls[1].request.body).assertNull();
      expect(calls[1].request.pathParams['pay_order_id']).assertEqual('abc');
      calls[1].ok('{"status":"PAID"}');
      await flush();
      expect(c.phase).assertEqual(CashierPhase.CONFIRMING);
      expect(calls[2].request.operationId).assertEqual('getPayOrder');
      calls[2].ok(response(WX));
      await flush();
      calls[3].ok(response(WX, 'PAID'));
      await paying;
      expect(c.phase).assertEqual(CashierPhase.PAID);
      await c.returned();
      await c.choose(ALI);
      expect(calls.length).assertEqual(4);
    });

    it('cashier_unconfirmed_timeout_reuses_signed_key_and_only_three_body_fields', 0, async () => {
      const rig = new Rig();
      let round = 0;
      rig.server.handler = (_request: TransportRequest): Promise<TransportResponse> => {
        return Promise.resolve(++round === 1 ? TransportResponse.failed(TransportFailure.TIMEOUT)
          : envelope(0, response(ALI, 'PENDING', true)));
      };
      const f = new PayFixture(new ApiClientSearchPort(rig.client));
      await f.client.choose(ALI);
      expect(f.client.canChoose(WX)).assertFalse();
      await f.client.choose(ALI);
      expect(f.client.phase).assertEqual(CashierPhase.REVIEW);
      const calls = rig.server.received;
      expect(calls.length).assertEqual(2);
      const key = header(calls[0], NetworkHeaders.IDEMPOTENCY_KEY);
      expect(!!key).assertTrue();
      for (const call of calls) {
        expect(header(call, NetworkHeaders.IDEMPOTENCY_KEY)).assertEqual(key);
        expect(!!header(call, NetworkHeaders.SIGN)).assertTrue();
        expect(call.body).assertEqual(SUBJECT.body(ALI));
      }
    });

    it('cashier_expired_and_cross_subject_cannot_launch', 0, async () => {
      const f = new PayFixture();
      await f.prepare();
      f.now = EXPIRES;
      await f.client.launch();
      expect(f.ali.calls).assertEqual(0);
      expect(f.client.phase).assertEqual(CashierPhase.PENDING);
      expect(f.client.canChoose(WX)).assertFalse();
      const g = new PayFixture();
      const create = g.client.choose(WX);
      g.requests.calls[0].ok(response(WX, 'PENDING', true).replace('"one"', '"different"'));
      await create;
      await g.client.launch();
      expect(g.wx.calls).assertEqual(0);
      expect(g.client.order).assertNull();
    });

    it('cashier_cancel_pending_blocks_channel_switch_until_closed', 0, async () => {
      const f = new PayFixture();
      await f.prepare();
      const c = f.client;
      const close = c.cancel();
      const calls = f.requests.calls;
      expect(calls[1].request.operationId).assertEqual('cancelPayOrder');
      expect(calls[1].request.body).assertNull();
      calls[1].ok(response(ALI));
      await flush();
      await c.choose(WX);
      expect(calls.length).assertEqual(3);
      calls[2].ok(response(ALI, 'CLOSED'));
      await close;
      expect(c.phase).assertEqual(CashierPhase.CLOSED);
      expect(c.canChoose(WX)).assertTrue();
      expect(f.ali.calls).assertEqual(0);
    });

    it('cashier_already_paid_refetch_and_reject_wrong_order_or_amount', 0, async () => {
      const f = new PayFixture();
      const first = f.client.choose(ALI);
      f.requests.calls[0].fail(30902, '{"pay_order_id":"abc"}');
      await flush();
      f.requests.calls[1].ok(response(WX, 'PAID').replace('"abc"', '"other"'));
      await first;
      expect(f.client.phase).assertEqual(CashierPhase.PENDING);
      const refresh = f.client.refresh();
      f.requests.calls[2].ok(response(WX, 'PAID'));
      await refresh;
      expect(f.client.phase).assertEqual(CashierPhase.PAID);
      const g = new PayFixture();
      await g.prepare();
      const cancel = g.client.cancel();
      g.requests.calls[1].fail(20902);
      await flush();
      g.requests.calls[2].ok(response(ALI, 'PAID').replace('1590', '999'));
      await cancel;
      expect(g.client.phase).assertEqual(CashierPhase.PENDING);
      expect(g.client.canChoose(WX)).assertFalse();
    });

    it('cashier_declined_by_provider_still_checks_and_limits_polling', 0, async () => {
      const f = new PayFixture();
      await f.prepare();
      f.ali.fail = true;
      f.requests.auto = (r: ApiRequest): string | null => r.operationId === 'payOrderReturned' ? '{}' : null;
      const pending = f.client.launch();
      for (let i = 1; i <= 4; i++) {
        await flush();
        f.requests.calls[i].ok(response(ALI));
      }
      await pending;
      expect(f.client.phase).assertEqual(CashierPhase.PENDING);
      expect(f.requests.ofOp('getPayOrder').length).assertEqual(4);
      expect(f.client.canChoose(WX)).assertFalse();
      expect(f.client.canRefreshLaunch()).assertTrue();
    });

    it('cashier_late_provider_callback_never_duplicates_return_after_foreground', 0, async () => {
      const f = new PayFixture();
      await f.prepare();
      f.ali.held = true;
      const launch = f.client.launch();
      f.client.hide();
      f.client.show();
      f.client.show();
      f.ali.resume();
      await launch;
      expect(f.requests.ofOp('payOrderReturned').length).assertEqual(1);
      f.requests.calls[1].fail(50306);
      await flush();
      f.requests.calls[2].ok(response(ALI, 'PAID'));
      await flush();
      expect(f.client.phase).assertEqual(CashierPhase.PAID);
    });

    it('cashier_logout_left_page_or_closed_gate_do_not_continue', 0, async () => {
      const f = new PayFixture();
      await f.prepare();
      f.owner = 'next';
      await f.client.launch();
      expect(f.ali.calls).assertEqual(0);
      expect(f.client.order).assertNull();
      const g = new PayFixture();
      const creating = g.client.choose(WX);
      g.client.leave();
      expect(g.requests.calls[0].cancelled).assertTrue();
      g.requests.calls[0].ok(response(WX, 'PENDING', true));
      await creating;
      expect(g.client.order).assertNull();
      const h = new PayFixture();
      await h.prepare();
      h.enable = false;
      await h.client.launch();
      expect(h.ali.calls).assertEqual(0);
      expect(h.client.canCancel()).assertTrue();
    });
  });
}
