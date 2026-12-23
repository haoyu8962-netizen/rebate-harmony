// HM-16 页面配置与归属。网络经本地测试替身，时间由用例推进。
import { describe, expect, it } from '@ohos/hypium';
import {
  ApiClientHomeContractPort, HomeAction, RouteTargetAllowlist, SlotReader, SlotRules, SlotSnapshot, TransportRequest,
  TransportResponse
} from '../../Index';
import { ManualTimer, T0 } from './HomeIntegration.test';
import { envelope, Rig } from './NetworkTestRig';

const DIGEST: string = '25'.repeat(32);
const ICON: string = '{"url":"https://assets.example/' + DIGEST + '.png","sha256":"' + DIGEST + '"}';
const DAY: string = '2026-10-10T10:00:';
const ME: string = '"id":"more_services","type":"icon_grid","version":2,';
const SEARCH: string = '"id":"search_top","type":"banner","version":3,';

function makeRules(): SlotRules {
  return new SlotRules('1.0.0', (): RouteTargetAllowlist => new RouteTargetAllowlist([], ['https://app.example']));
}

function grid(rows: string, extra: string = ''): string {
  return '{"version":17,"page_key":"me","sections":[{' + ME + extra +
    '"data_source":{"kind":"static","items":[' + rows + ']}}]}';
}

function service(route: string, extra: string = ''): string {
  return '{"title":"入口","icon":' + ICON + ',' + extra + '"action":{"route":"' + route + '"}}';
}

function banner(rows: string): string {
  return '{"version":12,"page_key":"search","sections":[{' + SEARCH +
    '"data_source":{"kind":"static","items":[' + rows + ']}}]}';
}

function parse(text: string): Record<string, Object> {
  return JSON.parse(text) as Record<string, Object>;
}

function action(route: string, text: string): HomeAction {
  return new HomeAction(route, parse(text), true);
}

class SlotHarness {
  readonly rig: Rig = new Rig();
  readonly timer: ManualTimer = new ManualTimer();
  readonly reader: SlotReader;
  scope: string = 'A';
  snapshot: SlotSnapshot | null = null;
  opened: string = '';
  requests: number = 0;

  constructor(page: string, content: string, cards: string = '{}') {
    this.rig.server.handler = (_r: TransportRequest): Promise<TransportResponse> => {
      this.requests++;
      return Promise.resolve(envelope(0, this.requests === 1 ? content : cards));
    };
    this.reader = new SlotReader(page, new ApiClientHomeContractPort(() => this.rig.client), makeRules(),
      (): string => this.scope, (): number => this.timer.now, this.timer);
    this.reader.open = (target: HomeAction): void => {
      this.opened = target.route;
    };
  }

  async start(): Promise<void> {
    await this.reader.load((value: SlotSnapshot | null): void => {
      this.snapshot = value;
    });
  }
}

export default function operationSlotsTest() {
  describe('OperationSlots', () => {
    it('slots_forbid_external_or_core_actions_and_validate_route_params', 0, () => {
      const rules = makeRules();
      for (const route of ['Wallet', 'OrderDetail', 'Withdraw', 'Settings', 'PrivacyCenter', 'AuthManage',
        'InviteLink', 'ExternalPage', 'Missing', 'ProductShare']) {
        expect(rules.allowed(action(route, '{}'))).assertFalse();
      }
      expect(rules.allowed(action('Help', '{"x":"1"}'))).assertFalse();
      expect(rules.allowed(action('Help', '{"article_id":"a"}'))).assertTrue();
      expect(rules.allowed(action('WebPage', '{"url":"https://app.example/page"}'))).assertTrue();
      expect(rules.allowed(action('WebPage', '{"url":"https://app.example.attacker.test/page"}'))).assertFalse();
      expect(rules.allowed(action('WebPage', '{"url":"http://app.example/page"}'))).assertFalse();
    });
    it('slots_bad_rows_do_not_drop_valid_siblings_and_do_not_reorder', 0, () => {
      const rules = makeRules();
      let errors = 0;
      rules.report = (_p: string, _k: string, _r: string, _s: number, _v: number): void => {
        errors++;
      };
      const rows = [service('Help'), service('Settings'), service('ExternalPage'), service('Search'),
        service('Help').replace(DIGEST, 'a'.repeat(64)), service('Help', '"end_at":"bad",')];
      const result = rules.decode('me', parse(grid(rows.join(','))), T0);
      expect(result?.items.length).assertEqual(2);
      expect(result?.items[0].action.route).assertEqual('Help');
      expect(result?.items[1].action.route).assertEqual('Search');
      expect(errors).assertEqual(1);
    });
    it('slots_empty_unsupported_version_and_malformed_pages_fall_back', 0, () => {
      const rules = makeRules();
      const row = service('Help');
      const many: string[] = [];
      for (let i = 0; i < 13; i++) {
        many.push(row);
      }
      for (const text of [grid(''), '{}', grid(many.join(',')), grid(row, '"props":{"columns":5},'),
        grid(row, '"min_app_version":{"harmony":"1.0.1"},'), grid(row, '"min_app_version":{"ios":"1.0.0"},'),
        grid(row, '"start_at":"' + DAY + '01+08:00",'), grid(row, '"end_at":"' + DAY + '00+08:00",'),
        grid(row, '"end_at":"2027-02-29T00:00:00+08:00",'), grid(row).replace('more_services', 'other')]) {
        expect(rules.decode('me', parse(text), T0) === null).assertTrue();
      }
      expect(rules.decode('search', parse(grid(row)), T0) === null).assertTrue();
    });
    it('slots_expiring_badge_and_entry_and_stale_click', 0, async () => {
      const row = service('Help', '"badge":{"kind":"text","text":"新","expire_at":"' + DAY +
        '01+08:00"},"end_at":"' + DAY + '02+08:00",');
      const f = new SlotHarness('me', grid(row));
      await f.start();
      const initial = f.snapshot as SlotSnapshot;
      expect(initial.content.items[0].badge?.text).assertEqual('新');
      const target = initial.content.items[0].action;
      f.timer.advance(1000);
      expect(f.snapshot?.content.items[0].badge === null).assertTrue();
      expect(f.reader.tap(initial, target)).assertFalse();
      expect(f.reader.tap(f.snapshot, target)).assertTrue();
      expect(f.opened).assertEqual('Help');
      f.timer.advance(1000);
      expect(f.snapshot === null).assertTrue();
      expect(f.reader.tap(initial, target)).assertFalse();
    });
    it('slots_no_network_in_basic_mode_and_no_cross_account_tap', 0, async () => {
      const f = new SlotHarness('me', grid(service('Help')));
      f.scope = '';
      await f.start();
      expect(f.requests).assertEqual(0);
      f.scope = 'A';
      await f.start();
      const initial = f.snapshot as SlotSnapshot;
      f.scope = 'B';
      expect(f.reader.tap(initial, initial.content.items[0].action)).assertFalse();
      expect(f.opened).assertEqual('');
      f.reader.clear();
    });
    it('slots_search_top_banner_in_app_only_and_no_injected_code', 0, () => {
      const safe = '{"image":"https://assets.example/p.png","action":{"route":"Help"}}';
      const items = [safe, safe.replace('https:', 'http:'), safe.replace('Help', 'ExternalPage'),
        safe.replace('"Help"', '"Help","scheme":"a:"'), safe.replace('"Help"', '"Help","params":{"x":null}')];
      const result = makeRules().decode('search', parse(banner(items.join(','))), T0);
      expect(result?.items.length).assertEqual(1);
      expect(result?.items[0].action.route).assertEqual('Help');
    });
    it('slots_product_pool_distinct_from_organic_results_and_expiration_wins', 0, async () => {
      const page = '{"version":2,"page_key":"search","sections":[{"id":"search_top","version":1,' +
        '"type":"product_scroll","end_at":"' + DAY + '03+08:00","props":{"more_action":{"route":"Settings"}},' +
        '"data_source":{"kind":"product_pool","pool_id":"pool","limit":2}}]}';
      const card = '{"title":"X","platform":"jd","product_key":"sku-X"}';
      const f = new SlotHarness('search', page, '{"items":[' + [card, card, 'null', card.replace('sku-X', 'sku-Y'),
        card.replace('sku-X', 'sku-Z')].join(',') + ']}');
      await f.start();
      expect(f.requests).assertEqual(2);
      expect(f.rig.server.received[1].url.includes('/v1/pages/search/sections/search_top/items')).assertTrue();
      const view = f.snapshot as SlotSnapshot;
      expect(view.content.more === null).assertTrue();
      expect(view.content.products.length).assertEqual(2);
      const product = view.content.products[1];
      expect(product['product_key']).assertEqual('sku-Y');
      expect(f.reader.canOpenProduct(view, product)).assertTrue();
      expect(f.reader.canOpenProduct(view, parse(card))).assertFalse();
      f.timer.advance(3000);
      expect(f.reader.canOpenProduct(view, product)).assertFalse();
      expect(f.snapshot === null).assertTrue();
    });
  });
}
