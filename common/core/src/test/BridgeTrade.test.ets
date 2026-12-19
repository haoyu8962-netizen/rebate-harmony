import { describe, expect, it } from '@ohos/hypium';
import {
  ApiOutcome, ApiRequest, ApiResult, BridgeCall, BridgeCode, BridgeJson, BridgeTrade, JumpOutcome, JumpRun, JumpTypes,
  PurchaseDialogKind, SearchApiPort, UpdateState, WebTradePort
} from '../../Index';
import { card, Fixture, LINK, openOk, priceChanged, schemePlan, settle } from './OpenPurchaseIntegration.test';
import { flush } from './NetworkTestRig';

function response(body: string, code: number = 0): ApiResult {
  return new ApiResult(code === 0 ? ApiOutcome.SUCCESS : ApiOutcome.BUSINESS_ERROR, code, '',
    JSON.parse(body) as BridgeJson, '', 200, 'none', null, null, null);
}

function success(): ApiResult {
  return response(openOk(schemePlan(), ',"link_id":"' + LINK + '"'));
}

function status(value: string): ApiResult {
  return response('{"items":[{"platform":"taobao","status":"' + value + '"}]}');
}

class Requests implements SearchApiPort {
  readonly requests: ApiRequest[] = [];
  replies: ApiResult[] = [];
  cancelled: number = 0;

  request(req: ApiRequest): Promise<ApiResult> {
    this.requests.push(req);
    return Promise.resolve(this.replies.shift() ?? response('{}', 50301));
  }

  cancelOwned(_owner: () => boolean): number {
    return ++this.cancelled;
  }
}

class Port implements WebTradePort {
  api = new Requests();
  auth: number = 0;
  purchases: number = 0;
  seq: number = 0;
  available: boolean = true;
  valid: boolean = true;
  reply: boolean = true;
  received: BridgeJson = {};

  active(): boolean {
    return this.valid;
  }

  allowed(_platform: string): boolean {
    return this.available;
  }

  key(): string {
    return 'test-' + (++this.seq);
  }

  authorize(_platform: string): Promise<boolean> {
    this.auth++;
    return Promise.resolve(this.reply);
  }

  purchase(c: BridgeJson, _data: ApiResult): Promise<JumpOutcome | null> {
    this.received = c;
    this.purchases++;
    const o = new JumpOutcome();
    o.run = new JumpRun(['sdk', 'scheme'], JumpTypes.FINAL_OPENED);
    return Promise.resolve(o);
  }

  explain(_result: ApiResult): void {}
}

function session(p: Port, json: string = '{"platform":"taobao","product_key":"key","item_ref":"ref"}'): BridgeTrade {
  const call = new BridgeCall('x', 'trade.convertAndOpen', JSON.parse(json) as BridgeJson,
    UpdateState.OK, (): boolean => p.valid);
  return new BridgeTrade(call, p);
}

export default function bridgeTradeTest(): void {
  describe('BridgeTrade', () => {
    it('web_trade_only_converts_h5_once_no_direct_uri_or_authority_in_reply', 0, async () => {
      const p = new Port();
      p.api.replies = [success()];
      const result = await session(p).convert(null);
      expect(result.code).assertEqual(0);
      expect(result.dataJson).assertEqual('{"step":"scheme","jumped":true}');
      expect(p.received['link_id']).assertEqual(LINK);
      expect(p.api.requests.length).assertEqual(1);
      const req = p.api.requests[0];
      expect(req.operationId).assertEqual('convertLink');
      expect(req.idempotencyKey).assertEqual('test-1');
      expect(req.body).assertEqual('{"platform":"taobao","scene":"h5","installed":"unknown","product_key":"key","item_ref":"ref"}');
      expect(p.purchases).assertEqual(1);
    });

    it('web_trade_missing_platform_queries_opaque_product_and_keeps_the_tapped_ref', 0, async () => {
      const p = new Port();
      p.api.replies = [response('{"platform":"jd","item_ref":"another"}'), success()];
      const result = await session(p, '{"product_key":"opaque:X","item_ref":"a+b"}').convert(null);
      expect(result.code).assertEqual(0);
      expect(p.api.requests[0].operationId).assertEqual('getProduct');
      expect(p.api.requests[0].pathParams['product_key']).assertEqual('opaque:X');
      expect(p.api.requests[0].query).assertEqual('item_ref=a%2Bb');
      expect(p.api.requests[1].body?.includes('"platform":"jd"')).assertTrue();
      expect(p.api.requests[1].body?.includes('"item_ref":"a+b"')).assertTrue();
    });

    it('web_trade_auth_then_rechecks_active_and_uses_new_key_only_once', 0, async () => {
      const p = new Port();
      p.api.replies = [response('{}', 30101), status('unbound'), status('active'), success()];
      expect((await session(p).convert(null)).code).assertEqual(0);
      expect(p.auth).assertEqual(1);
      expect(p.api.requests[3].idempotencyKey).assertEqual('test-2');
      expect(p.api.requests[0].body).assertEqual(p.api.requests[3].body);
      expect(p.purchases).assertEqual(1);
    });

    it('web_trade_declined_blocked_invalid_and_expired_never_purchase', 0, async () => {
      for (const state of ['unbound', 'pending_auth', 'invalid', 'released', 'blocked', 'other']) {
        const p = new Port();
        p.api.replies = [response('{}', 30102), status('unbound'), status(state), success()];
        expect((await session(p).convert(null)).code !== 0).assertTrue();
        expect(p.purchases).assertEqual(0);
        expect(p.api.requests.length).assertEqual(3);
      }
      const expired = new Port();
      expired.api.replies = [response('{}', 30144), success()];
      expect((await session(expired).convert(null)).code).assertEqual(90500);
      expect(expired.api.requests.length).assertEqual(1);
      expect(expired.purchases).assertEqual(0);
    });

    it('web_trade_authorize_existing_and_blocked_only_returns_exact_status', 0, async () => {
      for (const state of ['active', 'blocked']) {
        const p = new Port();
        p.api.replies = [status(state)];
        const result = await session(p).authorize();
        expect(result.dataJson).assertEqual('{"status":"' + state + '"}');
        expect(p.auth).assertEqual(0);
      }
    });

    it('web_trade_invalid_url_no_links_and_disabled_cannot_start', 0, async () => {
      const p = new Port();
      expect((await session(p, '{"platform":"jd","url":"file://private"}').convert(null)).code).assertEqual(90002);
      expect((await session(p, '{"url":"https://unknown.example.com/a"}').convert(null)).code).assertEqual(90002);
      expect((await session(p, '{"url":"https://example.com/a","product_key":"opaque"}').convert(null)).code)
        .assertEqual(90002);
      p.available = false;
      expect((await session(p).convert(null)).code).assertEqual(90403);
      expect(p.api.requests.length).assertEqual(0);
    });

    it('web_trade_cancel_or_account_change_revokes_requests_and_late_results', 0, async () => {
      const p = new Port();
      p.api.replies = [success()];
      const job = session(p);
      const pending = job.convert(null);
      await Promise.resolve();
      job.close();
      job.close();
      expect((await pending).code).assertEqual(BridgeCode.CANCELLED);
      expect(p.api.cancelled).assertEqual(1);
      expect(p.purchases).assertEqual(0);
      p.valid = false;
      expect((await session(p).convert(null)).code).assertEqual(BridgeCode.CANCELLED);
    });

    it('web_trade_price_change_uses_native_confirm_and_preserves_link_no_second_open', 0, async () => {
      const f = new Fixture();
      f.ports.launch = true;
      const changed = response(priceChanged());
      changed.data['link_id'] = LINK;
      const job = f.controller.acceptConverted(card(), changed, (): boolean => true);
      expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.CONFIRM_PRICE);
      expect(f.controller.performing).assertTrue();
      expect(f.ports.launched.length).assertEqual(0);
      f.controller.confirm();
      await settle(f);
      expect((await job)?.run.final).assertEqual(JumpTypes.FINAL_OPENED);
      expect(f.opens().length).assertEqual(0);
      expect(f.ports.launched.length).assertEqual(1);
      expect(f.sink.events.length).assertEqual(1);
      expect(f.controller.performing).assertFalse();
    });

    it('web_trade_native_cancel_and_stale_guard_never_execute', 0, async () => {
      const f = new Fixture();
      const changed = response(priceChanged());
      changed.data['link_id'] = LINK;
      const job = f.controller.acceptConverted(card(), changed, (): boolean => true);
      f.controller.dismissDialog();
      expect((await job) === null).assertTrue();
      expect(f.ports.launched.length).assertEqual(0);
      const g = new Fixture();
      let valid = true;
      const delayed = g.controller.acceptConverted(card(), success(), (): boolean => valid);
      valid = false;
      await flush();
      expect((await delayed) === null).assertTrue();
      expect(g.ports.launched.length).assertEqual(0);
    });

    it('web_trade_zero_result_never_claims_handoff_or_replies_with_secret', 0, () => {
      const outcome = new JumpOutcome();
      outcome.run = new JumpRun(['unknown'], JumpTypes.FINAL_FAILED);
      expect(BridgeTrade.result(outcome).code).assertEqual(90500);
      outcome.run = new JumpRun(['sdk'], JumpTypes.FINAL_FAILED);
      expect(BridgeTrade.result(outcome).dataJson).assertEqual('{"step":"sdk","jumped":false}');
      outcome.cancelled = true;
      expect(BridgeTrade.result(outcome).code).assertEqual(90004);
    });
  });
}
