import { describe, expect, it } from '@ohos/hypium';
import {
  ApiClient, ApiClientDeps, ApiRequest, ConsentRenewal, NetworkHeaders, RequestSigner, SessionTokenSet,
  TransportRequest, TransportResponse
} from '../../Index';
import { envelope, flush, header, Rig } from './NetworkTestRig';
import { ReferenceDigest } from './TestDigest';

const RAW: string = '{"type":"doc","content":[{"type":"paragraph","content":[{"type":"text","text":"Terms"}]}]}';
const CONSENTS: string = '/v1/consents';

class RenewalCase {
  readonly rig: Rig;
  readonly renewal = new ConsentRenewal((raw: string): string => new RequestSigner(new ReferenceDigest()).bodyHash(raw));
  mark: string = 'root';
  allow: boolean = true;
  answer: boolean = true;
  changed: boolean = false;
  corrupt: boolean = false;
  rejected: boolean = false;
  repeated: boolean = false;
  prompts: number = 0;
  requests: number = 0;
  docs: number = 0;
  kind: string = 'privacy';
  shown: string = '';
  onShow: () => void = (): void => {};

  constructor() {
    const tokens = new SessionTokenSet('old-access', 'old-refresh', 'full', 'user-1');
    this.rig = new Rig(tokens, null, null, null, null, null, null, null, null,
      (deps: ApiClientDeps): ApiClient => {
        deps.navigationMark = (): string => this.mark;
        deps.renewConsent = (kind: string, _generation: number, valid: () => boolean): Promise<boolean> =>
          this.renewal.request(this.rig.client, kind, valid, (title: string, text: string, _active: () => boolean) => {
            this.prompts++;
            this.shown = title + ' ' + text;
            this.onShow();
            return Promise.resolve(this.answer);
          });
        return new ApiClient(deps);
      });
    this.rig.server.handler = (r: TransportRequest): Promise<TransportResponse> => Promise.resolve(this.response(r));
  }

  private response(r: TransportRequest): TransportResponse {
    if (r.url.includes('/v1/agreements/')) {
      this.docs++;
      const hash = new RequestSigner(new ReferenceDigest()).bodyHash(RAW);
      const rev = this.changed && this.docs > 1 ? 4 : 3;
      return envelope(0, '{"type":"' + this.kind + '","article_id":"revision","article_version":5,"min_version":2,' +
        '"version":' + rev + ',"text_sha256":"' + hash + '"}');
    }
    if (r.url.includes('/v1/articles/')) {
      const body = this.corrupt ? RAW.replace('Terms', 'other') : RAW;
      return envelope(0, '{"article_id":"revision","version":5,"title":"Policy","category":"agreement","body":' +
        JSON.stringify(body) + '}');
    }
    if (r.url.includes(CONSENTS)) {
      return envelope(this.rejected ? 10004 : 0, '{"consent_type":"privacy"}');
    }
    this.requests++;
    return this.requests === 1 || this.repeated ? envelope(10004, '{"consent_type":"' + this.kind + '"}') : envelope(0, '{}');
  }

  read(): ApiRequest {
    const req = new ApiRequest('getMe');
    req.navigationPermit = (): boolean => this.allow;
    return req;
  }
}

export default function consentRenewalTest() {
  describe('ConsentRenewal', () => {
    it('renew_verified_article_and_confirmed_user_record_before_retry', 0, async () => {
      const f = new RenewalCase();
      const result = await f.rig.client.request(f.read());
      expect(result.ok).assertTrue();
      expect(f.prompts).assertEqual(1);
      expect(f.shown).assertEqual('Policy · v3 Terms');
      expect(f.requests).assertEqual(2);
      expect(f.docs).assertEqual(2);
      const req = f.rig.server.last(CONSENTS);
      expect(header(req, NetworkHeaders.AUTHORIZATION)).assertEqual('Bearer old-access');
      const body = JSON.parse(req.body ?? '{}') as Record<string, Object>;
      expect(body['version']).assertEqual(3);
      expect(body['type']).assertEqual('privacy');
      expect(body['accepted']).assertEqual(true);
      expect(body['channel']).assertEqual('privacy_center');
      expect(f.rig.server.count('/v1/articles/revision?version=5')).assertEqual(1);
    });
    it('renew_ordinary_action_reuses_original_key_and_body', 0, async () => {
      const f = new RenewalCase();
      f.kind = 'agreement';
      const req = new ApiRequest('createOrderClaim', {}, '', '{"platform":"taobao"}');
      expect((await f.rig.client.request(req)).ok).assertTrue();
      const first = f.rig.server.received[0];
      const last = f.rig.server.last('/v1/orders/claims');
      expect(f.rig.server.count('/v1/orders/claims')).assertEqual(2);
      expect(first.body).assertEqual(last.body);
      expect((header(first, NetworkHeaders.IDEMPOTENCY_KEY) ?? '').length > 0).assertTrue();
      expect(header(first, NetworkHeaders.IDEMPOTENCY_KEY)).assertEqual(header(last, NetworkHeaders.IDEMPOTENCY_KEY));
    });
    it('renew_four_sensitive_actions_must_be_resubmitted_by_the_user', 0, async () => {
      for (const op of ['createWithdrawal', 'bindPhone', 'savePayoutAccount', 'requestDeletion']) {
        const f = new RenewalCase();
        const req = new ApiRequest(op, {}, '', '{}');
        const result = await f.rig.client.request(req);
        expect(result.code).assertEqual(10004);
        expect(f.prompts).assertEqual(1);
        expect(f.requests).assertEqual(1);
        expect(f.rig.server.count(CONSENTS)).assertEqual(1);
      }
    });
    it('renew_disagree_leave_or_new_navigation_send_nothing', 0, async () => {
      for (const action of ['reject', 'leave', 'navigate']) {
        const f = new RenewalCase();
        f.onShow = (): void => {
          f.answer = action !== 'reject';
          f.allow = action !== 'leave';
          f.mark = action === 'navigate' ? 'other' : f.mark;
        };
        expect((await f.rig.client.request(f.read())).ok).assertFalse();
        expect(f.rig.server.count(CONSENTS)).assertEqual(0);
        expect(f.requests).assertEqual(1);
      }
    });
    it('renew_invalid_article_or_change_during_read_does_not_accept', 0, async () => {
      for (const replaced of [true, false]) {
        const f = new RenewalCase();
        f.changed = replaced;
        f.corrupt = !replaced;
        expect((await f.rig.client.request(f.read())).ok).assertFalse();
        expect(f.rig.server.count(CONSENTS)).assertEqual(0);
        expect(f.prompts).assertEqual(replaced ? 1 : 0);
      }
    });
    it('renew_does_not_consume_ai_labor_or_realname', 0, async () => {
      for (const kind of ['labor_agreement', 'ai_third_party', 'id_verification', 'unknown']) {
        const f = new RenewalCase();
        f.kind = kind;
        expect((await f.rig.client.request(f.read())).code).assertEqual(10004);
        expect(f.prompts).assertEqual(0);
        expect(f.rig.server.received.length).assertEqual(1);
      }
    });
    it('renew_no_recursion_on_consent_failure_or_a_second_10004', 0, async () => {
      for (const rejected of [true, false]) {
        const f = new RenewalCase();
        f.rejected = rejected;
        f.repeated = true;
        expect((await f.rig.client.request(f.read())).code).assertEqual(10004);
        expect(f.prompts).assertEqual(1);
        expect(f.requests).assertEqual(rejected ? 1 : 2);
      }
    });
    it('renew_parallel_requests_share_one_prompt_and_one_post', 0, async () => {
      const f = new RenewalCase();
      const prompt = (_title: string, _text: string, _owner: () => boolean): Promise<boolean> => {
        f.prompts++;
        return Promise.resolve(true);
      };
      const a = f.renewal.request(f.rig.client, f.kind, (): boolean => true, prompt);
      const b = f.renewal.request(f.rig.client, f.kind, (): boolean => true, prompt);
      await flush();
      expect(await a).assertTrue();
      expect(await b).assertTrue();
      expect(f.prompts).assertEqual(1);
      expect(f.rig.server.count(CONSENTS)).assertEqual(1);
    });
  });
}
