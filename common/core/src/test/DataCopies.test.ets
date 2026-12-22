import { describe, expect, it } from '@ohos/hypium';
import { ApiOperations, DataCopies, DataCopyItem, DataCopySaver } from '../../Index';
import { HeldPort } from './OpenPurchaseIntegration.test';

const NOW = Date.parse('2026-08-15T02:00:00Z');
const READY = '{"copy_id":"copy_a","status":"ready","generated_at":"2026-08-15T09:00:00+08:00",' +
  '"expires_at":"2026-08-16T10:00:00+08:00"}';
const LIST = '{"items":[' + READY + ']}';
const LINK = '{"url":"https://files.couli.cn/copies/archive.zip?sig=fresh","url_expires_at":"2026-08-15T02:05:00Z"}';

class Saver implements DataCopySaver {
  calls: number = 0;
  saved: string = DataCopies.SAVED;
  cancelled: boolean = false;
  current: () => boolean = (): boolean => false;

  save(_url: string, active: () => boolean): Promise<string> {
    this.calls++;
    this.current = active;
    return Promise.resolve(this.saved);
  }

  cancel(): void {
    this.cancelled = true;
  }
}

class ListScene {
  readonly api: HeldPort = new HeldPort();
  readonly saver: Saver = new Saver();
  valid: boolean = true;
  now: number = NOW;
  readonly flow: DataCopies;

  constructor() {
    this.flow = new DataCopies(this.api, (): boolean => this.valid, this.saver, (): number => this.now);
  }

  async load(): Promise<void> {
    const task = this.flow.load();
    this.api.ofOp('listMyDataCopies')[0].ok(LIST);
    await task;
  }
}

function json(raw: string): Record<string, Object> {
  return JSON.parse(raw) as Record<string, Object>;
}

export default function dataCopiesTest(): void {
  describe('DataCopies', () => {
    it('dc_only_active_recent_unique_downloadable_copies', 0, () => {
      const newer = READY.replace('copy_a', 'copy_b').replace('ready', 'delivered').replace('09:00', '09:10');
      const items = [READY, READY, READY.replace('copy_a', 'bad/path'), READY.replace('copy_a', 'bad?x'),
        READY.replace('copy_a', 'copy_c').replace('ready', 'queued'), newer, READY.replace('copy_a', 'copy_d')
          .replace('2026-08-16', '2026-08-15'), READY.replace('copy_a', 'copy_e').replace('09:00', '11:00')];
      const copies = DataCopies.read(json('{"items":[' + items.join(',') + ']}'), NOW);
      expect(copies.length).assertEqual(2);
      expect(copies[0].id).assertEqual('copy_b');
      expect(copies[1].id).assertEqual('copy_a');
      for (const name of ['listMyDataCopies', 'getMyDataCopyDownload']) {
        const op = ApiOperations.byId(name);
        expect(op?.sessionScopes.includes('deletion_only')).assertTrue();
        expect(op?.auth).assertEqual('login');
      }
    });

    it('dc_no_prefetch_no_identity_or_extraction_code_in_request', 0, async () => {
      const s = new ListScene();
      await s.load();
      const copy = s.flow.items[0];
      const injected = new DataCopyItem(copy.id, copy.generated, copy.expires);
      await s.flow.download(injected);
      expect(s.api.ofOp('getMyDataCopyDownload').length).assertEqual(0);
      const download = s.flow.download(copy);
      await s.flow.download(copy);
      const calls = s.api.ofOp('getMyDataCopyDownload');
      expect(calls.length).assertEqual(1);
      expect(JSON.stringify(calls[0].request.pathParams)).assertEqual('{"id":"copy_a"}');
      expect(calls[0].request.body === null).assertTrue();
      calls[0].ok(LINK);
      await download;
      expect(s.saver.calls).assertEqual(1);
      expect(s.flow.messageKey).assertEqual('data_copy.saved');
      expect(JSON.stringify(s.flow.items).includes('sig=')).assertFalse();
      s.flow.leave();
    });

    it('dc_cancel_silent_retry_requires_new_url_then_missing_hidden', 0, async () => {
      const s = new ListScene();
      await s.load();
      const copy = s.flow.items[0];
      s.saver.saved = DataCopies.CANCELLED;
      const first = s.flow.download(copy);
      s.api.ofOp('getMyDataCopyDownload')[0].ok(LINK);
      await first;
      expect(s.flow.messageKey).assertEqual('');
      const second = s.flow.download(copy);
      s.api.ofOp('getMyDataCopyDownload')[1].fail(30701);
      await second;
      expect(s.saver.calls).assertEqual(1);
      expect(s.flow.items.length).assertEqual(0);
      expect(s.flow.messageKey).assertEqual('data_copy.unavailable');
      s.flow.leave();
    });

    it('dc_slow_phone_clock_within_five_minutes_still_lists_and_downloads', 0, () => {
      const slow = Date.parse('2026-08-15T00:56:00Z');
      const items = DataCopies.read(json(LIST), slow);
      expect(items.length).assertEqual(1);
      expect(DataCopies.read(json(LIST), slow - 120000).length).assertEqual(0);
      expect(DataCopies.link(json(LINK), items[0], NOW - 240000) !== null).assertTrue();
    });

    it('dc_expired_copy_or_url_no_write', 0, async () => {
      const s = new ListScene();
      await s.load();
      const copy = s.flow.items[0];
      const task = s.flow.download(copy);
      s.now += 300000;
      s.api.ofOp('getMyDataCopyDownload')[0].ok(LINK);
      await task;
      expect(s.saver.calls).assertEqual(0);
      s.now = copy.expires;
      await s.flow.download(copy);
      expect(s.api.ofOp('getMyDataCopyDownload').length).assertEqual(1);
      expect(s.flow.items.length).assertEqual(0);
      s.flow.leave();
    });

    it('dc_reject_long_or_insecure_or_internal_and_fragment', 0, () => {
      const item = DataCopies.read(json(LIST), NOW)[0];
      for (const bad of [LINK.replace('https:', 'http:'), LINK.replace('files.couli.cn', '127.0.0.1'),
        LINK.replace('files.couli.cn', 'user@files.couli.cn'), LINK.replace('fresh', 'x#fragment'),
        LINK.replace('02:05:00', '02:10:01'), LINK.replace('fresh', 'x'.repeat(2050))]) {
        expect(DataCopies.link(json(bad), item, NOW) === null).assertTrue();
      }
      expect(DataCopies.link(json(LINK), new DataCopyItem('b', NOW - 10, NOW + 2000), NOW) === null).assertTrue();
    });

    it('dc_logout_leave_and_stale_list_never_expose_copy', 0, async () => {
      const after = new ListScene();
      const loading = after.flow.load();
      after.valid = false;
      after.api.ofOp('listMyDataCopies')[0].ok(LIST);
      await loading;
      expect(after.flow.items.length).assertEqual(0);
      after.flow.leave();
      for (const left of [true, false]) {
        const s = new ListScene();
        await s.load();
        const task = s.flow.download(s.flow.items[0]);
        const call = s.api.ofOp('getMyDataCopyDownload')[0];
        if (left) {
          s.flow.leave();
          expect(call.cancelled).assertTrue();
          expect(s.saver.cancelled).assertTrue();
        } else {
          s.valid = false;
        }
        call.ok(LINK);
        await task;
        expect(s.saver.calls).assertEqual(0);
        expect(s.flow.items.length).assertEqual(0);
        s.flow.leave();
      }
    });

    it('dc_reject_unencrypted_truncated_or_html_destinations', 0, () => {
      const head = new Uint8Array([80, 75, 3, 4, 51, 0, 1, 8, 99, 0]);
      const end = new Uint8Array(22);
      end.set([80, 75, 5, 6, 0, 0, 0, 0, 1, 0, 1, 0, 48, 0, 0, 0, 51]);
      expect(DataCopies.archive(head, end, 121)).assertTrue();
      expect(DataCopies.archive(head, end, 120)).assertFalse();
      expect(DataCopies.archive(head, end.subarray(0, 10), 121)).assertFalse();
      expect(DataCopies.archive(new Uint8Array([60, 104, 116, 109, 108, 62]), end, 121)).assertFalse();
      head[6] = 0;
      expect(DataCopies.archive(head, end, 121)).assertFalse();
    });
  });
}
