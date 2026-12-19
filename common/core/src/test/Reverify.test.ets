import { describe, expect, it } from '@ohos/hypium';
import {
  AccountPhase, AccountResultInput, ApiOperation, ApiOperations, DeletionOutcomePolicy, EffectKind,
  ErrorActionInput, ErrorActionMapper, ErrorActionState, HuaweiAccountRules, KeyEnd, PendingKeyStore,
  ReplayKind, Reverify, RoutePolicy, SensitiveOutcome, ThirdPartyAuthAdapter, ThirdPartyAuthKind,
  ThirdPartyAuthResult, WithdrawBlockGuide
} from '../../Index';
import { HeldPort } from './OpenPurchaseIntegration.test';

const ID_MODE = '{"required":true,"method":"id_number","providers":[],"fail_limit":5,"fail_remaining":4}';
const OAUTH = '{"required":true,"method":"oauth","providers":["apple","huawei","wechat"],"fail_limit":5,"fail_remaining":2}';
const FORM = '0'.repeat(17) + 'x';

class TestAdapter implements ThirdPartyAuthAdapter {
  readonly provider: string;
  state: string = 'nonce';
  received: string = '';
  issued: number = 0;
  available: boolean = true;
  cancelled: boolean = false;

  constructor(name: string) {
    this.provider = name;
  }

  adapterAvailable(): boolean {
    return this.available;
  }

  installed(): boolean {
    return this.available;
  }

  authorize(nonce: string): Promise<ThirdPartyAuthResult> {
    this.received = nonce;
    this.issued++;
    return Promise.resolve(this.cancelled ? ThirdPartyAuthResult.of(ThirdPartyAuthKind.CANCELLED) :
      new ThirdPartyAuthResult(ThirdPartyAuthKind.CREDENTIAL, 'wechat-code', this.state, null, 'huawei-code'));
  }
}

class Scenario {
  readonly api: HeldPort = new HeldPort();
  valid: boolean = true;
  readonly wechat = new TestAdapter('wechat');
  readonly huawei = new TestAdapter('huawei');
  key: number = 0;
  passed: number = 0;
  readonly flow: Reverify;

  constructor() {
    this.flow = new Reverify(this.api, (): boolean => this.valid, [this.wechat, this.huawei], (): string =>
      'key-' + String(++this.key));
    this.flow.onPassed = (): void => { this.passed++; };
  }

  async load(reply: string): Promise<void> {
    const task = this.flow.load();
    const calls = this.api.ofOp('getReverify');
    calls[calls.length - 1].ok(reply);
    await task;
  }

  async finishAttempt(): Promise<void> {
    const attempts = this.api.ofOp('createOauthAttempt');
    attempts[attempts.length - 1].ok('{"nonce":"nonce","attempt_id":"attempt"}');
    for (let i = 0; i < 6; i++) {
      await Promise.resolve();
    }
  }
}

export default function reverifyTest(): void {
  describe('Reverify', () => {
    it('rv_allowed_origins_new_action_only', 0, () => {
      for (const name of ['createWithdrawal', 'savePayoutAccount', 'submitRealname', 'requestDeletion',
        'mergeAccount', 'reverifyByOauth', 'reverifyByIdNumber', 'getMe']) {
        const op = ApiOperations.byId(name) as ApiOperation;
        const effect = ErrorActionMapper.map(new ErrorActionInput(10010, {}, op, {}, false,
          new ErrorActionState('supported', 'full', '1.0.0')));
        const allowed = ['createWithdrawal', 'savePayoutAccount', 'submitRealname', 'requestDeletion'].includes(name);
        expect(effect.effectKindRaw === EffectKind.NAVIGATE).assertEqual(allowed);
        expect(effect.route === 'Reverify').assertEqual(allowed);
        expect(effect.registerPending).assertFalse();
        expect(effect.replayRaw).assertEqual(ReplayKind.NONE);
      }
      expect(RoutePolicy.NO_PENDING_ACTION_ROUTES.includes('Reverify')).assertTrue();
      expect(RoutePolicy.dropsAllParams('Reverify')).assertTrue();
      expect(WithdrawBlockGuide.of(10010, null)['route']).assertEqual('Reverify');
    });

    it('rv_withdraw_payout_deletion_fresh_keys_only_except_unknown', 0, () => {
      for (const unknown of [true, false]) {
        for (const op of [SensitiveOutcome.OP_WITHDRAW, SensitiveOutcome.OP_PAYOUT]) {
          const out = SensitiveOutcome.of(op, SensitiveOutcome.SUBMIT, unknown,
            JSON.parse('{"kind":"error","code":10010}') as Record<string, Object>);
          expect(out['keyEnds']).assertEqual(!unknown);
          expect(out['nextSubmitNewKey']).assertEqual(!unknown);
        }
        const input = AccountResultInput.fromJson(AccountPhase.APPLY, 403, 10010, null, null, null);
        const outcome = DeletionOutcomePolicy.decide(AccountPhase.APPLY, input, 'settings', unknown);
        expect(outcome.nextKey).assertEqual(unknown ? KeyEnd.SAME : KeyEnd.NEW);
      }
      expect(PendingKeyStore.holdsKey('requestDeletion', 'envelope_10010', false)).assertFalse();
    });

    it('rv_invalid_id_or_double_tap_never_sends_second_compare', 0, async () => {
      const s = new Scenario();
      await s.load(ID_MODE);
      for (const invalid of ['', FORM + '\n', FORM.substring(1), 'X'.repeat(18)]) {
        await s.flow.submitId(invalid);
      }
      const first = s.flow.submitId(FORM);
      await s.flow.submitId(FORM);
      const calls = s.api.ofOp('reverifyByIdNumber');
      expect(calls.length).assertEqual(1);
      expect(calls[0].request.body).assertEqual('{"id_no":"' + FORM.toUpperCase() + '"}');
      expect(calls[0].request.idempotencyKey).assertEqual('key-1');
      calls[0].fail(20005, '{"fail_limit":5,"fail_remaining":2}');
      await first;
      expect(s.flow.message.includes('2')).assertTrue();
      const next = s.flow.submitId(FORM);
      const latest = s.api.ofOp('reverifyByIdNumber')[1];
      expect(latest.request.idempotencyKey).assertEqual('key-2');
      latest.fail(20005, '{"fail_limit":5,"fail_remaining":0}');
      await next;
      expect(s.flow.mode).assertEqual('manual');
      await s.flow.submitId(FORM);
      expect(s.api.ofOp('reverifyByIdNumber').length).assertEqual(2);
      expect(s.passed).assertEqual(0);
    });

    it('rv_incomplete_or_lost_result_requires_fresh_status_no_retry', 0, async () => {
      const s = new Scenario();
      await s.load(ID_MODE);
      const task = s.flow.submitId(FORM);
      s.api.ofOp('reverifyByIdNumber')[0].ok('{"passed":false}');
      await task;
      expect(s.flow.mode).assertEqual('failed');
      await s.flow.submitId(FORM);
      expect(s.api.ofOp('reverifyByIdNumber').length).assertEqual(1);
      await s.load('{"required":false,"method":null,"providers":[],"fail_limit":null,"fail_remaining":null}');
      expect(s.passed).assertEqual(1);
      expect(s.api.ofOp('createWithdrawal').length).assertEqual(0);
    });

    it('rv_unavailable_providers_or_limit_are_manual', 0, async () => {
      for (const reply of [OAUTH, ID_MODE.replace('"fail_remaining":4', '"fail_remaining":0'),
        '{"required":true,"method":"manual"}']) {
        const s = new Scenario();
        s.wechat.available = false;
        s.huawei.available = false;
        await s.load(reply);
        expect(s.flow.mode).assertEqual('manual');
        await s.flow.authorize('wechat');
        expect(s.api.ofOp('createOauthAttempt').length).assertEqual(0);
      }
    });

    it('rv_nonce_bound_only_for_reverify_no_login_or_step_up', 0, async () => {
      expect(HuaweiAccountRules.reverifyLive()).assertTrue();
      for (const name of ['wechat', 'huawei']) {
        const s = new Scenario();
        await s.load(OAUTH);
        expect(s.flow.providers.length).assertEqual(2);
        await s.flow.authorize('apple');
        const task = s.flow.authorize(name);
        const call = s.api.ofOp('createOauthAttempt')[0];
        expect(call.request.body).assertEqual('{"purpose":"reverify","provider":"' + name + '"}');
        await s.finishAttempt();
        const adapter = name === 'wechat' ? s.wechat : s.huawei;
        expect(adapter.received).assertEqual('nonce');
        const submit = s.api.ofOp('reverifyByOauth')[0];
        const field = name === 'wechat' ? '"code":"wechat-code"' : '"authorization_code":"huawei-code"';
        expect(submit.request.body).assertEqual('{"provider":"' + name + '","attempt_id":"attempt",' + field + '}');
        submit.ok('{"passed":true}');
        await task;
        expect(s.passed).assertEqual(1);
        await s.flow.authorize(name);
        expect(s.api.ofOp('createOauthAttempt').length).assertEqual(1);
        expect(s.api.ofOp('loginByHuawei').length + s.api.ofOp('loginByWechat').length +
          s.api.ofOp('stepUp').length).assertEqual(0);
      }
    });

    it('rv_cancel_mismatch_change_account_or_left_never_submit', 0, async () => {
      for (const reason of ['cancel', 'mismatch', 'logout', 'leave', 'unavailable']) {
        const s = new Scenario();
        await s.load(OAUTH);
        const task = s.flow.authorize('wechat');
        s.wechat.cancelled = reason === 'cancel';
        s.wechat.state = reason === 'mismatch' ? 'bad' : 'nonce';
        s.valid = reason !== 'logout';
        s.wechat.available = reason !== 'unavailable';
        if (reason === 'leave') {
          s.flow.leave();
        }
        await s.finishAttempt();
        await task;
        expect(s.api.ofOp('reverifyByOauth').length).assertEqual(0);
        expect(s.passed).assertEqual(0);
      }
    });

    it('rv_server_changed_manual_and_stale_success_do_not_pop', 0, async () => {
      for (const stale of [false, true]) {
        const s = new Scenario();
        await s.load(ID_MODE);
        const task = s.flow.submitId(FORM);
        const call = s.api.ofOp('reverifyByIdNumber')[0];
        if (stale) {
          s.valid = false;
          call.ok('{"passed":true}');
        } else {
          call.fail(10010, '{"method":"manual"}');
        }
        await task;
        if (!stale) {
          expect(s.flow.mode).assertEqual('manual');
        }
        expect(s.passed).assertEqual(0);
      }
    });
  });
}
