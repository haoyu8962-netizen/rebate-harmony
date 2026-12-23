import { describe, expect, it } from '@ohos/hypium';
import {
  BridgeJson, ExternalNavDecision, ExternalNavFrame, ExternalNavHooks, ExternalNavPolicy, ExternalPageNavigator,
  ExternalProduct, ExternalUnionOutcome
} from '../../Index';
import { HeldPort } from './OpenPurchaseIntegration.test';
import { flush } from './NetworkTestRig';

const URL: string = 'https://item.example.test/item?x=1';
const RULES: string = '{"version":"ext1","rules":[{"platform":"taobao","category":"union_host",' +
  '"hosts":["example.test"],"path_patterns":[]},{"platform":"taobao","category":"product",' +
  '"hosts":["item.example.test"],"path_patterns":["^/item$"]}]}';
const SINGLE: string = '{"results":[{"card":{"platform":"taobao","product_key":"tb:example","item_ref":"ref",' +
  '"link_id":"never-used","availability":"ok"}}]}';

export default function externalProductTest(): void {
  describe('ExternalProduct', () => {
    it('external_return_parses_without_fragment_or_auto_purchase', 0, async () => {
      const api = new HeldPort();
      const reader = new ExternalProduct(api, (): boolean => true, (): void => {});
      let shown = '';
      const ready = reader.resolve(URL + '#secret', 'taobao', (params: BridgeJson): boolean => {
        shown = JSON.stringify(params);
        return true;
      });
      const parse = api.ofOp('parseInput')[0];
      expect(parse.request.body).assertEqual('{"text":"' + URL + '","scene":"search"}');
      parse.ok(SINGLE);
      expect(await ready).assertTrue();
      expect(shown).assertEqual('{"platform":"taobao","product_key":"tb:example","item_ref":"ref"}');
      expect(api.ofOp('openLink').length + api.ofOp('convertLink').length).assertEqual(0);
    });

    it('external_return_wrong_platform_multiple_or_unavailable_never_navigates', 0, async () => {
      for (const value of [SINGLE.replace('taobao', 'pdd'), SINGLE.replace('ok', 'off_shelf'),
        '{"results":[{"error_code":30132}]}', SINGLE.replace('[', '[{"error_code":30141},')]) {
        const api = new HeldPort();
        const reader = new ExternalProduct(api, (): boolean => true, (): void => {});
        const job = reader.resolve(URL, 'taobao', (_params: BridgeJson): boolean => true);
        api.ofOp('parseInput')[0].ok(value);
        expect(await job).assertFalse();
      }
    });

    it('external_return_guard_changes_supersede_old_navigation', 0, async () => {
      const api = new HeldPort();
      let active = true;
      const reader = new ExternalProduct(api, (): boolean => active, (): void => {});
      let count = 0;
      const open = (_params: BridgeJson): boolean => ++count > 0;
      const first = reader.resolve(URL, 'taobao', open);
      const second = reader.resolve(URL, 'taobao', open);
      const calls = api.ofOp('parseInput');
      expect(calls[0].cancelled).assertTrue();
      calls[0].ok(SINGLE);
      expect(await first === null).assertTrue();
      active = false;
      calls[1].ok(SINGLE);
      expect(await second === null).assertTrue();
      expect(count).assertEqual(0);
      expect(await reader.resolve(URL, 'taobao', open)).assertFalse();
    });

    it('external_return_inline_update_takes_precedence', 0, async () => {
      const api = new HeldPort();
      let updates = 0;
      const reader = new ExternalProduct(api, (): boolean => true, (): void => { updates++; });
      const job = reader.resolve(URL, 'taobao', (_params: BridgeJson): boolean => true);
      api.ofOp('parseInput')[0].ok('{"results":[{"error_code":10405}]}');
      expect(await job === null).assertTrue();
      expect(updates).assertEqual(1);
    });

    it('external_return_block_is_immediate_telemetry_waits_for_real_result', 0, async () => {
      const hooks = new ExternalNavHooks();
      const nav = new ExternalPageNavigator(new ExternalNavPolicy(RULES), (): string => RULES, hooks);
      hooks.productIntercept = (): boolean => true;
      let events = '';
      hooks.unionHost = (_d: ExternalNavDecision, _f: string, outcome: string): void => { events += outcome; };
      let target = '';
      hooks.resolveProduct = (url: string, platform: string): Promise<boolean | null> => {
        target = platform + ':' + url;
        return Promise.resolve(false);
      };
      expect(nav.navigate(URL + '#private', ExternalNavFrame.MAIN).cancel).assertTrue();
      expect(target).assertEqual('taobao:' + URL);
      expect(events).assertEqual('');
      await flush();
      expect(events).assertEqual(ExternalUnionOutcome.PARSE_FAILED);
    });
  });
}
