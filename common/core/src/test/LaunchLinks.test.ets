import { describe, expect, it } from '@ohos/hypium';
import { RouteSpec } from 'generated';
import { DeepLinkConfig, DeepLinkParser, EntryGuard, GuardDecisionKind, GuardState, InviteRoutes, RouteLookup,
  RouteRequest, RouteSource, RouteTable } from '../../Index';
import { NativeRouteHosts } from '../main/ets/router/RoutePolicy';

const LINK_DOMAIN: string = 'links.example.test';
const LINKS: DeepLinkConfig = new DeepLinkConfig(['couli'], [LINK_DOMAIN]);
const REGISTERED: RouteLookup = new NativeRouteHosts(InviteRoutes.names()).guard(
  (name: string): RouteSpec | undefined => RouteTable.spec(name));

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
    it('unconfigured_or_cross_environment_links_do_not_launch_pages', 0, () => {
      for (const url of ['https://' + LINK_DOMAIN + '/i/AB23CD', 'couli://r/InviteLink?code=AB23CD']) {
        expect(DeepLinkParser.parse(url, DeepLinkConfig.EMPTY) === null).assertTrue();
        expect(DeepLinkParser.parse(url, new DeepLinkConfig(['couli-debug'], ['stg.example.test'])) === null)
          .assertTrue();
      }
    });
  });
}
