import { describe, expect, it } from '@ohos/hypium';
import { DefaultTexts } from 'generated';
import { ApiClient, TransportRequest, TransportResponse } from '../../Index';
import { RemoteTexts } from '../main/ets/clientcore/RemoteTexts';
import { Deferred, envelope, flush, Rig } from './NetworkTestRig';

function body(version: string, items: string): string {
  return '{"version":"' + version + '","items":' + items + '}';
}

class TextRig {
  readonly rig: Rig = new Rig(null);
  disk: string | null = null;
  env: string | null = 'staging';
  readonly store: RemoteTexts;
  readonly host: string = '/v1/dict';
  latest: Map<string, string> = new Map<string, string>();

  constructor() {
    this.store = this.open();
  }

  open(): RemoteTexts {
    return new RemoteTexts((): string | null => this.disk, (file: string | null): void => {
      this.disk = file;
    }, (): ApiClient | null => this.rig.client, (): string | null => this.env, (texts: Map<string, string>): void => {
      this.latest = texts;
    });
  }

  reply(version: string, items: string): void {
    this.rig.server.handler = (_r: TransportRequest): Promise<TransportResponse> => Promise.resolve(
      envelope(0, body(version, items)));
  }
}

export default function remoteTextsTest() {
  describe('RemoteTexts', () => {
    it('remote_config_dictionary_and_bundled_follow_order_and_first_dot', 0, async () => {
      const f = new TextRig();
      f.reply('v1', '{"order":{"state.name":"dict","headline":"new"},"simple":{"":"ok"}}');
      await f.store.sync('v1', '{"order.state.name":"config"}', true);
      expect(f.latest.get('simple')).assertEqual('ok');
      expect(f.latest.get('order.headline')).assertEqual('new');
      expect(f.latest.get('order.state.name')).assertEqual('config');
      await f.store.sync('v1', '{}', true);
      expect(f.latest.get('order.state.name')).assertEqual('dict');
      expect(f.rig.server.count(f.host)).assertEqual(1);
      const previous = DefaultTexts.text('error.30411');
      try {
        const map = new Map<string, string>();
        map.set('error.30411', 'effective');
        DefaultTexts.setOverrides(map);
        expect(DefaultTexts.text('error.30411')).assertEqual('effective');
        expect(DefaultTexts.bundled('error.30411')).assertEqual(previous);
      } finally {
        DefaultTexts.setOverrides(new Map<string, string>());
      }
      expect(DefaultTexts.text('error.30411')).assertEqual(previous);
    });
    it('invalid_placeholders_and_admin_fields_cannot_override_display_text', 0, async () => {
      const f = new TextRig();
      f.reply('7', '{"error":{"30411":"safe","50001":"exposes {unknown}"},"admin_dict":{"foo":"private"},' +
        '"bind_phone":{"merge.target":"Account {phone}"}}');
      await f.store.sync('7', '{"error.30411":"  ","bind_phone.merge.target":"{price}","cta":"<script>"}', true);
      expect(f.latest.get('error.30411')).assertEqual('safe');
      expect(f.latest.has('error.50001')).assertFalse();
      expect(f.latest.get('bind_phone.merge.target')).assertEqual('Account {phone}');
      expect(f.latest.has('admin_dict.foo')).assertFalse();
      expect(f.latest.has('cta')).assertFalse();
    });
    it('cold_start_reads_matching_cache_refreshes_and_does_not_lose_it_on_failure', 0, async () => {
      const f = new TextRig();
      f.reply('abc/1', '{"demo":{"a":"one"}}');
      await f.store.sync('abc/1', '{}', true);
      const before = f.disk;
      f.rig.server.handler = (_r: TransportRequest): Promise<TransportResponse> => Promise.resolve(envelope(50001, '{}'));
      const cold: RemoteTexts = f.open();
      await cold.sync('abc/1', '{}', true);
      expect(f.rig.server.last(f.host).url.includes('version=abc%2F1')).assertTrue();
      expect(f.latest.get('demo.a')).assertEqual('one');
      expect(f.disk).assertEqual(before);
      f.reply('abc/2', '{}');
      await cold.sync('abc/2', '{}', true);
      expect(f.latest.has('demo.a')).assertFalse();
    });
    it('disabled_until_authorized_and_outdated_config_fetch_is_cancelled', 0, async () => {
      const f = new TextRig();
      await f.store.sync('v1', '{"demo.a":"current"}', false);
      expect(f.rig.server.received.length).assertEqual(0);
      expect(f.latest.get('demo.a')).assertEqual('current');
      const wait = new Deferred();
      f.rig.server.handler = (_r: TransportRequest): Promise<TransportResponse> => wait.promise;
      const first = f.store.sync('v1', '{}', true);
      await flush();
      f.reply('v2', '{"demo":{"a":"second"}}');
      await f.store.sync('v2', '{}', true);
      wait.resolve(envelope(0, body('v1', '{"demo":{"a":"first"}}')));
      await first;
      expect(f.latest.get('demo.a')).assertEqual('second');
      expect(f.rig.server.cancelled.length).assertEqual(1);
      expect((f.disk ?? '').includes('first')).assertFalse();
    });
    it('switch_never_reuses_another_environment_cache_or_response', 0, async () => {
      const f = new TextRig();
      f.reply('4', '{"demo":{"a":"staging"}}');
      await f.store.sync('4', '{}', true);
      f.env = 'prod';
      await f.store.sync('4', '{}', false);
      expect(f.latest.size).assertEqual(0);
      const wait = new Deferred();
      f.rig.server.handler = (_r: TransportRequest): Promise<TransportResponse> => wait.promise;
      const task = f.store.sync('4', '{}', true);
      await flush();
      f.env = null;
      await f.store.clean();
      wait.resolve(envelope(0, body('4', '{"demo":{"a":"prod"}}')));
      await task;
      expect(f.latest.size).assertEqual(0);
      expect(f.disk === null).assertTrue();
    });
    it('network_and_corrupt_cache_never_break_builtin_texts_or_hold_the_next_refresh', 0, async () => {
      const f = new TextRig();
      f.disk = '{{';
      f.reply('a', '{"wrong":123}');
      await f.store.sync('a', '{}', true);
      expect(f.latest.size).assertEqual(0);
      f.reply('a', '{"demo":{"a":"fixed"}}');
      await f.store.sync('a', '{}', true);
      expect(f.latest.get('demo.a')).assertEqual('fixed');
    });
  });
}
