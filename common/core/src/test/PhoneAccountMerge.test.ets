import { describe, expect, it } from '@ohos/hypium';
import { BindPhoneAction, BindPhoneIdentity, MergeDecision, NetworkHeaders, TransportFailure, TransportRequest,
  TransportResponse } from '../../Index';
import { MergeStatus } from '../main/ets/login/PhoneAccountMerge';
import { OAuthFixture, oauthLoginData } from './App05bFixture';
import { Deferred, envelope, flush, header } from './NetworkTestRig';

const MERGE_PATH: string = '/v1/auth/merge';

class MergeRig {
  readonly f: OAuthFixture = new OAuthFixture(OAuthFixture.session('user-1'));
  readonly identity: BindPhoneIdentity = this.f.bind.capturePage();
  visible: boolean = true;
  get revision(): number { return this.f.bind.mergeRevision; }

  async offer(): Promise<void> {
    this.f.bind.login = this.f.service;
    const result = await this.f.bind.bind('13800005678', '123456');
    expect(result.actionRaw).assertEqual(BindPhoneAction.MERGE_CONFIRM);
    expect(this.f.rig.server.count(MERGE_PATH)).assertEqual(0);
  }

  reply(code: number = 0, body: string = oauthLoginData(false)): void {
    this.f.rig.server.handler = (_request: TransportRequest): Promise<TransportResponse> =>
      Promise.resolve(envelope(code, body));
  }

  submit(revision: number = this.revision): Promise<string> {
    return this.f.bind.confirmMerge(this.identity, revision, (): boolean => this.visible);
  }
}

export default function phoneAccountMergeTest() {
  describe('PhoneAccountMerge', () => {
    it('shown_ticket_only_on_confirm_and_only_one_request_per_click', 0, async () => {
      const r = new MergeRig();
      await r.offer();
      const answer = new Deferred();
      const api = r.f.rig;
      api.server.handler = (_q: TransportRequest): Promise<TransportResponse> => answer.promise;
      const started = r.submit();
      expect(await r.submit()).assertEqual(MergeStatus.STALE);
      await flush();
      expect(api.server.count(MERGE_PATH)).assertEqual(1);
      const request = api.server.last(MERGE_PATH);
      expect(request.body).assertEqual('{"merge_ticket":"test-merge-ticket"}');
      expect(header(request, NetworkHeaders.AUTHORIZATION)).assertEqual('Bearer old-access');
      expect((header(request, NetworkHeaders.IDEMPOTENCY_KEY) ?? '').length > 0).assertTrue();
      expect((header(request, NetworkHeaders.SIGN) ?? '').length > 0).assertTrue();
      answer.resolve(envelope(0, oauthLoginData(false)));
      expect(await started).assertEqual(MergeStatus.MERGED);
      expect(api.client.sessionAccount()).assertEqual('user-9');
      expect(api.tokens.accessToken()).assertEqual('oauth-access');
      expect(r.f.phoneBinding.get('user-9')).assertTrue();
      expect(r.f.bind.mergePending).assertFalse();
      expect(await r.submit()).assertEqual(MergeStatus.STALE);
      expect(api.server.count(MERGE_PATH)).assertEqual(1);
    });
    it('a_cancelled_or_superseded_dialog_cannot_consume_another_ticket', 0, async () => {
      const r = new MergeRig();
      await r.offer();
      const revision = r.revision;
      r.f.bind.decideMerge(MergeDecision.CANCEL);
      expect(await r.submit(revision)).assertEqual(MergeStatus.STALE);
      await r.offer();
      expect(await r.submit(revision)).assertEqual(MergeStatus.STALE);
      expect(r.f.bind.mergePending).assertTrue();
      expect(r.f.rig.server.count(MERGE_PATH)).assertEqual(0);
    });
    it('page_hidden_or_source_generation_expired_prevents_submission', 0, async () => {
      for (const hidden of [false, true]) {
        const r = new MergeRig();
        await r.offer();
        if (hidden) {
          r.visible = false;
        } else {
          r.f.rig.client.onSessionChanged();
        }
        expect(await r.submit()).assertEqual(MergeStatus.STALE);
        expect(r.f.rig.server.count(MERGE_PATH)).assertEqual(0);
      }
    });
    it('expired_ticket_requires_new_sms_verification', 0, async () => {
      const r = new MergeRig();
      await r.offer();
      r.f.rig.nowMillis += 300000;
      expect(await r.submit()).assertEqual(MergeStatus.EXPIRED);
      expect(r.f.bind.mergePending).assertFalse();
      expect(r.f.rig.server.count(MERGE_PATH)).assertEqual(0);
    });
    it('10010_requires_login_as_phone_account_not_source_reverify', 0, async () => {
      const r = new MergeRig();
      await r.offer();
      r.reply(10010, '{"method":"sms"}');
      expect(await r.submit()).assertEqual(MergeStatus.TARGET_VERIFY);
      expect(r.f.rig.client.sessionAccount()).assertEqual('user-1');
      expect(r.f.rig.server.count(MERGE_PATH)).assertEqual(1);
      expect(r.f.rig.server.count('/v1/me/reverify')).assertEqual(0);
    });
    it('consumed_or_ineligible_ticket_never_mutates_original_session', 0, async () => {
      const r = new MergeRig();
      await r.offer();
      r.reply(30411, '{}');
      expect(await r.submit()).assertEqual(MergeStatus.EXPIRED);
      expect(await r.submit()).assertEqual(MergeStatus.STALE);
      expect(r.f.rig.client.sessionAccount()).assertEqual('user-1');
    });
    it('unacknowledged_write_retries_only_by_confirmation_and_with_original_key', 0, async () => {
      const r = new MergeRig();
      await r.offer();
      const server = r.f.rig.server;
      server.handler = (_q: TransportRequest): Promise<TransportResponse> =>
        Promise.resolve(TransportResponse.failed(TransportFailure.DISCONNECT));
      expect(await r.submit()).assertEqual(MergeStatus.UNCERTAIN);
      expect(server.count(MERGE_PATH)).assertEqual(1);
      const key = header(server.last(MERGE_PATH), NetworkHeaders.IDEMPOTENCY_KEY);
      r.reply(10002, '{}');
      await r.submit();
      expect(server.count(MERGE_PATH)).assertEqual(2);
      expect(header(server.last(MERGE_PATH), NetworkHeaders.IDEMPOTENCY_KEY)).assertEqual(key);
      expect(r.f.rig.client.sessionAccount() === null).assertTrue();
    });
    it('stale_success_never_installs_tokens_after_session_was_closed', 0, async () => {
      const r = new MergeRig();
      await r.offer();
      const answer = new Deferred();
      r.f.rig.server.handler = (_q: TransportRequest): Promise<TransportResponse> => answer.promise;
      const pending = r.submit();
      await flush();
      r.f.service.clearLocalSession();
      answer.resolve(envelope(0, oauthLoginData(false)));
      expect(await pending).assertEqual(MergeStatus.STALE);
      expect(r.f.rig.client.sessionAccount() === null).assertTrue();
    });
    it('invalid_success_does_not_save_unverified_target_or_keep_revoked_source', 0, async () => {
      for (const raw of [oauthLoginData(true), oauthLoginData(false, 'user-1'), '{}']) {
        const r = new MergeRig();
        await r.offer();
        r.reply(0, raw);
        expect(await r.submit()).assertEqual(MergeStatus.LOGIN_REQUIRED);
        expect(r.f.rig.client.sessionAccount() === null).assertTrue();
        expect(r.f.rig.server.count(MERGE_PATH)).assertEqual(1);
      }
    });
  });
}
