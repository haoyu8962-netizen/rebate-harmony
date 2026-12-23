import { describe, expect, it } from '@ohos/hypium';
import { RouteSpec } from 'generated';
import { DeepLinkConfig, DeepLinkParser, EntryGuard, GuardDecisionKind, GuardState, InviteRoutes, PathStack,
  RouteDestination, RouteLookup, RouteRequest, RouteSource, RouteTable, StackNavigator } from '../../Index';
import { NativeRouteHosts } from '../main/ets/router/RoutePolicy';

const LINK_DOMAIN: string = 'links.example.test';
const LINKS: DeepLinkConfig = new DeepLinkConfig(['couli'], [LINK_DOMAIN]);
const REGISTERED: RouteLookup = new NativeRouteHosts(InviteRoutes.names()).guard(
  (name: string): RouteSpec | undefined => RouteTable.spec(name));

class LinkStack implements PathStack {
  names: string[] = [];
  params: Object[] = [];

  pushPathByName(name: string, param: Object): void {
    this.names.push(name);
    this.params.push(param);
  }

  clear(): void {
    this.names = [];
    this.params = [];
  }

  removeByName(name: string): void {
    this.params = this.params.filter((_: Object, i: number): boolean => this.names[i] !== name);
    this.names = this.names.filter((n: string): boolean => n !== name);
  }

  getAllPathName(): string[] {
    return this.names.slice();
  }
}

function decisionFor(url: string, bound: boolean = false): GuardDecisionKind {
  const request: RouteRequest | null = DeepLinkParser.parse(url, LINKS);
  if (request === null) {
    throw new Error('expected a well-formed request');
  }
  const user = new GuardState('consented', 'ok', bound ? 'phone_bound' : 'guest', true, '1.0.0', false, false);
  return EntryGuard.decide(request, user, REGISTERED).kind;
}

export default function launchLinksTest(): void {
  describe('LaunchLinks', () => {
    it('invite_https_and_scheme_enter_the_same_guarded_page', 0, () => {
      const url: string = 'https://' + LINK_DOMAIN + '/i/ab23cd';
      const request: RouteRequest | null = DeepLinkParser.parse(url, LINKS);
      expect(request?.params['code']).assertEqual('AB23CD');
      expect(request?.route).assertEqual(InviteRoutes.LINK);
      expect(request?.sourceKind).assertEqual(RouteSource.DEEPLINK);
      expect(decisionFor(url)).assertEqual(GuardDecisionKind.OPEN);
      expect(decisionFor('couli://r/InviteLink?code=AB23CD')).assertEqual(GuardDecisionKind.OPEN);
    });
    it('invites_do_not_accept_unicode_expansion_or_bad_paths', 0, () => {
      for (const value of ['abßcd', 'aı23cd', 'abcd01', 'AB23CD?', 'AB23CD#x', 'ab23cd/', 'ab23%63d']) {
        expect(DeepLinkParser.parse('https://' + LINK_DOMAIN + '/i/' + value, LINKS) === null).assertTrue();
      }
    });
    it('invite_backfill_cannot_be_reached_externally_even_after_phone_binding', 0, () => {
      expect(decisionFor('couli://r/InviteBackfill?source=me', true)).assertEqual(GuardDecisionKind.REJECT);
      expect(decisionFor('https://' + LINK_DOMAIN + '/r/InviteBackfill')).assertEqual(GuardDecisionKind.REJECT);
      const request = RouteRequest.of(InviteRoutes.BACKFILL, RouteSource.IN_APP);
      const user = new GuardState('consented', 'ok', 'phone_bound', true, '1.0.0', false, false);
      expect(EntryGuard.decide(request, user, REGISTERED).kind).assertEqual(GuardDecisionKind.OPEN);
    });
    it('share_link_still_needs_route_availability_and_a_single_id', 0, () => {
      const url: string = 'https://' + LINK_DOMAIN + '/r/LinkLanding?link_id=abc';
      expect(DeepLinkParser.parse(url, LINKS)?.params['link_id']).assertEqual('abc');
      expect(decisionFor(url)).assertEqual(GuardDecisionKind.UPGRADE);
      expect(DeepLinkParser.parse(url + '&link_id=def', LINKS) === null).assertTrue();
      expect(DeepLinkParser.parse(url + '&code=AB23CD', LINKS) === null).assertTrue();
    });
    it('release_accepts_only_its_own_scheme_under_the_route_host', 0, () => {
      // 与 entry/src/release BuildVariant.deepLinkConfig() 相同：没有链接域名。
      const release: DeepLinkConfig = new DeepLinkConfig(['couli'], []);
      expect(DeepLinkParser.parse('couli://r/InviteLink?code=AB23CD', release)?.params['code']).assertEqual('AB23CD');
      expect(DeepLinkParser.parse('COULI://R/Home', release)?.route).assertEqual('Home');
      for (const url of ['couli://auth/taobao?code=c&state=s', 'couli://i/AB23CD', 'couli:///InviteLink?code=AB23CD',
        'couli://r:80/Home', 'couli://user@r/Home', 'couli-debug://r/Home', 'https://' + LINK_DOMAIN + '/i/AB23CD',
        'https://r/Home', 'couli://r/InviteLink?code=AB23CD&code=AB23CE', 'couli://r/InviteLink?code=AB23CD#x']) {
        expect(DeepLinkParser.parse(url, release) === null).assertTrue();
      }
    });
    it('malformed_invite_codes_are_dropped_for_the_scheme_too', 0, () => {
      for (const code of ['ABC', 'O0I1DF', 'AB23CD9', 'AB-23C']) {
        expect(DeepLinkParser.parse('couli://r/InviteLink?code=' + code, LINKS) === null).assertTrue();
      }
      expect(DeepLinkParser.parse('couli://r/InviteLink?code=ab23cd', LINKS) !== null).assertTrue();
    });
    it('second_invite_link_replaces_the_first_page', 0, () => {
      const stack = new LinkStack();
      const navigator = new StackNavigator();
      navigator.attachStack(stack);
      let removed: number = 0;
      navigator.onRemoved(InviteRoutes.LINK, (): void => {
        removed++;
      });
      navigator.push(new RouteDestination('Search'));
      for (const code of ['AB23CD', 'AB23CE']) {
        const params: Record<string, Object> = {};
        params['code'] = code;
        navigator.push(new RouteDestination(InviteRoutes.LINK, params));
      }
      expect(stack.names.join(',')).assertEqual('Search,' + InviteRoutes.LINK);
      expect((stack.params[1] as RouteDestination).params['code']).assertEqual('AB23CE');
      expect(removed).assertEqual(1);
      // 其他页面照旧可以叠。
      navigator.push(new RouteDestination('Search'));
      expect(stack.names.length).assertEqual(3);
    });
    it('unconfigured_or_cross_environment_links_do_not_launch_pages', 0, () => {
      for (const url of ['https://' + LINK_DOMAIN + '/i/AB23CD', 'couli://r/InviteLink?code=AB23CD']) {
        expect(DeepLinkParser.parse(url, DeepLinkConfig.EMPTY) === null).assertTrue();
        expect(DeepLinkParser.parse(url, new DeepLinkConfig(['couli-debug'], ['stg.example.test'])) === null)
          .assertTrue();
      }
    });
  });
}
