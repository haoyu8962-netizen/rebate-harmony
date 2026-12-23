import { describe, expect, it } from '@ohos/hypium';
import {
  ApiClientSearchPort, ApiOutcome, ApiRequest, ApiResult, FavoriteEditor, PriceHistory, PriceHistoryReader,
  ProductRef, RetryAfterGate, SearchApiPort, TransportRequest
} from '../../Index';
import { envelope, header } from './NetworkTestRig';
import { WalletFixture } from './WalletIntegration.test';

const ITEM: string = 'tb:123';
const FAVORITE: string = '{"platform":"taobao","product_key":"tb:123","favorited_at":"2026-12-01T00:00:00+08:00"}';
const SERIES: string = '{"source_key":"price_trend.source","window_days":30,"mode_price_fen":200,"status":"ok",'
  + '"start_date":"2026-11-29","points":[{"date":"2026-11-29","final_price_fen":300},'
  + '{"date":"2026-12-03","final_price_fen":200},{"date":"2026-12-05","final_price_fen":100}]}';

function result(body: string, code: number = 0, key: string | null = null): ApiResult {
  const status = code === 0 ? ApiOutcome.SUCCESS : code < 0 ? ApiOutcome.NETWORK_ERROR : ApiOutcome.BUSINESS_ERROR;
  return new ApiResult(status, code, '', JSON.parse(body) as Record<string, Object>, '', code < 0 ? 0 : 200,
    code < 0 ? 'disconnect' : 'none', null, null, key);
}

class Scripted implements SearchApiPort {
  requests: ApiRequest[] = [];
  replies: ApiResult[] = [];
  cancelled: number = 0;

  request(request: ApiRequest): Promise<ApiResult> {
    this.requests.push(request);
    return Promise.resolve(this.replies.shift() ?? result('{}'));
  }

  cancelOwned(_owner: () => boolean): number {
    this.cancelled++;
    return 1;
  }
}

function yes(): boolean {
  return true;
}

function editor(api: SearchApiPort, owner: () => boolean = yes): FavoriteEditor {
  return new FavoriteEditor(api, owner, new RetryAfterGate(Date.now, (): string => 'a'), (): void => {});
}

function parse(data: string, platform: string = 'taobao'): PriceHistory | null {
  return PriceHistory.parse(JSON.parse(data) as Record<string, Object>, platform);
}

export default function productExtrasTest() {
  describe('ProductExtras', () => {
    it('favorite_live_transport_encodes_opaque_key_and_idempotency', 0, async () => {
      const f = new WalletFixture();
      const api = new ApiClientSearchPort(f.rig.client);
      const ref = new ProductRef('taobao', ITEM);
      const edit = editor(api);
      const path = '/v1/me/favorites/taobao/tb%3A123';
      f.reply('PUT ' + path, (_: TransportRequest) => envelope(0, FAVORITE));
      expect(await edit.set(ref, true, yes)).assertEqual('');
      expect(edit.state(ref, false)).assertTrue();
      expect(header(f.last(path), 'Idempotency-Key') !== undefined).assertTrue();
      expect(await edit.set(ref, false, yes)).assertEqual('');
      expect(edit.state(ref, true)).assertFalse();
      expect(f.count('DELETE ' + path)).assertEqual(1);
      expect(f.count('PUT ' + path)).assertEqual(1);
      edit.leave();
    });
    it('favorite_concurrent_taps_duplicate_response_and_wrong_ref', 0, async () => {
      const api = new Scripted();
      const edit = editor(api);
      const ref = new ProductRef('taobao', ITEM);
      api.replies.push(result(FAVORITE), result(FAVORITE.replace(ITEM, 'tb:999')));
      const first = edit.set(ref, true, yes);
      expect(await edit.set(ref, true, yes)).assertEqual('favorite.failed');
      expect(await first).assertEqual('');
      expect(api.requests.length).assertEqual(1);
      expect(await edit.set(ref, true, yes)).assertEqual('favorite.failed');
      expect(edit.version).assertEqual(1);
      edit.leave();
      expect(edit.state(ref, true)).assertFalse();
    });
    it('favorite_unknown_retry_keeps_same_key_but_new_item_does_not', 0, async () => {
      const api = new Scripted();
      const ref = new ProductRef('taobao', ITEM);
      const edit = editor(api);
      api.replies.push(result('{}', -1, 'fixture-key'), result('{}', -1, 'fixture-key'),
        result('{"reason":"favorites_full"}', 20001));
      expect(await edit.set(ref, true, yes)).assertEqual('favorite.failed');
      expect(await edit.set(ref, true, yes)).assertEqual('favorite.failed');
      expect(api.requests[1].idempotencyKey).assertEqual('fixture-key');
      expect(await edit.set(new ProductRef('jd', 'jd:2'), true, yes)).assertEqual('error.20001.favorites_full');
      expect(api.requests[2].idempotencyKey === null).assertTrue();
      expect(edit.version).assertEqual(0);
    });
    it('favorite_batch_100_unique_partial_failure_no_implicit_delete', 0, async () => {
      const api = new Scripted();
      const edit = editor(api);
      const refs: ProductRef[] = [];
      for (let i = 0; i < 105; i++) {
        refs.push(new ProductRef('jd', 'jd:' + String(i)));
      }
      refs.push(refs[0]);
      api.replies.push(result('{}'), result('{}', 20001));
      expect(await edit.removeAll(refs, yes)).assertEqual('favorite.failed');
      expect(api.requests.length).assertEqual(2);
      expect(api.requests[0].operationId).assertEqual('batchDeleteFavorites');
      const first = JSON.parse(api.requests[0].body ?? '{}') as Record<string, Object>;
      const second = JSON.parse(api.requests[1].body ?? '{}') as Record<string, Object>;
      expect((first['items'] as Object[]).length).assertEqual(100);
      expect((second['items'] as Object[]).length).assertEqual(5);
      expect(edit.state(refs[99], true)).assertFalse();
      expect(edit.state(refs[100], true)).assertTrue();
      expect(edit.version).assertEqual(1);
    });
    it('favorite_account_change_or_cancel_stops_write_and_stale_feedback', 0, async () => {
      const api = new Scripted();
      let current = true;
      const edit = editor(api, (): boolean => current);
      const ref = new ProductRef('pdd', 'pdd:123');
      expect(await edit.removeAll([ref], (): boolean => false)).assertEqual('favorite.failed');
      expect(await edit.removeAll([new ProductRef('fake', 'jd:1')], yes)).assertEqual('favorite.failed');
      expect(api.requests.length).assertEqual(0);
      const pending = edit.set(ref, false, yes);
      current = false;
      expect(await pending).assertEqual('favorite.failed');
      expect(edit.version).assertEqual(0);
    });
    it('history_days_spacing_mode_comes_from_service', 0, () => {
      const history = parse(SERIES);
      expect(history?.points.length).assertEqual(3);
      expect(history?.lowFen).assertEqual(100);
      expect(history?.modeFen).assertEqual(200);
      expect(history?.start).assertEqual('2026-11-29');
      expect(parse(SERIES.replace('trend.source', 'trend.source.pdd.general'),
        'pdd')?.source).assertEqual('price_trend.source.pdd.general');
      expect(parse(SERIES.replace('"mode_price_fen":200,', ''))?.modeFen === null).assertTrue();
      const empty = '{"source_key":"price_trend.source.general","status":"no_data","start_date":null,'
        + '"points":[],"window_days":30}';
      expect(parse(empty)?.points.length).assertEqual(0);
    });
    it('history_invalid_date_duplicate_price_and_window_rejected', 0, () => {
      for (const bad of [SERIES.replace('2026-12-03', '2026-11-29'), SERIES.replace('2026-12-05', '2026-12-30'),
        SERIES.replace('2026-12-05', '2026-12-35'), SERIES.replace(':300', ':-1'), SERIES.replace(':300', ':1.01'),
        SERIES.replace(':300', ':9007199254740992'), SERIES.replace(':30,', ':29,'),
        SERIES.replace('2026-11-29', '2026-11-30'), SERIES.replace('trend.source', 'untrusted')]) {
        expect(parse(bad) === null).assertTrue();
      }
    });
    it('history_reads_only_requested_product_and_drop_after_collapse', 0, async () => {
      const api = new Scripted();
      api.replies.push(result(SERIES), result(SERIES));
      const reader = new PriceHistoryReader(api, (): string => 'member');
      const ref = new ProductRef('taobao', ITEM);
      let seen = 0;
      const apply = (data: PriceHistory | null): void => {
        seen += data?.points.length ?? 0;
      };
      expect(api.requests.length).assertEqual(0);
      const late = reader.read(ref, apply);
      reader.cancel();
      await late;
      expect(api.cancelled).assertEqual(1);
      expect(seen).assertEqual(0);
      await reader.read(ref, apply);
      expect(api.requests[1].query).assertEqual('platform=taobao');
      expect(api.requests[1].pathParams['product_key']).assertEqual(ITEM);
      expect(seen).assertEqual(3);
    });
  });
}
