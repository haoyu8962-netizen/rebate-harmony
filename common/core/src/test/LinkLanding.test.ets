import { describe, expect, it } from '@ohos/hypium';
import { CardPatch, LinkLanding, PurchaseDialogKind, TradeJson } from '../../Index';
import { card, Fixture, LINK, NEW_LINK, openOk, priceChanged, schemePlan, settle } from './OpenPurchaseIntegration.test';

function page(kind: string = 'share', own: boolean = false, product: Record<string, Object> = card()): string {
  return '{"link_kind":"' + kind + '","viewer_is_sharer":' + String(own) + ',"product_card":' +
    JSON.stringify(product) + ',"quoted_at":"2026-10-02T09:30:00+08:00"}';
}

class LandingScenario {
  readonly f = new Fixture();
  active: boolean = true;
  readonly flow: LinkLanding;

  constructor(id: string = LINK) {
    this.flow = new LinkLanding(this.f.port, id, (): boolean => this.active, (_p: string): string => this.f.env.status);
    this.f.controller.onLandingInvalid = (): void => this.flow.invalidate();
  }

  async load(value: string = page()): Promise<void> {
    const task = this.flow.load();
    const reads = this.f.port.ofOp('getLink');
    reads[reads.length - 1].ok(value);
    await task;
    this.f.env.card = this.flow.card ?? {};
  }

  buy(): void {
    this.flow.buy((data: Record<string, Object>): void => this.f.controller.buy(data, 'LinkLanding.bottom.buy'));
  }
}

export default function linkLandingTest(): void {
  describe('LinkLanding', () => {
    it('landing_read_only_field_allowlist_no_owner_rebate_or_convert', 0, async () => {
      const s = new LandingScenario();
      const raw = card();
      raw['image'] = 'http://127.0.0.1/file';
      raw['jump_url'] = 'external://bad';
      await s.load(page('share', true, raw));
      const request = s.f.port.ofOp('getLink')[0].request;
      expect(request.fromProductCard).assertFalse();
      expect(JSON.stringify(request.pathParams)).assertEqual('{"link_id":"' + LINK + '"}');
      expect(s.flow.own).assertTrue();
      expect(s.flow.phase).assertEqual('ready');
      const data = JSON.stringify(s.flow.card);
      for (const key of ['rebate', 'est_net_price', 'jump_url', 'cta', 'image']) {
        expect(data.includes(key)).assertFalse();
      }
      expect(s.f.opens().length + s.f.port.ofOp('convertLink').length + s.f.port.ofOp('getProduct').length).assertEqual(0);
      s.flow.resetForSession();
      expect(s.flow.own).assertFalse();
      const other = new LandingScenario();
      await other.load(page('other', true));
      expect(other.flow.own).assertFalse();
    });

    it('landing_guest_open_buys_original_snapshot_exactly_once', 0, async () => {
      const s = new LandingScenario();
      s.f.env.logged = false;
      s.f.ports.launch = true;
      await s.load();
      s.buy();
      s.buy();
      expect(s.f.opens().length).assertEqual(1);
      const req = s.f.opens()[0].request;
      expect(req.fromProductCard).assertFalse();
      expect(req.pathParams['link_id']).assertEqual(LINK);
      expect((req.body ?? '').includes('product_key')).assertFalse();
      expect((req.body ?? '').includes('item_ref')).assertFalse();
      s.f.opens()[0].ok(openOk(schemePlan()));
      await settle(s.f);
      expect(s.f.ports.launched.length).assertEqual(1);
      expect(s.f.env.refetches).assertEqual(0);
      expect(s.f.env.opened.length).assertEqual(0);
      expect(JSON.stringify(s.f.env.card).includes('rebate')).assertFalse();
    });

    it('landing_30144_both_read_and_purchase_empty_no_refetch_no_retry', 0, async () => {
      for (const open of [true, false]) {
        const s = new LandingScenario();
        if (open) {
          await s.load();
          s.buy();
          s.f.opens()[0].fail(30144);
          await settle(s.f);
        } else {
          const task = s.flow.load();
          s.f.port.ofOp('getLink')[0].fail(30144);
          await task;
        }
        expect(s.flow.phase).assertEqual('invalid');
        expect(s.flow.card === null).assertTrue();
        await s.flow.load();
        s.buy();
        expect(s.f.port.ofOp('getLink').length).assertEqual(1);
        expect(s.f.env.refetches + s.f.env.opened.length).assertEqual(0);
        expect(s.f.opens().length).assertEqual(open ? 1 : 0);
      }
    });

    it('landing_requote_confirmation_preserves_public_only_and_new_link', 0, async () => {
      const s = new LandingScenario();
      await s.load();
      s.buy();
      s.f.opens()[0].ok(priceChanged());
      await settle(s.f);
      expect(s.f.controller.state.dialog?.kind).assertEqual(PurchaseDialogKind.CONFIRM_PRICE);
      expect(s.f.ports.launched.length).assertEqual(0);
      expect(s.f.env.refetches).assertEqual(0);
      const updated = s.f.env.card;
      expect(TradeJson.fen(updated, 'final_price_fen')).assertEqual(3190);
      expect(TradeJson.text(updated, 'link_id')).assertEqual(NEW_LINK);
      expect(JSON.stringify(updated).includes('rebate')).assertFalse();
      s.flow.updateCard(card(), (_raw: Record<string, Object>): Record<string, Object> => CardPatch.bump(updated));
      s.f.controller.dismissDialog();
      s.buy();
      expect(s.f.opens()[1].request.pathParams['link_id']).assertEqual(NEW_LINK);
    });

    it('landing_no_buy_for_off_shelf_no_price_or_maintenance', 0, async () => {
      for (const state of ['off_shelf', 'price_unavailable', 'maintenance', 'not_launched', 'stale']) {
        const s = new LandingScenario();
        const raw = card();
        if (['maintenance', 'not_launched'].includes(state)) {
          s.f.env.status = state;
        } else if (state === 'stale') {
          s.active = true;
        } else {
          raw['availability'] = state;
        }
        await s.load(page('share', false, raw));
        s.active = state !== 'stale';
        s.buy();
        expect(s.f.opens().length).assertEqual(0);
      }
    });

    it('landing_wrong_id_invalid_route_or_dropped_read_never_opens', 0, async () => {
      for (const invalid of ['', 'x/../../path', 'x?bad', 'x#id', 'x\n', 'x'.repeat(65)]) {
        const s = new LandingScenario(invalid);
        await s.flow.load();
        expect(s.flow.phase).assertEqual('invalid');
        expect(s.f.port.ofOp('getLink').length).assertEqual(0);
      }
      const mismatch = new LandingScenario();
      await mismatch.load(page().replace(LINK, NEW_LINK));
      mismatch.buy();
      expect(mismatch.f.opens().length).assertEqual(0);
      for (const reset of [false, true]) {
        const s = new LandingScenario();
        const task = s.flow.load();
        if (reset) {
          s.flow.resetForSession();
        } else {
          s.flow.leave();
        }
        const read = s.f.port.ofOp('getLink')[0];
        expect(read.cancelled).assertTrue();
        read.ok(page('share', true));
        await task;
        expect(s.flow.card === null).assertTrue();
        expect(s.flow.own).assertFalse();
      }
    });
  });
}
