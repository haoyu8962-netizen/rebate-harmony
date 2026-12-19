// 当前敏感操作边界的自测。真实控制器和 ApiClient，只替换最后的传输端，不访问账户或资金。
import { describe, expect, it } from '@ohos/hypium';
import { DefaultTexts } from 'generated';
import {
  NetworkHeaders, PayoutAccountController, PayoutPhase, RouteRequest, RouteSource, SensitiveOutcome, SessionTokenSet,
  StepUpActions, StepUpController, TransportFailure, TransportRequest, TransportResponse, WithdrawController, WithdrawPhase
} from '../../Index';
import { envelope, header } from './NetworkTestRig';
import { bizReply, CONSENT_PATH, RealnameFixture, SUBMIT_PATH } from './RealnameRig';
import { NOW, openWithdraw, pathOf, rulesJson, settle, WalletFixture, withdrawal } from './WalletIntegration.test';

const CREATE: string = 'POST /v1/withdrawals';
const SAVE: string = 'PUT /v1/me/payout-account';
const CREATED: string = '2026-10-12T10:30:00+08:00';

function accepted(): TransportResponse {
  return envelope(0, withdrawal('W9', 'PENDING_REVIEW', 1000, CREATED, ',"channel_order_id":null'));
}

async function prepared(f: WalletFixture): Promise<WithdrawController> {
  f.router.open(RouteRequest.of('Wallet', RouteSource.IN_APP));
  f.router.open(RouteRequest.of('Withdraw', RouteSource.IN_APP));
  const c = await openWithdraw(f);
  c.fillQuick(1000, c.snapshot.version);
  await settle();
  return c;
}

function noVerification(f: WalletFixture): void {
  expect(f.count('/v1/auth/sms-codes')).assertEqual(0);
  expect(f.count('/v1/auth/step-up')).assertEqual(0);
  expect(header(f.last(CREATE), NetworkHeaders.STEP_UP_TOKEN) === undefined).assertTrue();
}

export default function walletCurrentTest(): void {
  describe('WalletCurrent', () => {
    it('withdrawal_success_without_sms_notifies_only_the_bound_account_and_replaces_the_page', 0, async () => {
      const f = new WalletFixture();
      f.reply(CREATE, (_r: TransportRequest): TransportResponse => accepted());
      const page = await prepared(f);
      const owner = f.scope();
      const dirty: string[] = [];
      const off = f.session.subscribeWalletDirty((scope: string): void => {
        dirty.push(scope);
      });
      expect(page.submit()).assertTrue();
      expect(page.submit()).assertFalse();
      await settle();
      expect(page.snapshot.phase).assertEqual(WithdrawPhase.DONE);
      expect(page.snapshot.stepUpAction === null).assertTrue();
      expect(f.count(CREATE)).assertEqual(1);
      noVerification(f);
      expect(dirty.length).assertEqual(1);
      expect(dirty[0]).assertEqual(owner);
      expect(f.stack.names.join(',')).assertEqual('Wallet,WithdrawRecords');
      expect(f.stack.topParams()['withdrawal_id']).assertEqual('W9');
      expect(f.rig.client.pendingFor('createWithdrawal') === null).assertTrue();
      off();
    });
    it('late_success_never_refreshes_another_login_even_with_the_same_account_id', 0, async () => {
      for (const account of ['user-1', 'user-2']) {
        const f = new WalletFixture();
        f.reply(CREATE, (_r: TransportRequest): null => null);
        const page = await prepared(f);
        const before = f.session.walletDirtyVersion;
        const dirty: string[] = [];
        const off = f.session.subscribeWalletDirty((scope: string): void => {
          dirty.push(scope);
        });
        expect(page.submit()).assertTrue();
        await settle();
        f.rig.tokens.save(new SessionTokenSet('next-' + account, 'refresh-' + account, 'full', account));
        f.rig.client.onSessionChanged();
        f.held[f.held.length - 1].resolve(accepted());
        await settle();
        expect(dirty.length).assertEqual(0);
        expect(f.session.walletDirtyVersion).assertEqual(before);
        expect(f.stack.names.includes('WithdrawRecords')).assertFalse();
        off();
      }
    });
    it('unknown_waits_for_the_user_and_confirms_same_key_body_without_token', 0, async () => {
      const f = new WalletFixture();
      f.reply(CREATE, (_r: TransportRequest): TransportResponse => TransportResponse.failed(TransportFailure.TIMEOUT));
      const page = await prepared(f);
      expect(page.submit()).assertTrue();
      await settle();
      expect(page.snapshot.phase).assertEqual(WithdrawPhase.PENDING);
      expect(page.submit()).assertFalse();
      noVerification(f);
      const original = f.last(CREATE);
      const key = header(original, NetworkHeaders.IDEMPOTENCY_KEY);
      expect((key ?? '').length > 0).assertTrue();
      f.reply(CREATE, (_r: TransportRequest): TransportResponse => accepted());
      await settle();
      expect(f.count(CREATE)).assertEqual(1);
      const revision = page.snapshot.pendingVersion;
      expect(page.confirm(revision)).assertTrue();
      expect(page.confirm(revision)).assertFalse();
      expect(page.abandon(revision)).assertFalse();
      await settle();
      expect(f.count(CREATE)).assertEqual(2);
      expect(header(f.last(CREATE), NetworkHeaders.IDEMPOTENCY_KEY)).assertEqual(key);
      expect(f.last(CREATE).body).assertEqual(original.body);
      noVerification(f);
      expect(page.snapshot.phase).assertEqual(WithdrawPhase.DONE);
    });
    it('legacy_10003_does_not_start_withdrawal_sms_or_automatic_resubmit', 0, async () => {
      const f = new WalletFixture();
      f.reply(CREATE, (_r: TransportRequest): TransportResponse => envelope(10003, '{}'));
      const page = await prepared(f);
      expect(page.submit()).assertTrue();
      await settle();
      expect(page.snapshot.phase).assertEqual(WithdrawPhase.EDITING);
      expect(page.createStepUp() === null).assertTrue();
      expect(f.count(CREATE)).assertEqual(1);
      noVerification(f);
    });
    it('step_up_actions_are_limited_to_the_three_declared_contract_values', 0, async () => {
      for (const action of ['withdraw', 'payout_account', '', 'unknown']) {
        const f = new WalletFixture();
        f.session.sync();
        const panel = new StepUpController(f.deps(), action, 'user-1');
        expect(panel.send()).assertFalse();
        panel.setCode('123456');
        expect(panel.verify()).assertFalse();
        await settle();
        expect(f.count('/v1/auth/sms-codes')).assertEqual(0);
        expect(f.count('/v1/auth/step-up')).assertEqual(0);
        panel.close();
      }
      for (const action of ['payout_account_change', 'phone_change', 'account_deletion']) {
        expect(StepUpActions.allowedIn(false, action)).assertTrue();
        expect(StepUpActions.allowedIn(true, action)).assertEqual(action === 'account_deletion');
      }
    });
    it('permitted_sms_requests_bind_the_user_and_never_upload_a_phone_number', 0, async () => {
      for (const action of ['payout_account_change', 'phone_change', 'account_deletion']) {
        const f = new WalletFixture();
        f.phone = 'bound';
        f.session.sync();
        const panel = new StepUpController(f.deps(), action, 'user-1');
        expect(panel.send()).assertTrue();
        await settle();
        const request = f.last('/v1/auth/sms-codes');
        const body = JSON.parse(request.body ?? '{}') as Record<string, Object>;
        expect(Object.keys(body).sort().join(',')).assertEqual('action,purpose');
        expect(body['action']).assertEqual(action);
        expect(body['purpose']).assertEqual('step_up');
        expect((header(request, NetworkHeaders.AUTHORIZATION) ?? '').startsWith('Bearer ')).assertTrue();
        expect(panel.snapshot.sent).assertTrue();
        panel.close();
        const reopened = new StepUpController(f.deps(), action, 'user-1');
        expect(reopened.send()).assertFalse();
        await settle();
        expect(f.count('/v1/auth/sms-codes')).assertEqual(1);
        reopened.close();
      }
    });
    it('blocked_wallet_never_writes_or_sends_sms_before_or_after_realname_success', 0, async () => {
      for (const verified of [false, true]) {
        const f = new RealnameFixture();
        f.phone = null;
        f.contract = null;
        f.reply('/v1/withdrawals/rules', (_r: TransportRequest): TransportResponse =>
          envelope(0, rulesJson(null, '{"can_withdraw":false,"block_code":10004,"block_reason":null}')));
        if (verified) {
          const form = f.open();
          f.fill(form);
          expect(f.submit(form)).assertTrue();
          await f.drain();
          expect(form.snapshot.done).assertTrue();
          expect(f.posts(SUBMIT_PATH).length).assertEqual(1);
          expect(f.posts(CONSENT_PATH).length).assertEqual(1);
        }
        const page = await openWithdraw(f);
        page.setInput('10');
        await settle();
        expect(page.submit()).assertFalse();
        expect(page.createStepUp() === null).assertTrue();
        expect(page.guide()?.['route']).assertEqual('LaborAgreement');
        for (const action of ['withdraw', 'payout_account_change']) {
          const panel = new StepUpController(f.deps(), action, 'user-1');
          expect(panel.send()).assertFalse();
          expect(action === 'withdraw' ? panel.snapshot.scopeDenied : panel.snapshot.noPhone).assertTrue();
          panel.close();
        }
        await settle();
        const writes = f.rig.server.received.filter((request: TransportRequest): boolean =>
          request.method !== 'GET' && pathOf(request) !== SUBMIT_PATH && pathOf(request) !== CONSENT_PATH);
        expect(writes.length).assertEqual(0);
      }
    });
    it('identity_vendor_unavailable_uses_current_realname_copy_only_for_verification', 0, async () => {
      for (const failedAtConsent of [true, false]) {
        const f = new RealnameFixture();
        if (failedAtConsent) {
          f.consentReply = bizReply(50301);
        } else {
          f.script = [bizReply(50301)];
        }
        const page = f.open();
        f.fill(page);
        expect(f.submit(page)).assertTrue();
        await f.drain();
        const banner = page.snapshot.banner;
        const vendor = DefaultTexts.text('error.50301.realname_vendor') ?? '';
        expect(vendor.length > 0).assertTrue();
        expect(banner?.textKey).assertEqual(failedAtConsent ? 'error.50001' : 'error.50301.realname_vendor');
        expect((banner?.text ?? '').startsWith(vendor)).assertEqual(!failedAtConsent);
        expect((banner?.text ?? '').includes('123456')).assertTrue();
        expect((banner?.text ?? '').includes('{')).assertFalse();
      }
    });
    it('payout_vendor_failure_keeps_account_form_and_requires_a_new_key_for_manual_retry', 0, async () => {
      const f = new WalletFixture();
      f.reply('/v1/me/payout-account', (_r: TransportRequest): TransportResponse => envelope(0, '{}'));
      f.reply(SAVE, (_r: TransportRequest): TransportResponse => envelope(50301, '{}'));
      f.router.open(RouteRequest.of('PayoutAccount', RouteSource.IN_APP));
      f.session.sync();
      const page = new PayoutAccountController(f.deps());
      page.onShown();
      await settle();
      page.setField('alipay_logon_id', '13800135678');
      page.setField('payee_name', '测试三');
      const summary = '{"alipay_logon_id":"13800135678","payout_method":"alipay"}';
      let previous = '';
      for (let i = 0; i < 2; i++) {
        f.session.tokens.put('payout_account_change', 'user-1', 'local-test', NOW + 300000, '', summary);
        expect(page.save()).assertTrue();
        await settle();
        expect(header(f.last(SAVE), NetworkHeaders.STEP_UP_TOKEN)).assertEqual('local-test');
        const banner = page.snapshot.banner;
        expect(banner?.textKey).assertEqual(SensitiveOutcome.BANK_VENDOR_KEY);
        const label = DefaultTexts.text(SensitiveOutcome.BANK_VENDOR_KEY) ?? '';
        expect(label.length > 0 && (banner?.text ?? '').startsWith(label)).assertTrue();
        expect(banner?.showTrace6).assertTrue();
        expect(page.snapshot.phase).assertEqual(PayoutPhase.FORM);
        expect(page.snapshot.form.alipayLogonId).assertEqual('13800135678');
        expect(page.canSave).assertTrue();
        expect(f.rig.client.pendingFor('savePayoutAccount') === null).assertTrue();
        const key = header(f.last(SAVE), NetworkHeaders.IDEMPOTENCY_KEY) ?? '';
        expect(key.length > 0 && key !== previous).assertTrue();
        previous = key;
      }
    });
  });
}
