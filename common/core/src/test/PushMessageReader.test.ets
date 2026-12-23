import { describe, expect, it } from '@ohos/hypium';
import { PushLanding, PushLookupKind, PushLookupResult, PushMessageReader } from '../../Index';
import { HeldPort } from './OpenPurchaseIntegration.test';

const ID: string = '0199a3b4-5c6d-7e8f-9a0b-1c2d3e4f5a13';
const MESSAGE: string = '{"message_id":"' + ID + '","title":"title","body":"message","route":' +
  '{"route":"OrderDetail","params":{"order_id":"this-order"}}}';

export default function pushMessageReaderTest(): void {
  describe('PushMessageReader', () => {
    it('push_lookup_current_id_only_read_route_no_mark_as_read', 0, async () => {
      const api = new HeldPort();
      const flow = new PushMessageReader(api, (): boolean => true);
      const pending = flow.read(ID);
      const call = api.ofOp('getMessage')[0];
      expect(call.request.pathParams['message_id']).assertEqual(ID);
      expect(call.request.body === null).assertTrue();
      call.ok(MESSAGE);
      const result = await pending;
      expect(result.kind).assertEqual(PushLookupKind.FOUND);
      expect(result.route).assertEqual('OrderDetail');
      expect(JSON.stringify(result.params)).assertEqual('{"order_id":"this-order"}');
      expect(api.ofOp('markMessagesRead').length).assertEqual(0);
    });

    it('push_lookup_payload_never_injects_route_or_url', 0, async () => {
      const api = new HeldPort();
      const flow = new PushMessageReader(api, (): boolean => true);
      for (const invalid of ['', ID + '\n', '../Orders', 'https://example.com', '{"route":"Wallet"}',
        ID + ID]) {
        expect((await flow.read(invalid)).kind).assertEqual(PushLookupKind.FAILED);
      }
      expect(api.ofOp('getMessage').length).assertEqual(0);
    });

    it('push_lookup_no_route_unknown_or_other_message_defaults_to_messages', 0, async () => {
      const api = new HeldPort();
      const flow = new PushMessageReader(api, (): boolean => true);
      const landing = new PushLanding((key: string): Promise<PushLookupResult> => flow.read(key));
      let i = 0;
      for (const bad of [MESSAGE.replace(ID, 'other'), '{"message_id":"' + ID + '","route":null}',
        '{"message_id":"' + ID + '","route":{"route":"Wallet","params":[123]}}']) {
        const pending = landing.lookUp(ID);
        await Promise.resolve();
        api.ofOp('getMessage')[i++].ok(bad);
        expect((await pending).route).assertEqual('Messages');
      }
      const unknown = flow.read(ID);
      api.ofOp('getMessage')[i].fail(30701);
      expect((await unknown).kind).assertEqual(PushLookupKind.NOT_FOUND);
    });

    it('push_lookup_cancel_previous_and_drop_after_logout', 0, async () => {
      const api = new HeldPort();
      let current = true;
      const flow = new PushMessageReader(api, (): boolean => current);
      const p = flow.read(ID);
      const q = flow.read(ID);
      const calls = api.ofOp('getMessage');
      expect(calls[0].cancelled).assertTrue();
      calls[0].ok(MESSAGE);
      expect((await p).kind).assertEqual(PushLookupKind.FAILED);
      current = false;
      calls[1].ok(MESSAGE);
      expect((await q).kind).assertEqual(PushLookupKind.FAILED);
      expect((await flow.read(ID)).kind).assertEqual(PushLookupKind.FAILED);
      expect(api.ofOp('getMessage').length).assertEqual(2);
    });
  });
}
