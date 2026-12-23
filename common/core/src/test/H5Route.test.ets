import { describe, expect, it } from '@ohos/hypium';
import { H5Route, RouteDestination } from '../../Index';

const ROOT: string = 'https://h5.test.example';
const RELEASE: string = '{"version":"gray-107"}';

function plan(name: string, params: Record<string, Object> = {}, base: string = ROOT, flags: string = '{}',
  trusted: string[] = [ROOT], release: string = RELEASE, version: string = '1.0.0'): H5Route {
  const dest = new RouteDestination(name, params);
  return H5Route.resolve(name, dest, version, (key: string): string | null => {
    if (key === 'h5_base_url') {
      return JSON.stringify(base);
    }
    return key === 'h5_release' ? release : '{"flags":' + flags + '}';
  }, trusted);
}

export default function h5RouteTest() {
  describe('H5Route', () => {
    it('h5_each_released_business_page_uses_generated_path', 0, () => {
      const pages: string[] = ['FindOrder', 'Ledger', 'Messages', 'InviteShare', 'Rules', 'Help', 'Notice', 'Agreement'];
      const paths: string[] = ['/find-order', '/ledger', '/messages', '/invite', '/rules', '/help', '/notice', '/agreement'];
      for (let i = 0; i < pages.length; i++) {
        expect(H5Route.matches(pages[i])).assertTrue();
        expect(plan(pages[i]).url).assertEqual(ROOT + paths[i]);
      }
    });
    it('h5_query_values_do_not_escape_the_selected_document', 0, () => {
      const params: Record<string, Object> = {};
      params['article_id'] = 'A 1&title=甲?#/=%';
      const suffix: string = '?article_id=A%201%26title%3D%E7%94%B2%3F%23%2F%3D%25';
      expect(plan('Help', params).url).assertEqual(ROOT + '/help' + suffix);
      expect(plan('Notice', params).url).assertEqual(ROOT + '/notice' + suffix);
      expect(plan('Ledger', params).url).assertEqual('');
      params['article_id'] = '';
      expect(plan('Notice', params).url).assertEqual('');
    });
    it('h5_agreement_preserves_explicit_positive_integer_and_type', 0, () => {
      const params: Record<string, Object> = {};
      params['type'] = 'sdk_list';
      params['version'] = 3;
      expect(plan('Agreement', params).url).assertEqual(ROOT + '/agreement?type=sdk_list&version=3');
      params['version'] = '3';
      expect(plan('Agreement', params).url).assertEqual('');
      params['version'] = 0;
      expect(plan('Agreement', params).url).assertEqual('');
      params['version'] = 1;
      params['type'] = 'other';
      expect(plan('Agreement', params).url).assertEqual('');
    });
    it('h5_base_requires_trusted_https_without_query_or_ambiguous_segments', 0, () => {
      for (const base of ['http://h5.test.example', 'https://h5.test.example.evil', ROOT + '?path=',
        ROOT + '/#x', ROOT + '/p/../q', ROOT + '/%2e', ROOT + '//x', ROOT + '@bad.example']) {
        expect(plan('Rules', {}, base).url).assertEqual('');
      }
      expect(plan('Ledger', {}, ROOT, '{}', []).url).assertEqual('');
      expect(plan('Ledger', {}, ROOT, '{}', [ROOT]).url).assertEqual(ROOT + '/ledger');
    });
    it('h5_gray_release_preserves_deployment_prefix_and_rejects_missing_version', 0, () => {
      const result = plan('Ledger', {}, ROOT + '/channel-3/dist/');
      expect(result.release).assertEqual('gray-107');
      expect(result.stillTrusted([ROOT])).assertTrue();
      expect(result.stillTrusted(['https://new.example'])).assertFalse();
      expect(plan('Help', {}, ROOT + '/v1.2.3').url).assertEqual(ROOT + '/v1.2.3/help');
      expect(result.url).assertEqual(ROOT + '/channel-3/dist/ledger');
      expect(plan('Ledger', {}, ROOT, '{}', [ROOT], '{}').url).assertEqual('');
      expect(plan('Ledger', {}, ROOT, '{}', [ROOT], 'not-json').url).assertEqual('');
    });
    it('h5_maintenance_never_builds_a_url', 0, () => {
      for (const flags of ['{"h5.enabled":false}', '{"h5.route.FindOrder.enabled":false}',
        '{"h5.route.find-order.enabled":false}', '{"h5.route.find_order.enabled":false}']) {
        const result = plan('FindOrder', {}, ROOT, flags);
        expect(result.maintenance).assertTrue();
        expect(result.url).assertEqual('');
      }
      expect(plan('Ledger', {}, ROOT, '{"h5.route.help.enabled":false}').url).assertEqual(ROOT + '/ledger');
    });
    it('h5_never_activates_unpublished_native_or_mismatched_routes', 0, () => {
      for (const page of ['Earnings', 'WebPage', 'Home', 'unknown']) {
        expect(plan(page).url).assertEqual('');
      }
      expect(plan('Messages', {}, ROOT, '{}', [ROOT], RELEASE, '0.9.0').url).assertEqual('');
      expect(H5Route.resolve('Help', new RouteDestination('Messages'), '1.0.0',
        (_key: string): string | null => JSON.stringify(ROOT), [ROOT]).url).assertEqual('');
    });
  });
}
