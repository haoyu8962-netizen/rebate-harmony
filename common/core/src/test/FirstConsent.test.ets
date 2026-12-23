import { describe, expect, it } from '@ohos/hypium';
import {
  ApiRequest, ConsentReceipt, FirstConsent, MemoryPrivacyStore, NetworkHeaders, PrivacyDecision, RequestSigner,
  TransportRequest, TransportResponse
} from '../../Index';
import { Deferred, envelope, flush, header, Rig } from './NetworkTestRig';
import { ReferenceDigest } from './TestDigest';

const PATH: string = '/v1/consents';

class Receipt implements ConsentReceipt {
  saved: string = '';
  saves: number = 0;
  readReceipt(): string {
    return this.saved;
  }
  writeReceipt(key: string): void {
    this.saved = key;
    this.saves++;
  }
}

class ConsentFixture {
  readonly rig: Rig;
  readonly store = new MemoryPrivacyStore();
  readonly disk = new Receipt();
  readonly queue: FirstConsent;
  env: string = 'staging';
  now: number = 1700000000000;

  constructor(guest: boolean = false) {
    this.rig = guest ? new Rig(null) : new Rig();
    this.store.consentedVersion = '7';
    this.store.consentedAtMillis = this.now;
    this.store.decisionRaw = PrivacyDecision.CONSENTED;
    this.queue = this.create();
  }

  create(): FirstConsent {
    return new FirstConsent(this.store, this.disk, (): string | null => {
      const id = this.rig.credentials.device;
      return id === null ? null : this.env + '|' + id;
    }, (value: string): string => new RequestSigner(new ReferenceDigest()).bodyHash(value), (): number => this.now);
  }

  report(): Promise<boolean> {
    return this.queue.report(this.rig.client);
  }
}

export default function firstConsentTest() {
  describe('FirstConsent', () => {
    it('first_consent_reports_the_tap_time_and_version_after_registration', 0, async () => {
      const f = new ConsentFixture(true);
      f.rig.credentials.device = null;
      expect(await f.report()).assertFalse();
      expect(f.rig.server.count(PATH)).assertEqual(0);
      f.rig.credentials.device = 'new-device';
      f.now += 60000;
      expect(await f.report()).assertTrue();
      const request = f.rig.server.last(PATH);
      const data = JSON.parse(request.body ?? '{}') as Record<string, Object>;
      expect(data['type']).assertEqual('privacy');
      expect(data['accepted']).assertEqual(true);
      expect(data['channel']).assertEqual('first_launch');
      expect(data['version']).assertEqual(7);
      expect(data['client_at']).assertEqual('2023-11-15T06:13:20+08:00');
      expect(header(request, NetworkHeaders.DEVICE_ID)).assertEqual('new-device');
      expect(header(request, NetworkHeaders.AUTHORIZATION) === undefined).assertTrue();
      expect(f.disk.saved.length).assertEqual(64);
      expect(f.disk.saved.includes('new-device')).assertFalse();
    });
    it('first_consent_after_login_is_device_only_without_weakening_user_consents', 0, async () => {
      const f = new ConsentFixture();
      expect(await f.report()).assertTrue();
      const first = f.rig.server.last(PATH);
      expect(header(first, NetworkHeaders.AUTHORIZATION) === undefined).assertTrue();
      const body = (first.body ?? '').replace('first_launch', 'privacy_center');
      const other = new ApiRequest('recordConsent', {}, '', body);
      other.requiresSession = true;
      expect((await f.rig.client.request(other)).ok).assertTrue();
      expect(header(f.rig.server.last(PATH), NetworkHeaders.AUTHORIZATION)).assertEqual('Bearer old-access');
    });
    it('first_consent_ack_survives_restart_but_does_not_cross_device_or_revision', 0, async () => {
      const f = new ConsentFixture();
      expect(await f.report()).assertTrue();
      expect(await f.report()).assertTrue();
      expect(await f.create().report(f.rig.client)).assertTrue();
      expect(f.rig.server.count(PATH)).assertEqual(1);
      f.store.consentedVersion = '8';
      expect(await f.report()).assertTrue();
      f.rig.credentials.device = 'new';
      expect(await f.report()).assertTrue();
      f.env = 'prod';
      expect(await f.report()).assertTrue();
      expect(f.rig.server.count(PATH)).assertEqual(4);
    });
    it('first_consent_no_made_up_tap_and_no_request_during_withdrawal', 0, async () => {
      const f = new ConsentFixture();
      f.store.consentedAtMillis = null;
      expect(await f.report()).assertTrue();
      f.store.consentedAtMillis = f.now;
      f.store.withdrawalIntent = true;
      expect(await f.report()).assertFalse();
      f.store.withdrawalIntent = false;
      f.store.withdrawalCleanupPending = true;
      expect(await f.report()).assertFalse();
      f.store.withdrawalCleanupPending = false;
      f.store.decisionRaw = PrivacyDecision.BASIC_MODE;
      expect(await f.report()).assertFalse();
      expect(f.rig.server.count(PATH)).assertEqual(0);
      expect(f.disk.saves).assertEqual(0);
    });
    it('first_consent_single_flight_revoked_before_reply_never_acknowledges', 0, async () => {
      const f = new ConsentFixture();
      const d = new Deferred();
      f.rig.server.handler = (_r: TransportRequest): Promise<TransportResponse> => d.promise;
      const a = f.report();
      const b = f.report();
      await flush();
      expect(f.rig.server.count(PATH)).assertEqual(1);
      f.store.decisionRaw = PrivacyDecision.BASIC_MODE;
      d.resolve(envelope(0, '{}'));
      expect(await a).assertFalse();
      expect(await b).assertFalse();
      expect(f.disk.saves).assertEqual(0);
    });
    it('first_consent_retries_after_server_limit_and_keeps_original_body', 0, async () => {
      const f = new ConsentFixture();
      const headers: Record<string, string> = {};
      headers['Retry-After'] = '13';
      f.rig.server.handler = (_r: TransportRequest): Promise<TransportResponse> =>
        Promise.resolve(envelope(42901, '{}', headers));
      expect(await f.report()).assertFalse();
      const body = f.rig.server.last(PATH).body;
      f.rig.server.handler = (_r: TransportRequest): Promise<TransportResponse> => Promise.resolve(envelope(0, '{}'));
      f.now += 12000;
      expect(await f.report()).assertFalse();
      expect(f.rig.server.count(PATH)).assertEqual(1);
      f.now += 1000;
      expect(await f.report()).assertTrue();
      expect(f.rig.server.count(PATH)).assertEqual(2);
      expect(f.rig.server.last(PATH).body).assertEqual(body);
    });
  });
}
