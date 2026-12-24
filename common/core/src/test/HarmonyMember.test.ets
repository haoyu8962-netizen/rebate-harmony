// HM-08 走正式请求管线 + 本机传输替身，不连接真实服务。
import { ApiOperation, ApiOperations } from 'generated';
import { describe, expect, it } from '@ohos/hypium';
import {
  AgreementText, ApiClientMePort, DeepLinkConfig, DeepLinkParser, InviteBackfill, InviteLinkDecision, InviteOptions, MeTabController, LaborAgreementController, LaborRemote, MeSettingsRemote,
  MeLocalStore, MePrivacyReader, MeGridGroups, MeRecord, MeView, OrderPageLinks, OrderListEntries, OrderDetailActions, TransportRequest, WalletDeps
} from '../../Index';
import { envelope, header } from './NetworkTestRig';
import { MeFixture, NOW, meJson } from './MeIntegration.test';
import { settle, WalletFixture } from './WalletIntegration.test';

const STATUS: string = '/v1/me/labor-agreement';
const SIGN: string = STATUS + '/sign';
const META: string = '/v1/agreements/labor_agreement';
const ARTICLE: string = '/v1/articles/a-2';
function readOperation(planned: boolean, scopes: string[] = ['full']): ApiOperation {
  return new ApiOperation('getPrivacySettings', 'GET', '/v1/me/privacy-settings', 'login',
    false, false, null, [], scopes, 'not_marked', planned);
}

const PREFS: string = '/v1/me/notification-settings';
const SHA: string = 'ab'.repeat(32);
const RAW: string = '{"type":"doc","content":[{"type":"paragraph","content":[{"type":"text","text":"Read all"}]}]}';

function yes(): boolean {
  return true;
}

function member(f: WalletFixture): MeSettingsRemote {
  const start = f.scope();
  return new MeSettingsRemote(new ApiClientMePort(f.rig.client), (): boolean => f.scope() === start);
}

function installLabor(f: WalletFixture, needed: boolean = true, raw: string = RAW): LaborAgreementController {
  f.reply(STATUS, (_: TransportRequest) => envelope(0, '{"version":3,"text_sha256":"' + SHA
    + '","text_url":"https://example.invalid/never-open","need_sign":' + String(needed)
    + ',"signed_version":' + (needed ? 'null' : '2') + '}'));
  f.reply(META, (_: TransportRequest) => envelope(0, '{"type":"labor_agreement","version":3,"text_sha256":"'
    + SHA + '","article_id":"a-2","article_version":7}'));
  f.reply(ARTICLE, (_: TransportRequest) => envelope(0, '{"article_id":"a-2","version":7,"category":"agreement","body":'
    + JSON.stringify(raw) + '}'));
  const d: WalletDeps = f.deps();
  d.labor = (owner: () => boolean): LaborRemote =>
    new LaborRemote(d.api, owner, yes, yes, (body: string): string => body === RAW ? SHA : '');
  return new LaborAgreementController(d);
}

async function ready(page: LaborAgreementController): Promise<void> {
  page.load();
  await settle();
  await settle();
  await settle();
}

const BIND: string = '/v1/me/inviter';
const UNREAD: string = '/v1/messages/unread-count';

function eligible(f: MeFixture): void {
  f.reply('/v1/me', (_: TransportRequest) => envelope(0, meJson('{"user_id":"user-A","inviter_bound":false,'
    + '"invite_backfill":{"eligible":true,"deadline_at":"2026-10-11T12:00:00+08:00"}}')));
}

export default function harmonyMemberTest() {
  describe('HarmonyMember', () => {
    it('invite_eligibility_prevents_self_invalid_duplicate_and_stale_confirmation', 0, async () => {
      const f = new MeFixture();
      eligible(f);
      const page = new InviteBackfill(f.deps(), (): number => NOW);
      expect(await page.load()).assertTrue();
      page.edit('K7M3QX');
      expect(await page.submit(page.value)).assertFalse();
      expect(page.error).assertEqual('error.30403');
      page.edit('O10000');
      expect(await page.submit(page.value)).assertFalse();
      expect(f.count(BIND)).assertEqual(0);
      page.edit(' ａｂ２３　ＣＤ  ');
      expect(await page.submit('AB23CD')).assertFalse();
      f.reply(BIND, (_: TransportRequest) => envelope(0, '{}'));
      const request = page.submit(page.value);
      expect(await page.submit(page.value)).assertFalse();
      expect(await request).assertTrue();
      expect(f.count(BIND)).assertEqual(1);
      expect(f.last(BIND).body).assertEqual('{"invite_code":"AB23CD"}');
      expect(header(f.last(BIND), 'Idempotency-Key') !== undefined).assertTrue();
      expect(header(f.last(BIND), 'X-Sign') !== undefined).assertTrue();
      expect(page.value).assertEqual('');
      expect(f.session.snapshotFor('user-A')?.['inviter_bound']).assertEqual(true);
      expect(page.canSubmit).assertFalse();
      page.leave();
    });
    it('invite_link_member_goes_home_when_backfill_is_not_possible', 0, async () => {
      const f = new MeFixture();
      const open = '"invite_backfill":{"eligible":true,"deadline_at":"2026-10-11T12:00:00+08:00"}';
      const cases: string[][] = [
        ['{"user_id":"user-A","inviter_bound":false,' + open + '}', InviteLinkDecision.INVITE_BACKFILL],
        ['{"user_id":"user-A","inviter_bound":true,' + open + '}', InviteLinkDecision.HOME],
        ['{"user_id":"user-A","inviter_bound":false,"invite_backfill":{"eligible":false,"deadline_at":null}}',
          InviteLinkDecision.HOME],
        ['{"user_id":"user-A","inviter_bound":false,"invite_backfill":{"eligible":true,"deadline_at":"2020-01-01T00:00:00+08:00"}}',
          InviteLinkDecision.HOME],
        ['{"user_id":"user-A","phone_bound":false,"inviter_bound":false,"invite_backfill":{"eligible":false,"deadline_at":null}}',
          InviteLinkDecision.HOME],
        // 服务端说可补填、只差绑手机：留在本页给出原因。
        ['{"user_id":"user-A","phone_bound":false,"inviter_bound":false,' + open + '}', 'null']
      ];
      for (const item of cases) {
        f.reply('/v1/me', (_: TransportRequest) => envelope(0, meJson(item[0])));
        const page = new InviteBackfill(f.deps(), (): number => NOW);
        expect(page.linkDecision('AB23CD') === null).assertTrue();
        await page.load();
        expect(String(page.linkDecision('AB23CD'))).assertEqual(item[1]);
        page.leave();
        expect(page.linkDecision('AB23CD') === null).assertTrue();
      }
      expect(f.count(BIND)).assertEqual(0);
    });
    it('invite_link_own_code_is_dropped_and_failed_read_stays', 0, async () => {
      const f = new MeFixture();
      eligible(f);
      const page = new InviteBackfill(f.deps(), (): number => NOW);
      expect(await page.load()).assertTrue();
      expect(page.linkDecision('K7M3QX')).assertEqual(InviteLinkDecision.DROP);
      // 还没绑手机也一样：自己的码不提示。
      f.reply('/v1/me', (_: TransportRequest) => envelope(0, meJson('{"user_id":"user-A","phone_bound":false,'
        + '"inviter_bound":false,"invite_backfill":{"eligible":true,"deadline_at":"2026-10-11T12:00:00+08:00"}}')));
      await page.load();
      expect(page.linkDecision('K7M3QX')).assertEqual(InviteLinkDecision.DROP);
      f.reply('/v1/me', (_: TransportRequest) => envelope(50000, '{}'));
      expect(await page.load()).assertFalse();
      expect(page.linkDecision('AB23CD') === null).assertTrue();
      page.leave();
    });
    it('invite_deadline_checked_at_submit_and_account_on_reply', 0, async () => {
      const f = new MeFixture();
      eligible(f);
      let now = NOW;
      const page = new InviteBackfill(f.deps(), (): number => now);
      expect(await page.load()).assertTrue();
      page.edit('AB23CD');
      now = Date.parse('2026-10-11T12:00:00+08:00');
      expect(await page.submit(page.value)).assertFalse();
      expect(page.error).assertEqual('error.30404');
      expect(f.count(BIND)).assertEqual(0);
      now = NOW;
      f.reply(BIND, (_: TransportRequest) => null);
      const pending = page.submit(page.value);
      await settle();
      f.switchAccount('user-B');
      f.held[0].resolve(envelope(0, '{}'));
      expect(await pending).assertFalse();
      expect(page.done).assertFalse();
      expect(page.value).assertEqual('');
      expect(f.session.snapshotFor('user-B') === null).assertTrue();
    });
    it('invite_rejected_when_me_account_mismatches_or_already_bound', 0, async () => {
      const f = new MeFixture();
      const page = new InviteBackfill(f.deps(), (): number => NOW);
      expect(await page.load()).assertFalse();
      f.reply('/v1/me', (_: TransportRequest) => envelope(0, meJson('{"user_id":"user-A"}')));
      expect(await page.load()).assertFalse();
      expect(page.error).assertEqual('error.30402');
      expect(f.count(BIND)).assertEqual(0);
      page.leave();
    });
    it('invite_verified_link_only_code_and_no_arbitrary_authority', 0, () => {
      const config = new DeepLinkConfig([], ['share.example.test']);
      const uri = 'https://share.example.test/i/ab23cd';
      expect(DeepLinkParser.parse(uri, config)?.params['code']).assertEqual('AB23CD');
      expect(DeepLinkParser.parse(uri, DeepLinkConfig.EMPTY) === null).assertTrue();
      for (const invalid of [uri + '#x', uri + '?redirect=x', uri + '/login', uri.replace('ab23cd', 'O0I1DF'),
        uri.replace('https:', 'http:'), uri.replace('share.', 'user@share.'), uri.replace('/i/', ':82/i/')]) {
        expect(DeepLinkParser.parse(invalid, config) === null).assertTrue();
      }
    });
    it('invite_reward_fail_closed_positive_integer_only', 0, () => {
      for (const value of [null, '', '[]', '{}', '{"reward_enabled":true}', '{"reward_amount_fen":1000}',
        '{"reward_enabled":false,"reward_amount_fen":1000}', '{"reward_enabled":true,"reward_amount_fen":"999"}',
        '{"reward_enabled":true,"reward_amount_fen":-1}', '{"reward_enabled":true,"reward_amount_fen":1.01}',
        '{"reward_enabled":true,"reward_amount_fen":9999999999999}']) {
        expect(InviteOptions.parse(value).rewardFen === null).assertTrue();
      }
      const data = InviteOptions.parse('{"backfill_hours":48,"reward_enabled":true,"reward_amount_fen":99}');
      expect(data.rewardFen).assertEqual(99);
      expect(data.backfillDays).assertEqual(2);
      expect(InviteOptions.parse('{"backfill_hours":36}').backfillDays === null).assertTrue();
    });
    it('member_unread_refresh_and_account_reset', 0, async () => {
      const f = new MeFixture();
      const d = f.deps();
      d.messagesAvailable = yes;
      const tab = new MeTabController(d);
      f.reply(UNREAD, (_: TransportRequest) => envelope(0, '{"unread_count":7}'));
      tab.load();
      await settle();
      expect(tab.snapshot.unreadCount).assertEqual(7);
      f.reply(UNREAD, (_: TransportRequest) => envelope(0, '{"unread_count":0}'));
      tab.load();
      await settle();
      expect(tab.snapshot.unreadCount).assertEqual(0);
      f.reply(UNREAD, (_: TransportRequest) => null);
      tab.load();
      await settle();
      f.switchAccount('user-B');
      f.held[0].resolve(envelope(0, '{"unread_count":8}'));
      await settle();
      expect(tab.snapshot.unreadCount).assertEqual(0);
    });
    it('current_order_ui_uses_help_preserving_legacy_link_and_other_actions', 0, () => {
      let opened = '';
      const links = new OrderListEntries((route: string, _params: Record<string, Object>): void => {
        opened = OrderPageLinks.target(route);
      });
      links.findOrder();
      expect(opened).assertEqual('Help');
      expect(OrderPageLinks.target(OrderDetailActions.routeOf('claim'))).assertEqual('Help');
      expect(OrderPageLinks.target('OrderDetail')).assertEqual('OrderDetail');
      expect(OrderPageLinks.target('Appeal')).assertEqual('Appeal');
      expect(OrderPageLinks.target('AuthManage')).assertEqual('AuthManage');
      expect(OrderPageLinks.target('Withdraw')).assertEqual('Withdraw');
    });
    it('current_profile_new_routes_only_if_available_and_hide_underage_promotion', 0, () => {
      const routes = ['OrderList', 'FindOrder', 'WithdrawRecords', 'Favorites', 'InviteShare', 'ShareHub', 'Earnings'];
      const adult: MeRecord = {};
      const minor: MeRecord = {};
      minor['invite_blocked_reason'] = 'self_minor';
      const available = (me: MeRecord, flag: boolean): string[] =>
        (MeView.forApp('member', me, false, routes, flag)['grid'] as MeRecord[])
          .map((cell: MeRecord): string => cell['route'] as string)
          .filter((route: string): boolean => route !== null);
      expect(available(adult, true).join(',')).assertEqual('OrderList,WithdrawRecords,ShareHub,InviteShare,Earnings,Favorites');
      expect(available(adult, false).includes('Earnings')).assertFalse();
      expect(available(minor, true).join(',')).assertEqual('OrderList,WithdrawRecords,Favorites');
      const loaded = MeView.forApp('member', adult, false, ['ShareHub'], true);
      const loading = MeView.forApp('member', null, false, ['ShareHub'], true);
      expect(MeGridGroups.visible(loaded, ['promo']).length).assertEqual(1);
      expect(MeGridGroups.visible(loading, ['promo']).length).assertEqual(0);
      loaded['loginPrompt'] = true;
      expect(MeGridGroups.visible(loaded, ['promo']).length).assertEqual(0);
      const guest = MeView.forApp('guest', null, false, routes, true);
      expect((guest['grid'] as MeRecord[]).length).assertEqual(0);
      const none = MeView.forApp('member', null, false, ['FindOrder'], false);
      expect((none['grid'] as MeRecord[]).length).assertEqual(1);
      expect((none['grid'] as MeRecord[])[0]['cs']).assertEqual(true);
    });
    it('privacy_guest_preference_omits_never_changed_and_never_leaks_member_value', 0, () => {
      const store = new MeLocalStore();
      expect(store.guestPreference() === null).assertTrue();
      store.setPersonalization(false, NOW);
      const body = store.guestPreference();
      expect(body?.['off'] === true).assertTrue();
      expect(body?.['switched_at']).assertEqual(new Date(NOW).toISOString());
      store.useMember('A');
      store.setPersonalization(true, NOW + 1);
      expect(store.personalizationOn()).assertTrue();
      store.useMember('');
      expect(store.personalizationOn()).assertFalse();
      expect(store.guestPreference()?.['switched_at']).assertEqual(new Date(NOW).toISOString());
      store.clearDevice();
      expect(store.guestPreference() === null).assertTrue();
    });
    it('privacy_pending_or_restricted_read_does_not_probe_or_replace_login_consent', 0, async () => {
      const ops: ApiOperation[] = [readOperation(true), readOperation(false, ['deletion_only'])];
      for (const op of ops) {
        const f = new WalletFixture();
        const store = new MeLocalStore();
        let scope = 'A';
        const privacy = new MePrivacyReader(new ApiClientMePort(f.rig.client), store, (): string => scope, op);
        await privacy.sync();
        privacy.accepted(true);
        await privacy.sync(true);
        expect(store.personalizationOn()).assertFalse();
        store.setPersonalization(true, NOW);
        await privacy.sync(true);
        expect(store.personalizationOn()).assertTrue();
        privacy.accepted(true);
        scope = '';
        await privacy.sync();
        expect(store.personalizationOn()).assertTrue();
        expect(store.guestPreference() === null).assertTrue();
        expect(f.count('GET /v1/me/privacy-settings')).assertEqual(0);
      }
    });
    it('privacy_default_read_follows_the_generated_contract', 0, async () => {
      const f = new WalletFixture();
      const store = new MeLocalStore();
      const privacy = new MePrivacyReader(new ApiClientMePort(f.rig.client), store, (): string => 'account');
      const key = 'GET /v1/me/privacy-settings';
      f.reply(key, (_: TransportRequest) => envelope(0,
        '{"personalization_off":false,"personalization_switched_at":null}'));
      privacy.accepted(true);
      await privacy.sync(true);
      const available = ApiOperations.byId('getPrivacySettings')?.planned === false;
      expect(f.count(key)).assertEqual(available ? 1 : 0);
      expect(store.personalizationOn()).assertEqual(available);
    });
    it('privacy_remote_account_result_is_read_once_and_never_persisted_as_guest', 0, async () => {
      const f = new WalletFixture();
      const store = new MeLocalStore();
      let scope = '';
      const privacy = new MePrivacyReader(new ApiClientMePort(f.rig.client), store, (): string => scope,
        readOperation(false));
      const key = 'GET /v1/me/privacy-settings';
      f.reply(key, (_: TransportRequest) => envelope(0,
        '{"personalization_off":true,"personalization_switched_at":"2026-10-01T11:00:00+08:00"}'));
      await privacy.sync(true);
      expect(f.count(key)).assertEqual(0);
      scope = 'A';
      await privacy.sync();
      await privacy.sync();
      expect(store.personalizationOn()).assertFalse();
      expect(f.count(key)).assertEqual(1);
      f.reply(key, (_: TransportRequest) => envelope(0, '{"personalization_off":"false"}'));
      await privacy.sync(true);
      expect(store.personalizationOn()).assertFalse();
      scope = '';
      await privacy.sync();
      expect(store.personalizationOn()).assertTrue();
      expect(store.guestPreference() === null).assertTrue();
    });
    it('privacy_remote_cannot_overwrite_new_toggle_or_new_session', 0, async () => {
      const f = new MeFixture();
      const store = new MeLocalStore();
      let scope = 'A';
      const privacy = new MePrivacyReader(f.deps().api, store, (): string => scope, readOperation(false));
      const key = 'GET /v1/me/privacy-settings';
      const reply = '{"personalization_off":false,"personalization_switched_at":null}';
      f.reply(key, (_: TransportRequest) => null);
      const first = privacy.sync();
      await settle();
      store.setPersonalization(false, NOW);
      f.held[0].resolve(envelope(0, reply));
      await first;
      expect(store.personalizationOn()).assertFalse();
      const late = privacy.sync(true);
      await settle();
      scope = 'B';
      privacy.accepted(true);
      f.held[1].resolve(envelope(0, reply));
      await late;
      expect(store.personalizationOn()).assertFalse();
      expect(store.guestPreference() === null).assertTrue();
    });
    it('member_nickname_patch_and_scope', 0, async () => {
      const f = new WalletFixture();
      const port = member(f);
      expect((await port.updateNickname('  Momo  ', yes)).ok).assertTrue();
      expect(f.last('PATCH /v1/me').body).assertEqual('{"nickname":"Momo"}');
      expect((await port.updateNickname('    ', yes)).ok).assertFalse();
      f.switchAccount('other');
      expect((await port.updateNickname('Momo', yes)).ok).assertFalse();
      expect(f.count('PATCH /v1/me')).assertEqual(1);
    });
    it('member_notification_put_keeps_unedited_fields', 0, async () => {
      const f = new WalletFixture();
      const port = member(f);
      const wire = '{"service_push":false,"subscription_push":true,"marketing_push":false}';
      f.reply('GET ' + PREFS, (_: TransportRequest) => envelope(0, wire));
      f.reply('PUT ' + PREFS, (r: TransportRequest) => envelope(0, r.body ?? '{}'));
      expect((await port.putNotificationSettings(true, yes)).ok).assertFalse();
      expect((await port.getNotificationSettings(yes)).data['service']).assertEqual(false);
      expect((await port.putNotificationSettings(true, yes)).ok).assertTrue();
      expect(f.last('PUT ' + PREFS).body).assertEqual(wire.replace('false', 'true'));
      f.reply('GET ' + PREFS, (_: TransportRequest) => envelope(0, '{"service_push":false}'));
      expect((await port.getNotificationSettings(yes)).ok).assertFalse();
      expect((await port.putNotificationSettings(true, yes)).ok).assertFalse();
      expect(f.count('PUT ' + PREFS)).assertEqual(1);
    });
    it('member_labor_full_document_exact_versions_once_no_withdraw', 0, async () => {
      const f = new WalletFixture();
      const page = installLabor(f);
      page.setChecked(true);
      await ready(page);
      expect(page.snapshot.text).assertEqual('Read all');
      expect(f.last(META).url.endsWith('?version=3')).assertTrue();
      expect(f.last(ARTICLE).url.endsWith('?version=7')).assertTrue();
      expect(page.sign()).assertFalse();
      page.setChecked(true);
      expect(page.sign('2', SHA)).assertFalse();
      expect(page.sign('3', 'mismatch')).assertFalse();
      expect(page.sign('3', SHA)).assertTrue();
      expect(page.sign('3', SHA)).assertFalse();
      await settle();
      expect(page.snapshot.done).assertTrue();
      expect(page.sign()).assertFalse();
      expect(f.count(SIGN)).assertEqual(1);
      expect(f.last(SIGN).body).assertEqual('{"version":3,"text_sha256":"' + SHA + '","agreed":true}');
      expect(header(f.last(SIGN), 'Idempotency-Key') !== undefined).assertTrue();
      expect(f.count('/v1/withdrawals')).assertEqual(0);
    });
    it('member_labor_older_signature_still_valid', 0, async () => {
      const f = new WalletFixture();
      const page = installLabor(f, false);
      await ready(page);
      expect(page.snapshot.signedVersion).assertEqual('2');
      page.setChecked(true);
      expect(page.sign()).assertFalse();
      expect(f.count(SIGN)).assertEqual(0);
    });
    it('member_labor_hash_mismatch_and_incomplete_document_rejected', 0, async () => {
      const f = new WalletFixture();
      const page = installLabor(f, true, RAW + ' ');
      await ready(page);
      page.setChecked(true);
      expect(page.snapshot.error !== null).assertTrue();
      expect(page.sign()).assertFalse();
      expect(f.count(SIGN)).assertEqual(0);
      expect(AgreementText.render(RAW.replace('"paragraph"', '"image"')) === null).assertTrue();
      expect(AgreementText.render(RAW.replace('"paragraph"', '"unknown"')) === null).assertTrue();
      expect(AgreementText.render('{"type":"doc"}') === null).assertTrue();
    });
    it('member_labor_version_change_clears_consent_and_does_not_replay', 0, async () => {
      const f = new WalletFixture();
      const page = installLabor(f);
      f.reply(SIGN, (_: TransportRequest) => envelope(10004, '{"consent_type":"labor_agreement"}'));
      await ready(page);
      page.setChecked(true);
      expect(page.sign()).assertTrue();
      for (let i = 0; i < 4; i++) {
        await settle();
      }
      expect(f.count(STATUS)).assertEqual(2);
      expect(f.count(SIGN)).assertEqual(1);
      expect(page.snapshot.checked).assertFalse();
      expect(page.canSign).assertFalse();
    });
    it('member_labor_identity_change_while_reading', 0, async () => {
      const f = new WalletFixture();
      const page = installLabor(f);
      f.reply(META, (_: TransportRequest) => null);
      await ready(page);
      expect(f.held.length).assertEqual(1);
      f.switchAccount('second');
      f.held[0].resolve(envelope(0, '{}'));
      await settle();
      expect(page.snapshot.text === null).assertTrue();
      expect(page.sign()).assertFalse();
      expect(f.count(ARTICLE)).assertEqual(0);
    });
  });
}
