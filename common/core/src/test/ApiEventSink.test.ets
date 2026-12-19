import { describe, expect, it } from '@ohos/hypium';
import { ApiClient, ClientEvents, NetworkHeaders, PrivacyStateRaw, TrackerQueue, TransportRequest,
  TransportResponse, UploadTicket } from '../../Index';
import { ApiEventSink } from '../main/ets/clientcore/ApiEventSink';
import { Deferred, envelope, flush, header, Rig } from './NetworkTestRig';

const PATH: string = '/v1/events';
const FIRST: string = '565816db-9003-4dca-8d8c-1a24333ee001';
const SECOND: string = '565816db-9003-4dca-8d8c-1a24333ee002';

class SenderFixture {
  readonly rig: Rig;
  readonly queue: TrackerQueue;
  disk: string | null = null;
  user: string | null = 'user-1';
  ready: boolean = true;
  current: ApiClient | null;
  generation: number = 0;
  sequence: number = 0;

  constructor(guest: boolean = false) {
    this.rig = guest ? new Rig(null) : new Rig();
    this.current = this.rig.client;
    this.queue = new TrackerQueue((): string | null => this.disk, (next: string | null): void => {
      this.disk = next;
    }, (): boolean => false, PrivacyStateRaw.CONSENTED, (): string | null => this.user, 'device', 'harmony', '1.0.0',
      'session', (): number => 1700000000000, (): boolean => this.ready);
    this.queue.newId = (): string => this.sequence++ === 0 ? FIRST : SECOND;
    this.queue.environmentToken = (): number => this.generation;
    this.queue.asyncSink = ApiEventSink.create((): ApiClient | null => this.current, (): boolean => this.ready);
  }

  add(): void {
    expect(this.queue.track(ClientEvents.pageView('ProductDetail'))).assertTrue();
  }

  async send(): Promise<void> {
    this.queue.flush();
    await flush();
    await flush();
  }
}

export default function apiEventSinkTest() {
  describe('ApiEventSink', () => {
    it('accepted_batch_uses_ordinary_API_and_acknowledges_partial_drops', 0, async () => {
      const f = new SenderFixture();
      f.add();
      f.add();
      f.rig.server.handler = (_r: TransportRequest): Promise<TransportResponse> =>
        Promise.resolve(envelope(0, '{"dropped_count":1}'));
      await f.send();
      expect(f.rig.server.count(PATH)).assertEqual(1);
      const request = f.rig.server.last(PATH);
      expect(header(request, NetworkHeaders.AUTHORIZATION)).assertEqual('Bearer old-access');
      expect(header(request, NetworkHeaders.IDEMPOTENCY_KEY) === undefined).assertTrue();
      expect(header(request, NetworkHeaders.SIGN) === undefined).assertTrue();
      const body = JSON.parse(request.body ?? '{}') as Record<string, Object>;
      expect(Object.keys(body).join(',')).assertEqual('events');
      const rows = body['events'] as Record<string, Object>[];
      expect(rows.length).assertEqual(2);
      expect(rows[0]['event_id'] as string).assertEqual(FIRST);
      expect(rows[1]['event_id'] as string).assertEqual(SECOND);
      expect(f.queue.queueSize).assertEqual(0);
      expect(f.disk === null).assertTrue();
    });
    it('login_never_attaches_new_token_to_previous_user_or_guest', 0, async () => {
      const f = new SenderFixture();
      f.user = 'user-2';
      f.add();
      f.user = 'user-1';
      f.add();
      await f.send();
      expect(f.rig.server.count(PATH)).assertEqual(2);
      expect(header(f.rig.server.received[0], NetworkHeaders.AUTHORIZATION) === undefined).assertTrue();
      expect(header(f.rig.server.received[1], NetworkHeaders.AUTHORIZATION)).assertEqual('Bearer old-access');
      expect(f.queue.queueSize).assertEqual(0);
      const guest = new SenderFixture();
      guest.user = null;
      guest.add();
      await guest.send();
      const request = guest.rig.server.last(PATH);
      expect(header(request, NetworkHeaders.AUTHORIZATION) === undefined).assertTrue();
      expect((request.body ?? '').includes('user_id')).assertFalse();
    });
    it('unreadable_identity_or_logout_sends_without_bearer', 0, async () => {
      for (const guest of [true, false]) {
        const f = new SenderFixture(guest);
        f.add();
        if (!guest) {
          f.rig.tokens.unreadable = true;
        }
        await f.send();
        expect(header(f.rig.server.last(PATH), NetworkHeaders.AUTHORIZATION) === undefined).assertTrue();
        expect(f.queue.queueSize).assertEqual(0);
      }
    });
    it('retry_after_failed_ack_reuses_same_event_and_never_sends_concurrently', 0, async () => {
      const f = new SenderFixture();
      f.add();
      const server = f.rig.server;
      server.handler = (_r: TransportRequest): Promise<TransportResponse> => Promise.resolve(envelope(20001, '{}'));
      await f.send();
      expect(f.queue.queueSize).assertEqual(1);
      const original: string = server.last(PATH).body ?? '';
      const d = new Deferred();
      server.handler = (_r: TransportRequest): Promise<TransportResponse> => d.promise;
      await f.send();
      await f.send();
      expect(server.count(PATH)).assertEqual(2);
      expect(server.last(PATH).body).assertEqual(original);
      d.resolve(envelope(0, '{"dropped_count":0}'));
      await flush();
      expect(f.queue.queueSize).assertEqual(0);
    });
    it('withdrawal_cancels_real_transport_and_prevents_late_ack', 0, async () => {
      const f = new SenderFixture();
      const d = new Deferred();
      f.rig.server.handler = (_r: TransportRequest): Promise<TransportResponse> => d.promise;
      f.add();
      await f.send();
      f.queue.onPrivacyChanged(PrivacyStateRaw.BASIC_MODE);
      expect(f.rig.server.cancelled.length).assertEqual(1);
      d.resolve(envelope(0, '{}'));
      await flush();
      expect(f.disk === null).assertTrue();
      expect(f.queue.track(ClientEvents.appLaunch('Home'))).assertFalse();
    });
    it('closed_environment_or_changed_client_cannot_consume_old_batch', 0, async () => {
      for (const switched of [false, true]) {
        const f = new SenderFixture();
        const d = new Deferred();
        f.rig.server.handler = (_r: TransportRequest): Promise<TransportResponse> => d.promise;
        f.add();
        await f.send();
        if (switched) {
          f.generation++;
        } else {
          f.current = null;
        }
        d.resolve(envelope(0, '{}'));
        await flush();
        expect(f.queue.queueSize).assertEqual(1);
      }
    });
    it('no_transport_before_update_check_or_when_ticket_ended', 0, async () => {
      const f = new SenderFixture();
      f.add();
      f.ready = false;
      await f.send();
      expect(f.queue.queueSize).assertEqual(1);
      const upload = ApiEventSink.create((): ApiClient | null => f.current, (): boolean => true);
      const ticket = new UploadTicket((): boolean => true);
      ticket.end();
      expect(await upload(['{}'], ticket)).assertFalse();
      expect(f.rig.server.received.length).assertEqual(0);
    });
    it('corrupt_line_cannot_inject_extra_events_or_block_later_batches', 0, async () => {
      const f = new SenderFixture();
      const upload = ApiEventSink.create((): ApiClient | null => f.current, (): boolean => true);
      expect(await upload(['{}],"token":"raw","events":[{}'], new UploadTicket((): boolean => true))).assertTrue();
      const body = f.rig.server.last(PATH).body;
      expect(body).assertEqual('{"events":[{}]}');
    });
  });
}
