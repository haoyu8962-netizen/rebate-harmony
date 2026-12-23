// 2026-11-14 起普通提现不再申请短信验证。其余三项不变，四个操作都必须有敏感操作幂等保护。
import { describe, expect, it } from '@ohos/hypium';
import { ApiOperations, DefaultTexts } from 'generated';
import {
  ApiRequest, EffectKind, LocalRejectReason, NetworkHeaders, PendingKeyStore, SensitiveOutcome,
  TransportFailure, TransportRequest, TransportResponse, WalletRecord, WalletDraftTexts
} from '../../Index';
import { envelope, header, Rig } from './NetworkTestRig';

const WITHDRAW: string = 'createWithdrawal';
const BODY: string = '{"amount_fen":1000}';

function failed(code: number): WalletRecord {
  const result: WalletRecord = {};
  result['kind'] = 'error';
  result['code'] = code;
  return result;
}

export default function sensitiveContractTest() {
  describe('SensitiveContract', () => {
    it('sensitive_four_pending_operations_but_only_three_require_sms', 0, () => {
      for (const id of ['createWithdrawal', 'bindPhone', 'savePayoutAccount', 'requestDeletion']) {
        const op = ApiOperations.byId(id);
        expect(op?.signed).assertTrue();
        expect(op?.idempotent).assertTrue();
        expect(PendingKeyStore.applies(id)).assertTrue();
        if (id === WITHDRAW) {
          expect(op?.stepUp === null).assertTrue();
          expect(op?.sensitiveAction).assertEqual('withdraw');
        } else {
          expect(op?.stepUp !== null).assertTrue();
          expect(op?.sensitiveAction).assertEqual(op?.stepUp);
        }
      }
      expect(PendingKeyStore.applies('recordConsent')).assertFalse();
      expect(PendingKeyStore.applies('getPrivacySettings')).assertFalse();
    });

    it('sensitive_withdraw_keeps_key_and_signature_and_never_sends_cached_token', 0, async () => {
      const rig = new Rig();
      let calls = 0;
      rig.server.handler = (_req: TransportRequest): Promise<TransportResponse> => {
        calls++;
        if (calls === 1) {
          return Promise.resolve(TransportResponse.failed(TransportFailure.TIMEOUT));
        }
        return Promise.resolve(calls === 2 ? envelope(10003, '{}') : envelope(0, '{}'));
      };
      const req = new ApiRequest(WITHDRAW, {}, '', BODY);
      req.stepUpToken = 'legacy-local-test-value';
      const first = await rig.client.request(req);
      const key = first.idempotencyKey as string;
      expect(key.length > 0).assertTrue();
      expect(rig.pending.state(key).stateRaw).assertEqual('unknown');
      const duplicate = await rig.client.request(new ApiRequest(WITHDRAW, {}, '', BODY));
      expect(duplicate.localRejectReason).assertEqual(LocalRejectReason.PENDING_KEY_UNRESOLVED);
      const invalid = await rig.client.confirmPending(key);
      expect(invalid.effect?.effectKindRaw).assertEqual(EffectKind.GENERIC_ERROR);
      expect(rig.pending.state(key).stateRaw).assertEqual('unknown');
      expect(calls).assertEqual(2);
      const confirmed = await rig.client.confirmPending(key, 'legacy-local-test-value');
      expect(confirmed.ok).assertTrue();
      expect(calls).assertEqual(3);
      for (const request of rig.server.received) {
        expect(header(request, NetworkHeaders.STEP_UP_TOKEN) === undefined).assertTrue();
        expect(header(request, NetworkHeaders.IDEMPOTENCY_KEY)).assertEqual(key);
        expect((header(request, NetworkHeaders.SIGN) ?? '').length > 0).assertTrue();
        expect(request.body).assertEqual(BODY);
      }
      expect(rig.pending.state(key).stateRaw).assertEqual('done');
    });

    it('sensitive_withdraw_abandon_uses_original_operation_and_unknown_key', 0, async () => {
      const rig = new Rig();
      let calls = 0;
      rig.server.handler = (_req: TransportRequest): Promise<TransportResponse> => {
        calls++;
        return Promise.resolve(calls === 1 ? TransportResponse.failed(TransportFailure.TIMEOUT) :
          envelope(0, '{"outcome":"abandoned"}'));
      };
      const first = await rig.client.request(new ApiRequest(WITHDRAW, {}, '', BODY));
      const key = first.idempotencyKey as string;
      await rig.client.abandonPending(key);
      const body = JSON.parse(rig.server.received[1].body ?? '{}') as Record<string, Object>;
      expect(body['action']).assertEqual('withdraw');
      expect(body['idempotency_key']).assertEqual(key);
      expect(rig.pending.state(key).stateRaw).assertEqual('done');
    });

    it('sensitive_unexpected_challenge_keeps_unknown_key_and_payout_still_uses_sms', 0, () => {
      const pending = SensitiveOutcome.of(SensitiveOutcome.OP_WITHDRAW, SensitiveOutcome.CONFIRM, true, failed(10003));
      expect(pending['actionRaw']).assertEqual(SensitiveOutcome.SHOW_ERROR_KEEP_PENDING);
      expect(pending['keyEnds']).assertFalse();
      expect(pending['nextSubmitNewKey']).assertFalse();
      const payout = SensitiveOutcome.of(SensitiveOutcome.OP_PAYOUT, SensitiveOutcome.SUBMIT, false, failed(10003));
      expect(payout['actionRaw']).assertEqual(SensitiveOutcome.STEP_UP);
      const vendor = SensitiveOutcome.of(SensitiveOutcome.OP_PAYOUT, SensitiveOutcome.SUBMIT, false, failed(50301));
      expect(WalletDraftTexts.has(SensitiveOutcome.BANK_VENDOR_KEY)).assertTrue();
      expect(vendor['textKey']).assertEqual(SensitiveOutcome.BANK_VENDOR_KEY);
      expect(DefaultTexts.text(SensitiveOutcome.BANK_VENDOR_KEY) !== DefaultTexts.text('error.50301')).assertTrue();
    });
  });
}
