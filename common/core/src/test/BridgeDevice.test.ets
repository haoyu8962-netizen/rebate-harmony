import { describe, expect, it } from '@ohos/hypium';
import {
  BridgeCall, BridgeCode, BridgeDevice, BridgeHandlers, BridgeJson, BridgePageSession, BridgeRouteOpening,
  BridgeWire, CustomerServiceEntry, CustomerServicePorts, GuardDecision, GuardDecisionKind, MeRecord, PhotoResult,
  PhotoSummary, UpdateState
} from '../../Index';

class BridgeCsPort implements CustomerServicePorts {
  installed: string = 'unknown';
  presented: number = 0;
  opened: number = 0;
  url: string = '';
  kfUrl(): string | null {
    return 'https://support.example.com/kf';
  }

  wechatInstalled(): string {
    return this.installed;
  }

  openExternal(url: string): Promise<boolean> {
    this.opened++;
    this.url = url;
    return Promise.resolve(true);
  }

  copy(_text: string): Promise<boolean> {
    return Promise.resolve(true);
  }

  openHelp(): void {}

  present(_decision: MeRecord): void {
    this.presented++;
  }

  dismiss(): void {}
}

export default function bridgeDeviceTest(): void {
  describe('BridgeDevice', () => {
    it('bridge_product_opens_only_product_after_receipt_same_parameters', 0, async () => {
      let executed = '';
      const params: BridgeJson = {};
      params['platform'] = 'jd';
      params['product_key'] = 'key';
      params['item_ref'] = 'ref';
      const open = BridgeHandlers.productAfterReply((route: string, received: BridgeJson,
        update: UpdateState): BridgeRouteOpening => {
        expect(received['item_ref']).assertEqual('ref');
        expect(update).assertEqual(UpdateState.UNKNOWN);
        return new BridgeRouteOpening(new GuardDecision(GuardDecisionKind.OPEN_READONLY, route, ''),
          (): void => { executed = route; });
      });
      const result = await open(new BridgeCall('x', 'trade.openProduct', params, UpdateState.UNKNOWN));
      expect(executed).assertEqual('');
      expect(result.dataJson).assertEqual('{"opened":true}');
      if (result.afterReply !== null) {
        result.afterReply();
      }
      expect(executed).assertEqual('ProductDetail');
    });

    it('bridge_zero_success_carries_items_only_never_a_success', 0, () => {
      const zero = BridgeDevice.images(new PhotoSummary([new PhotoResult(0, 'failed', 'too_large')]));
      expect(zero.code).assertEqual(90500);
      expect(BridgeWire.failure('x', zero.code, zero.dataJson).includes('"reason":"too_large"')).assertTrue();
      const cancel = new PhotoResult(0, 'cancelled');
      expect(BridgeDevice.images(new PhotoSummary([cancel])).code).assertEqual(BridgeCode.CANCELLED);
      const partial = BridgeDevice.images(new PhotoSummary([cancel, new PhotoResult(1, 'saved')]));
      expect(partial.code).assertEqual(0);
      expect(partial.dataJson.includes('"succeeded":1')).assertTrue();
      expect(BridgeDevice.images(null).code).assertEqual(90500);
    });

    it('bridge_preview_defaults_to_zero_rejects_out_of_range', 0, () => {
      const params: BridgeJson = {};
      params['urls'] = ['https://cdn.example.com/a'];
      const call = new BridgeCall('x', 'media.previewImage', params, UpdateState.OK);
      expect(BridgeDevice.previewIndex(call)).assertEqual(0);
      params['index'] = 1;
      expect(BridgeDevice.previewIndex(call)).assertEqual(-1);
    });

    it('bridge_only_declared_target_scheme_never_unknown_or_browser', 0, () => {
      expect(BridgeDevice.declaredScheme('demo://view', ['demo'])).assertTrue();
      expect(BridgeDevice.declaredScheme('demo://view', undefined)).assertFalse();
      expect(BridgeDevice.declaredScheme('demo://view', ['other'])).assertFalse();
      expect(BridgeDevice.declaredScheme('https://example.com', ['https'])).assertFalse();
      expect(BridgeDevice.declaredScheme('couli://Home', ['couli'])).assertFalse();
      expect(BridgeDevice.declaredScheme('demo://test\n', ['demo'])).assertFalse();
      expect(BridgeDevice.app(false, 'unknown').dataJson).assertEqual('{"opened":false,"installed":"unknown"}');
    });

    it('bridge_support_requires_a_native_tap_and_keeps_url_opaque', 0, async () => {
      const port = new BridgeCsPort();
      const cs = new CustomerServiceEntry(port);
      const response = cs.openFromWeb((): boolean => true);
      expect(port.presented).assertEqual(1);
      expect(port.opened).assertEqual(0);
      expect(await cs.openFromWeb((): boolean => true)).assertFalse();
      expect(await cs.openWechat('WebPage')).assertTrue();
      expect(await response).assertTrue();
      expect(port.url).assertEqual('https://support.example.com/kf');
    });

    it('bridge_support_missing_app_or_expiration_never_opens', 0, async () => {
      const port = new BridgeCsPort();
      const cs = new CustomerServiceEntry(port);
      port.installed = 'no';
      expect(await cs.openFromWeb((): boolean => true)).assertFalse();
      expect(port.presented).assertEqual(1);
      cs.close();
      port.installed = 'unknown';
      const owner = (): boolean => true;
      const response = cs.openFromWeb(owner);
      cs.cancelWeb((): boolean => true);
      expect(cs.decision !== null).assertTrue();
      cs.cancelWeb(owner);
      expect(await response).assertFalse();
      expect(cs.decision === null).assertTrue();
      expect(port.opened).assertEqual(0);
    });

    it('bridge_page_revocation_always_invalidates_before_native_cleanup', 0, () => {
      const page = new BridgePageSession((): string => '12345678901234567890');
      const token = page.rotate();
      let invalidated = false;
      page.onChanged = (): void => {
        invalidated = !page.verify(token);
        throw new Error('test');
      };
      page.invalidate();
      expect(invalidated).assertTrue();
      expect(page.verify(token)).assertFalse();
    });
  });
}
