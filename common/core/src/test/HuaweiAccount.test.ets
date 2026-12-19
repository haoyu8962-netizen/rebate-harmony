import { describe, expect, it } from '@ohos/hypium';
import { ApiOperation, ApiOperations } from 'generated';
import {
  HuaweiAccountRules, LoginFirstScreen, OneTapLoginPort, QuickLoginCredentialKind, QuickLoginDeps, QuickLoginFallback,
  QuickLoginFlow, TransportRequest, TransportResponse
} from '../../Index';
import { DebugHuaweiQuickLogin, DebugHuaweiQuickLoginScene } from '../staging/ets/login/DebugHuaweiLogin';
import { OAuthFixture } from './App05bFixture';
import { envelope } from './NetworkTestRig';

class AccountPage {
  readonly fx = new OAuthFixture();
  readonly port = new DebugHuaweiQuickLogin((): string => DebugHuaweiQuickLoginScene.PHONE);
  readonly flow: QuickLoginFlow;
  grants: number = 0;
  submissions: number = 0;
  updates: number = 0;
  consent: boolean = true;

  constructor() {
    this.fx.rig.server.handler = (r: TransportRequest): Promise<TransportResponse> => {
      if (r.url.includes('/auth/oauth-attempts')) {
        this.grants++;
        return Promise.resolve(envelope(0, '{"attempt_id":"sample-attempt"}'));
      }
      this.submissions++;
      return Promise.resolve(envelope(20001, '{}'));
    };
    const d = new QuickLoginDeps(this.port, this.fx.rig.client, this.fx.service, this.fx.oauth,
      (): boolean => true, (): boolean => this.consent);
    d.clock = (): number => this.fx.rig.nowMillis;
    d.delay = (_millis: number): Promise<void> => new Promise<void>((_resolve: () => void): void => {});
    this.flow = new QuickLoginFlow(d);
    this.flow.changed = (): void => { this.updates++; };
  }
}

export default function huaweiAccountTest(): void {
  describe('HuaweiAccountRules', () => {
    it('huawei_button_needs_two_real_signed_operations_never_placeholder_or_oauth', 0, () => {
      const attempt = ApiOperations.byId('createOauthAttempt');
      expect(HuaweiAccountRules.supports(OneTapLoginPort.OPERATION, attempt)).assertFalse();
      expect(HuaweiAccountRules.supports(ApiOperations.byId('loginByHuawei'), attempt)).assertFalse();
      expect(HuaweiAccountRules.supports(undefined, attempt)).assertFalse();
      const op = new ApiOperation(OneTapLoginPort.OPERATION_ID, 'POST', OneTapLoginPort.PATH, 'none', true,
        false, null, [], ['full'], 'false', false);
      expect(HuaweiAccountRules.supports(op, attempt)).assertTrue();
      expect(HuaweiAccountRules.supports(op, undefined)).assertFalse();
    });

    it('huawei_phone_must_be_masked_and_for_the_same_request', 0, () => {
      const masked = '139****0000';
      expect(HuaweiAccountRules.anonymous('id', 'id', masked).anonymousPhone).assertEqual(masked);
      expect(HuaweiAccountRules.anonymous('id', 'other', masked).anonymousPhone).assertNull();
      expect(HuaweiAccountRules.anonymous('id', 'id', '13900000000').anonymousPhone).assertNull();
      expect(HuaweiAccountRules.anonymous('id', 'id', undefined).fallback).assertEqual(QuickLoginFallback.NO_PHONE);
      expect(HuaweiAccountRules.anonymous('id', 'id', masked + ' x').anonymousPhone).assertNull();
    });

    it('huawei_errors_do_not_consume_credentials_or_log_secrets', 0, () => {
      expect(HuaweiAccountRules.prefetchError(1001502001).fallback).assertEqual(QuickLoginFallback.NOT_LOGGED_IN);
      expect(HuaweiAccountRules.prefetchError(1001502014).fallback).assertEqual(QuickLoginFallback.NO_PERMISSION);
      expect(HuaweiAccountRules.prefetchError(1001500003).fallback).assertEqual(QuickLoginFallback.UNSUPPORTED);
      expect(HuaweiAccountRules.credential(1001502012, 'unused').kind).assertEqual(QuickLoginCredentialKind.CANCELLED);
      expect(HuaweiAccountRules.credential(1005300001, undefined).kind)
        .assertEqual(QuickLoginCredentialKind.AGREEMENT_NOT_ACCEPTED);
      expect(HuaweiAccountRules.credential(0, '').kind).assertEqual(QuickLoginCredentialKind.ERROR);
      expect(HuaweiAccountRules.credential(0, 'credential_value').toString().includes('credential_value')).assertFalse();
    });

    it('huawei_first_screen_sync_closing_with_confirmation_drops_late_callback', 0, async () => {
      const page = new AccountPage();
      await page.flow.start();
      expect(page.updates > 0).assertTrue();
      expect(page.flow.screen).assertEqual(LoginFirstScreen.QUICK_LOGIN);
      await page.port.tap();
      expect(page.flow.confirm !== null).assertTrue();
      expect(page.grants).assertEqual(1);
      page.flow.leave();
      const seen = page.updates;
      await page.flow.confirmAgree();
      await page.port.tap();
      expect(page.updates).assertEqual(seen);
      expect(page.flow.anonymousPhone).assertNull();
      expect(page.flow.confirm).assertNull();
      expect(page.submissions).assertEqual(0);
    });

    it('huawei_no_privacy_no_prefetch_no_credentials', 0, async () => {
      const page = new AccountPage();
      page.consent = false;
      await page.flow.start();
      await page.port.tap();
      expect(page.flow.screen).assertEqual(LoginFirstScreen.PHONE_PAGE);
      expect(page.grants + page.submissions).assertEqual(0);
    });
  });
}
