import { describe, expect, it } from '@ohos/hypium';
import {
  FeedbackQuote, ProductFeedback, ProductRef, ProductShop, PurchaseDialogKind, RetryAfterGate
} from '../../Index';
import { FakeSdkBaichuan, SdkPurchaseFixture } from './TbAuthSdkRig';
import { flush } from './NetworkTestRig';
import { card, FakeWebCode, fallbackPlan, Fixture, HeldPort, LINK, schemePlan, settle } from './OpenPurchaseIntegration.test';

function shop(platform: string = 'jd'): Record<string, Object> {
  const p = card(platform);
  p['shop_entry'] = true;
  p['shop_name'] = '  merchant  ';
  return p;
}

function quote(p: Record<string, Object> = card()): FeedbackQuote {
  return FeedbackQuote.read(new ProductRef('taobao', 'tb:milk'), p, true) as FeedbackQuote;
}

function gate(): RetryAfterGate {
  return new RetryAfterGate(Date.now, (): string => 'customer-1', false);
}

export default function productActionsTest(): void {
  describe('ProductActions', () => {
    it('feedback_visible_quote_is_scoped_and_omits_unseen_or_personal_fields', 0, () => {
      const p = card();
      const id = new ProductRef('taobao', 'tb:milk');
      p['phone'] = 'omit';
      p['rebate_max_fen'] = 310;
      const source = quote(p);
      p['final_price_fen'] = 3600;
      const out = JSON.parse(source.body('price', '  price changed  ')) as Record<string, Object>;
      expect(out['shown_final_price_fen']).assertEqual(2990);
      expect(out['shown_rebate_fen']).assertEqual(269);
      expect(out['link_id']).assertEqual(LINK);
      expect(out['note']).assertEqual('price changed');
      expect(out['title'] === undefined && out['phone'] === undefined).assertTrue();
      const hidden = FeedbackQuote.read(id, p, false) as FeedbackQuote;
      expect(JSON.parse(hidden.body('rebate', ''))['shown_rebate_fen'] === null).assertTrue();
      expect(FeedbackQuote.read(new ProductRef('jd', 'tb:milk'), p, true) === null).assertTrue();
      p['quoted_at'] = '20261212';
      expect(FeedbackQuote.read(id, p, false) === null).assertTrue();
    });

    it('feedback_flag_whitelist_unicode_limit_and_single_submit', 0, async () => {
      const port = new HeldPort();
      const service = new ProductFeedback(port, (): boolean => true, gate(), (): void => {});
      service.setQuote(quote());
      expect(ProductFeedback.enabled(JSON.parse('{"flags":{"product_feedback":false}}'))).assertFalse();
      expect(ProductFeedback.enabled(JSON.parse('{"flags":{"product_feedback":"true"}}'))).assertFalse();
      expect(await service.submit('unknown', '')).assertEqual('error.20001');
      expect(await service.submit('info', '🐾'.repeat(101))).assertEqual('error.20001');
      const send = service.submit('info', ProductFeedback.note('🐾'.repeat(101)));
      expect(await service.submit('info', '')).assertEqual('error.50001');
      expect(port.calls.length).assertEqual(1);
      expect(port.calls[0].request.operationId).assertEqual('submitProductFeedback');
      expect(port.calls[0].request.pathParams['product_key']).assertEqual('tb:milk');
      expect(JSON.parse(port.calls[0].request.body as string)['note']).assertEqual('🐾'.repeat(100));
      port.calls[0].ok('{"feedback_id":"f1"}');
      expect(await send).assertEqual('feedback.sent');
      service.leave();
    });

    it('feedback_cancel_changed_quote_or_session_and_throttle', 0, async () => {
      const port = new HeldPort();
      let same = true;
      const limit = gate();
      const service = new ProductFeedback(port, (): boolean => same, limit, (): void => {});
      service.setQuote(quote());
      const first = service.submit('other', '');
      const p = card();
      p['final_price_fen'] = 1360;
      service.setQuote(quote(p));
      expect(port.calls[0].cancelled).assertTrue();
      port.calls[0].ok('{"feedback_id":"late"}');
      expect(await first).assertEqual('error.50001');
      const second = service.submit('price', '');
      port.calls[1].fail(42901, '{"retry_after_sec":30}');
      expect(await second).assertEqual('error.42901');
      expect(service.limited).assertTrue();
      expect(await service.submit('other', '')).assertEqual('error.42901');
      expect(port.calls.length).assertEqual(2);
      limit.reset();
      const third = service.submit('other', '');
      same = false;
      port.calls[2].ok('{"feedback_id":"late"}');
      expect(await third).assertEqual('error.50001');
      expect(service.visible).assertFalse();
      service.leave();
    });

    it('feedback_server_closure_and_required_upgrade', 0, async () => {
      const port = new HeldPort();
      let forced = false;
      const service = new ProductFeedback(port, (): boolean => true, gate(), (): void => { forced = true; });
      service.setQuote(quote());
      const first = service.submit('info', '');
      port.calls[0].fail(10405);
      expect(await first).assertEqual('error.10405');
      expect(forced).assertTrue();
      const second = service.submit('info', '');
      port.calls[1].fail(30145);
      expect(await second).assertEqual('error.30145');
      expect(service.visible).assertFalse();
      service.leave();
    });

    it('shop_display_without_entry_and_taobao_web_only_never_opens', 0, () => {
      const f = new Fixture();
      const p = shop('taobao');
      p['shop_logo'] = 'http://example.invalid/shop';
      p['shop_scores'] = JSON.parse('[{"key":"lgst","value":"4.8"},{"key":"unknown","value":"1"},'
        + '{"key":"lgst","value":"4.2"}]');
      const view = new ProductShop(p, f.controller.shopSupported(p));
      expect(view.name).assertEqual('merchant');
      expect(view.enter).assertFalse();
      expect(view.logo).assertEqual('');
      expect(view.scores.length).assertEqual(1);
      expect(view.scores[0].value).assertEqual('4.8');
      f.controller.enterShop(p);
      f.controller.enterShop(card('jd'));
      expect(f.port.calls.length).assertEqual(0);
    });

    it('shop_login_replays_only_attributed_open_never_link_tip_evidence_or_report', 0, async () => {
      const f = new Fixture();
      f.port.auto = (): string | null => null;
      f.env.logged = false;
      f.ports.launch = true;
      f.controller.enterShop(shop());
      expect(f.port.calls.length).assertEqual(0);
      expect(f.env.opened.join(',')).assertEqual('Login');
      const pending = f.pending.peek() as Record<string, Object>;
      f.env.logged = true;
      f.controller.resumeAfterLogin();
      f.controller.resumeAfterLogin();
      const r = f.port.calls[0].request;
      expect(r.operationId).assertEqual('openProductShop');
      expect(r.pathParams['product_key']).assertEqual('tb:milk');
      expect(r.idempotencyKey).assertEqual(pending['idempotency_key']);
      expect(r.body).assertEqual('{"platform":"jd","installed":"unknown","item_ref":"v1.tb.milk.sig"}');
      f.port.calls[0].ok('{"jump":' + schemePlan() + '}');
      await settle(f);
      expect(f.port.calls.length).assertEqual(1);
      expect(f.ports.launched.length).assertEqual(1);
      expect(f.env.marks.length).assertEqual(0);
      expect(f.sink.events.length).assertEqual(0);
      expect(f.controller.state.dialog === null).assertTrue();
    });

    it('shop_auth_reject_has_no_no_rebate_path_and_retry_preserves_operation', 0, async () => {
      const f = new SdkPurchaseFixture(new FakeSdkBaichuan(), new FakeWebCode());
      f.controller.enterShop(shop('taobao'));
      f.port.calls[0].fail(30101, '{"auth_url":"https://oauth.example.test/a","state":"st_01","auth_methods":["web_code"]}');
      await flush();
      f.controller.dismissDialog();
      expect(f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.AUTH_DECLINED);
      expect(f.controller.state.dialog?.shop).assertTrue();
      expect(f.controller.state.dialog?.noRebate).assertFalse();
      f.controller.buyWithoutRebate();
      expect(f.port.calls.length).assertEqual(1);
      f.controller.retryPurchase();
      expect(f.port.calls[1].request.operationId).assertEqual('openProductShop');
      f.port.calls[1].fail(30146);
      await flush();
      expect(f.controller.state.toast?.key).assertEqual('error.30146');
      expect(f.ports.launched.length + f.ports.opened.length).assertEqual(0);
    });

    it('shop_authorization_success_reconverts_with_new_key', 0, async () => {
      const f = new SdkPurchaseFixture(new FakeSdkBaichuan(), new FakeWebCode());
      f.controller.enterShop(shop('taobao'));
      f.port.calls[0].fail(30101, '{"auth_url":"https://oauth.example.test/a","state":"st_01","auth_methods":["web_code"]}');
      await flush();
      f.controller.authorize();
      await flush();
      f.port.ofOp('bindUnion')[0].ok('{"platform":"taobao","status":"active"}');
      await flush();
      const calls = f.port.ofOp('openProductShop');
      expect(calls.length).assertEqual(2);
      expect(calls[1].request.idempotencyKey === calls[0].request.idempotencyKey).assertFalse();
      expect(f.opens().length).assertEqual(0);
    });

    it('shop_taobao_not_installed_or_web_fallback_stays_on_detail', 0, async () => {
      const f = new SdkPurchaseFixture(new FakeSdkBaichuan(), new FakeWebCode());
      f.ports.installedRaw = 'false';
      f.controller.enterShop(shop('taobao'));
      expect(f.controller.state.toast?.key).assertEqual('trade.not_installed');
      expect(f.port.calls.length).assertEqual(0);
      f.ports.installedRaw = 'true';
      f.controller.enterShop(shop('taobao'));
      f.port.calls[0].ok('{"jump":' + fallbackPlan() + '}');
      await flush();
      expect(f.ports.opened.length + f.ports.copied.length).assertEqual(0);
      expect(f.controller.state.dialog === null).assertTrue();
      expect(f.controller.state.toast?.key).assertEqual('error.30146');
    });

    it('shop_jd_not_installed_only_uses_server_browser_step_and_nothing_else', 0, async () => {
      const f = new Fixture();
      f.ports.installedRaw = 'false';
      f.ports.launch = true;
      f.controller.enterShop(shop());
      f.port.calls[0].ok('{"jump":' + fallbackPlan() + '}');
      await settle(f);
      expect(f.ports.launched.length).assertEqual(0);
      expect(f.ports.opened.join(',')).assertEqual('https://u.example.test/abc');
      expect(f.sink.events.length).assertEqual(0);
    });

    it('shop_stale_entry_expired_no_copy_or_fallback_to_ordinary_urls', 0, async () => {
      const f = new Fixture();
      f.ports.launch = true;
      f.controller.enterShop(shop());
      f.port.calls[0].ok('{"jump":' + schemePlan().replace('2099-', '1970-') + '}');
      await settle(f);
      f.controller.enterShop(shop());
      f.port.calls[1].ok('{"jump":{"primary":{"type":"copy_tpwd","value":"x"},"fallbacks":[],'
        + '"expire_at":"2099-01-01T00:00:00+08:00"}}');
      await settle(f);
      f.controller.enterShop(shop());
      f.controller.shopCurrent = (): boolean => false;
      f.port.calls[2].ok('{"jump":' + schemePlan() + '}');
      await settle(f);
      expect(f.ports.copied.length + f.ports.launched.length + f.ports.opened.length).assertEqual(0);
      expect(f.opens().length).assertEqual(0);
    });
  });
}
