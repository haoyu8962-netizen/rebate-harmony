import { describe, expect, it } from '@ohos/hypium';
import { ApiRequest, ApiResult, BridgeHandlers, BridgeJson, ClientEvent, ClientUsage, HomeAction, HomeController,
  HomeDeps, HomeIdentity, HomeLevel, HomeTap, SearchApiPort, SearchController } from '../../Index';
import { VisibleCards } from '../main/ets/clientcore/VisibleCards';
import { HomeFixture, ManualTimer } from './HomeIntegration.test';

class UserActions {
  readonly events: ClientEvent[] = [];
  stack: string[] = ['Home'];
  reads: number = 0;
  readonly usage = new ClientUsage((event: ClientEvent): boolean => {
    this.events.push(event);
    return true;
  });
  constructor() {
    this.usage.attach((): string[] => {
      this.reads++;
      return this.stack;
    });
    this.usage.foreground(true);
  }

  allow(): void {
    this.usage.privacy(true);
    this.usage.deviceReady();
    this.events.length = 0;
  }

  show(name: string): void {
    this.stack = [name];
    this.usage.shown();
    this.events.length = 0;
  }
}

class SearchPort implements SearchApiPort {
  request(_req: ApiRequest): Promise<ApiResult> {
    return Promise.resolve(ApiResult.rejected('test'));
  }
  cancelOwned(_owner: () => boolean): number {
    return 0;
  }
}

export default function cardUsageTest(): void {
  describe('CardUsage', () => {
    it('card_uses_continuous_half_visible_and_500ms_with_stay_dedup', 0, () => {
      const clock = new ManualTimer();
      const events: string[] = [];
      const seen = new VisibleCards((): number => clock.now, (ms: number, run: () => void): number =>
        clock.schedule(ms, run), (id: number): void => clock.cancel(id), (spm: string): boolean => {
        events.push(spm);
        return true;
      });
      seen.visibility(true, false);
      seen.area('a', 'agent.order_status.1', 0.49);
      clock.advance(500);
      seen.area('a', 'agent.order_status.1', 0.5);
      clock.advance(499);
      expect(events.length).assertEqual(0);
      seen.area('a', 'agent.order_status.1', 0.4);
      seen.area('a', 'agent.order_status.1', 1);
      clock.advance(499);
      expect(events.length).assertEqual(0);
      clock.advance(1);
      expect(events.join()).assertEqual('agent.order_status.1');
      seen.reset(false);
      seen.area('a', 'agent.order_status.1', 0.5);
      clock.advance(500);
      expect(events.length).assertEqual(1);
      seen.visibility(false, false);
      clock.advance(500);
      seen.visibility(true, false);
      clock.advance(500);
      expect(events.length).assertEqual(2);
    });
    it('card_overlay_cancels_pending_and_late_callbacks_do_not_cross_session', 0, () => {
      const clock = new ManualTimer();
      const actions: string[] = [];
      const seen = new VisibleCards((): number => clock.now, (ms: number, run: () => void): number =>
        clock.schedule(ms, run), (_id: number): void => {}, (spm: string): boolean => {
        actions.push(spm);
        return true;
      });
      seen.visibility(true, false);
      seen.area('m1:c1', 'agent.rebate_quote.1', 1);
      clock.advance(250);
      seen.visibility(true, true);
      clock.advance(500);
      seen.visibility(true, false);
      clock.advance(499);
      expect(actions.length).assertEqual(0);
      seen.reset(true);
      clock.advance(1);
      expect(actions.length).assertEqual(0);
      seen.area('m2:c1', 'agent.rebate_quote.1', 1);
      clock.advance(500);
      expect(actions.length).assertEqual(1);
    });
    it('home_render_ticket_interaction_and_click_do_not_include_action_params', 0, () => {
      const f = new HomeFixture();
      const user = new UserActions();
      user.allow();
      const deps = new HomeDeps(f.identity, (): string => f.identity.key, f.lkg, f.local, f.gate);
      deps.clock = (): number => f.timer.now;
      deps.timer = f.timer;
      deps.screenVisible = (): boolean => true;
      deps.interaction = (slot: string, click: boolean): boolean => user.usage.home(slot, click);
      const controller = new HomeController(deps);
      const snap = controller.snapshot();
      const params: Record<string, Object> = {};
      params['q'] = 'private-query';
      const action = new HomeAction('Search', params, true);
      const tap = new HomeTap(snap.owner, snap.renderSerial, 'featured', 3, action);
      controller.exposure(tap, 0.99);
      controller.exposure(tap, 0.8);
      f.timer.advance(500);
      controller.open(tap);
      expect(user.events.length).assertEqual(2);
      expect(user.events[0].name).assertEqual('exposure');
      expect(user.events[1].name).assertEqual('click');
      expect(user.events[0].spm).assertEqual('home.featured.3');
      expect(user.events[1].fields.size).assertEqual(0);
      controller.exposure(new HomeTap(snap.owner, snap.renderSerial + 1, 'changed', 1, action), 1);
      controller.exposure(new HomeTap(snap.owner, snap.renderSerial, 'other', 4, action), 1);
      controller.dispose();
      f.timer.advance(1000);
      controller.open(tap);
      expect(user.events.length).assertEqual(2);
    });
    it('home_basic_or_preview_never_tracks', 0, () => {
      for (const preview of [false, true]) {
        const f = new HomeFixture();
        if (!preview) {
          f.identity = new HomeIdentity('test', HomeLevel.BASIC, null, 's1');
        }
        const deps = new HomeDeps(f.identity, (): string => f.identity.key, f.lkg, f.local, f.gate);
        deps.preview = preview;
        deps.screenVisible = (): boolean => true;
        deps.clock = (): number => f.timer.now;
        deps.timer = f.timer;
        let events = 0;
        deps.interaction = (_slot: string, _click: boolean): boolean => {
          events++;
          return true;
        };
        const c = new HomeController(deps);
        const snap = c.snapshot();
        const tap = new HomeTap(snap.owner, snap.renderSerial, 'section', 1, new HomeAction('Search', {}, false));
        c.exposure(tap, 1);
        f.timer.advance(500);
        c.open(tap);
        expect(events).assertEqual(0);
      }
    });
    it('actions_no_stack_access_before_consent_or_after_revocation_or_background', 0, () => {
      const user = new UserActions();
      expect(user.usage.home('home.deck.1', false)).assertFalse();
      expect(user.usage.search()).assertFalse();
      expect(user.reads).assertEqual(0);
      user.allow();
      user.show('AgentChat');
      expect(user.usage.agent('agent.claim_draft.1', false)).assertTrue();
      expect(user.usage.agent('agent.claim_draft.1', true)).assertTrue();
      expect(user.events[0].fields.size).assertEqual(0);
      const reads = user.reads;
      user.usage.foreground(false);
      expect(user.usage.agent('agent.claim_draft.1', true)).assertFalse();
      user.usage.privacy(false);
      user.usage.foreground(true);
      expect(user.usage.agent('agent.claim_draft.1', false)).assertFalse();
      expect(user.reads).assertEqual(reads);
    });
    it('search_only_valid_keyword_submission_records_no_keyword_or_sort_or_page', 0, () => {
      const user = new UserActions();
      user.allow();
      user.show('Search');
      const status: Record<string, Object> = {};
      const on: Record<string, Object> = {};
      on['taobao'] = 'on';
      status['current'] = on;
      const c = new SearchController(new SearchPort(), (): Record<string, Object> => status);
      c.onSubmit = (): void => {
        user.usage.search();
      };
      c.open(null, 'taobao');
      expect(c.submit('  ')).assertFalse();
      expect(c.submit('test private keyword')).assertTrue();
      c.selectSort('sales_desc');
      c.leave();
      expect(c.submit('late')).assertFalse();
      expect(user.events.length).assertEqual(1);
      expect(user.events[0].spm).assertEqual('search.input.1');
      expect(user.events[0].fields.size).assertEqual(0);
    });
    it('conversion_requires_the_actual_visible_h5_route', 0, () => {
      const user = new UserActions();
      user.allow();
      expect(user.usage.converted('Home')).assertFalse();
      user.show('Rules');
      expect(user.usage.converted('Rules')).assertTrue();
      expect(user.usage.converted('Messages')).assertFalse();
      user.stack = ['Home'];
      expect(user.usage.converted('Rules')).assertFalse();
      expect(user.events.length).assertEqual(1);
      expect(user.events[0].name).assertEqual('convert');
      expect(user.events[0].fields.size).assertEqual(0);
    });
    it('bridge_tracking_rejects_url_identifiers_and_free_text_in_labels', 0, () => {
      const args: BridgeJson = {};
      const props: BridgeJson = {};
      args['name'] = 'click';
      args['props'] = props;
      for (const bad of ['https://invalid.example/?token=secret', 'www.example.org', 'free text',
        'home.p13800123456.1', 'home.query;drop', 'home.url?token=secret.1']) {
        props['page'] = bad;
        props['spm'] = bad;
        const event = BridgeHandlers.eventOf('Rules', args);
        expect(event?.page).assertEqual('Rules');
        expect(event?.spm === null).assertTrue();
      }
      props['page'] = 'Rules';
      props['spm'] = 'rules.rebates.1';
      expect(BridgeHandlers.eventOf('Rules', args)?.spm).assertEqual('rules.rebates.1');
    });
  });
}
