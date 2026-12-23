// 登录没成功时待绑定邀请码放回还是清掉（BR-INV-04 细则，负责人 2026-12-23）：没发出、或验证码错误 / 过期的放回；其余已发出的不放回。
// 真实 ApiClient、LoginService、OneTapLoginService；假服务像真实传输层一样在发出前核对 admit。
import { describe, it, expect } from '@ohos/hypium';
import {
  LegalVersions, LoginOutcome, PendingInviteCode, TakenInvite, TransportRequest, TransportResponse
} from '../../Index';
import { OneTapAttempt, OneTapLoginService } from '../main/ets/login/OneTapLoginService';
import { Deferred, envelope, flush } from './NetworkTestRig';
import { OAuthFixture, oauthLoginData } from './App05bFixture';

const CONSENT_AT: number = 1790661600000;
const PHONE: string = '13800138000';
const CODE_K: string = 'K7M2QX';
const CODE_P: string = 'P3N8WZ';
const SMS_PATH: string = '/v1/auth/login/sms';
const ONE_TAP_PATH: string = '/v1/auth/login/one-tap';

class Fixture {
  readonly fx: OAuthFixture = new OAuthFixture();
  readonly pending: PendingInviteCode = new PendingInviteCode();
  readonly oneTap: OneTapLoginService;
  /** 登录请求的应答；其余请求按 OAuthFixture 的缺省应答。 */
  reply: () => Promise<TransportResponse> = (): Promise<TransportResponse> =>
    Promise.resolve(envelope(0, oauthLoginData(false)));

  /** 传输层发出前核对之前调用。 */
  beforeAdmit: () => void = (): void => {
  };

  constructor() {
    this.fx.service.pendingInvite = this.pending;
    this.oneTap = new OneTapLoginService(this.fx.rig.client, this.fx.service, new LegalVersions(3, 2));
    this.fx.rig.server.handler = (r: TransportRequest): Promise<TransportResponse> => {
      if (r.url.indexOf('/v1/auth/login/') >= 0) {
        this.beforeAdmit();
      }
      if (!r.admit()) {
        return Promise.resolve(TransportResponse.failed('cancelled'));
      }
      return r.url.indexOf('/v1/auth/login/') >= 0 ? this.reply() : this.fx.answer(r);
    };
    this.pending.set(CODE_K);
  }

  sms(restricted: boolean = false): Promise<LoginOutcome> {
    return this.fx.service.login(PHONE, '123456', CONSENT_AT, '', restricted);
  }

  sentInvite(path: string): string | null {
    const body: Record<string, Object> = JSON.parse(this.fx.rig.server.last(path).body ?? '{}') as Record<string, Object>;
    const code: Object | undefined = body['invite_code'];
    return code === undefined ? null : code as string;
  }
}

export default function inviteKeptOnFailedLoginTest() {
  describe('InviteKeptOnFailedLogin', () => {
    it('wrong_or_expired_sms_code_keeps_the_invite_and_the_next_login_carries_it', 0, async () => {
      for (const code of [20002, 20003]) {
        const f: Fixture = new Fixture();
        f.reply = (): Promise<TransportResponse> => Promise.resolve(envelope(code, '{}'));
        await f.sms();
        expect(f.sentInvite(SMS_PATH)).assertEqual(CODE_K);
        expect(f.pending.peek()).assertEqual(CODE_K);
        f.reply = (): Promise<TransportResponse> => Promise.resolve(envelope(0, oauthLoginData(false)));
        expect((await f.sms()).stateRaw).assertEqual(LoginOutcome.LOGGED_IN);
        expect(f.sentInvite(SMS_PATH)).assertEqual(CODE_K);
        expect(f.pending.peek()).assertNull();
      }
    });

    it('sms_login_stopped_on_the_phone_keeps_the_invite', 0, async () => {
      const f: Fixture = new Fixture();
      const device: string | null = f.fx.rig.credentials.device;
      f.fx.rig.credentials.device = null;
      expect((await f.sms()).stateRaw).assertEqual('service_error');
      expect(f.fx.rig.server.count(SMS_PATH)).assertEqual(0);
      expect(f.pending.peek()).assertEqual(CODE_K);
      f.fx.rig.credentials.device = device;
      expect((await f.sms()).stateRaw).assertEqual(LoginOutcome.LOGGED_IN);
      expect(f.sentInvite(SMS_PATH)).assertEqual(CODE_K);
    });

    it('one_tap_stopped_on_the_phone_keeps_the_invite_and_sms_login_carries_it', 0, async () => {
      const f: Fixture = new Fixture();
      const attempt: OneTapAttempt | null = await f.oneTap.createAttempt();
      expect(attempt !== null).assertTrue();
      const device: string | null = f.fx.rig.credentials.device;
      f.fx.rig.credentials.device = null;
      await f.oneTap.loginHuawei(attempt as OneTapAttempt, 'hw-code', CONSENT_AT, false);
      expect(f.fx.rig.server.count(ONE_TAP_PATH)).assertEqual(0);
      expect(f.pending.peek()).assertEqual(CODE_K);
      f.fx.rig.credentials.device = device;
      await f.sms();
      expect(f.sentInvite(SMS_PATH)).assertEqual(CODE_K);
    });

    it('one_tap_answered_or_lost_does_not_put_the_invite_back', 0, async () => {
      const replies: TransportResponse[] = [envelope(20002, '{}'), envelope(20004, '{}'), envelope(50001, '{}'),
        TransportResponse.failed('timeout')];
      for (const reply of replies) {
        const f: Fixture = new Fixture();
        const attempt: OneTapAttempt | null = await f.oneTap.createAttempt();
        f.reply = (): Promise<TransportResponse> => Promise.resolve(reply);
        await f.oneTap.loginHuawei(attempt as OneTapAttempt, 'hw-code', CONSENT_AT, false);
        expect(f.sentInvite(ONE_TAP_PATH)).assertEqual(CODE_K);
        expect(f.pending.peek()).assertNull();
      }
    });

    it('sms_login_with_an_unknown_or_other_result_does_not_put_the_invite_back', 0, async () => {
      const replies: TransportResponse[] = [envelope(50001, '{}'), envelope(44001, '{}'), envelope(10007, '{"stage":"processing"}'),
        TransportResponse.failed('disconnect'), TransportResponse.failed('timeout'), envelope(0, '{}')];
      for (const reply of replies) {
        const f: Fixture = new Fixture();
        f.reply = (): Promise<TransportResponse> => Promise.resolve(reply);
        expect((await f.sms()).stateRaw === LoginOutcome.LOGGED_IN).assertFalse();
        expect(f.sentInvite(SMS_PATH)).assertEqual(CODE_K);
        expect(f.pending.peek()).assertNull();
      }
    });

    it('leaving_the_page_after_the_request_went_out_does_not_put_the_invite_back', 0, async () => {
      const f: Fixture = new Fixture();
      const held: Deferred = new Deferred();
      f.reply = (): Promise<TransportResponse> => held.promise;
      const running: Promise<LoginOutcome> = f.sms();
      await flush();
      expect(f.fx.rig.server.count(SMS_PATH)).assertEqual(1);
      f.fx.service.invalidateAttempt();
      expect((await running).stateRaw).assertEqual(LoginOutcome.STALE);
      expect(f.pending.peek()).assertNull();
      held.resolve(envelope(20002, '{}'));
      await flush();
      expect(f.pending.peek()).assertNull();
    });

    it('a_replay_stopped_on_the_phone_counts_as_sent', 0, async () => {
      // 第一次已写出、收到 10402；重新注册后凭据又不可用，重放没写出：整个调用仍算发出过。
      const f: Fixture = new Fixture();
      f.reply = (): Promise<TransportResponse> => Promise.resolve(envelope(10402, '{}'));
      f.fx.rig.registrar.result = (): Promise<boolean> => {
        f.fx.rig.credentials.device = null;
        return Promise.resolve(true);
      };
      expect((await f.sms()).stateRaw).assertEqual('service_error');
      expect(f.fx.rig.registrar.calls).assertEqual(1);
      expect(f.fx.rig.server.count(SMS_PATH)).assertEqual(1);
      expect(f.pending.peek()).assertNull();
    });

    it('a_resend_stopped_at_the_last_check_counts_as_sent', 0, async () => {
      // 第一次已写出、收到 10401 校时重签；第二次在发出前最后核对时用户已取消勾选，没写出：仍算发出过。
      const f: Fixture = new Fixture();
      const attempt: OneTapAttempt | null = await f.oneTap.createAttempt();
      let consent: number | null = CONSENT_AT;
      let tries: number = 0;
      f.beforeAdmit = (): void => {
        tries++;
        if (tries === 2) {
          consent = null;
        }
      };
      const headers: Record<string, string> = {};
      headers['Date'] = new Date(f.fx.rig.nowMillis + 600000).toUTCString();
      f.reply = (): Promise<TransportResponse> => Promise.resolve(envelope(10401, '{}', headers));
      const outcome: LoginOutcome = await f.oneTap.loginHuawei(attempt as OneTapAttempt, 'hw-code', CONSENT_AT, false,
        (): number | null => consent);
      expect(tries).assertEqual(2);
      expect(outcome.stateRaw).assertEqual(LoginOutcome.AGREEMENT_REQUIRED);
      expect(f.pending.peek()).assertNull();
    });

    it('unchecking_before_the_first_send_keeps_the_invite', 0, async () => {
      const f: Fixture = new Fixture();
      const attempt: OneTapAttempt | null = await f.oneTap.createAttempt();
      let consent: number | null = CONSENT_AT;
      f.beforeAdmit = (): void => {
        consent = null;
      };
      const outcome: LoginOutcome = await f.oneTap.loginHuawei(attempt as OneTapAttempt, 'hw-code', CONSENT_AT, false,
        (): number | null => consent);
      expect(outcome.stateRaw).assertEqual(LoginOutcome.AGREEMENT_REQUIRED);
      expect(f.pending.peek()).assertEqual(CODE_K);
    });

    it('changes_made_while_the_request_is_out_win_over_putting_back', 0, async () => {
      const changes: ((p: PendingInviteCode) => void)[] = [
        (p: PendingInviteCode): void => p.clear(),
        (p: PendingInviteCode): void => {
          p.set(CODE_P);
        },
        (p: PendingInviteCode): void => {
          p.set(CODE_P);
          p.remove();
        }
      ];
      const kept: (string | null)[] = [null, CODE_P, null];
      for (let i: number = 0; i < changes.length; i++) {
        const f: Fixture = new Fixture();
        const held: Deferred = new Deferred();
        f.reply = (): Promise<TransportResponse> => held.promise;
        const running: Promise<LoginOutcome> = f.sms();
        await flush();
        changes[i](f.pending);
        held.resolve(envelope(20002, '{}'));
        expect((await running).stateRaw).assertEqual('code_error');
        expect(String(i) + ' ' + (f.pending.peek() ?? 'null')).assertEqual(String(i) + ' ' + (kept[i] ?? 'null'));
      }
    });

    it('restricted_login_neither_takes_nor_puts_back', 0, async () => {
      const f: Fixture = new Fixture();
      const held: Deferred = new Deferred();
      f.reply = (): Promise<TransportResponse> => held.promise;
      const running: Promise<LoginOutcome> = f.sms(true);
      await flush();
      expect(f.sentInvite(SMS_PATH)).assertNull();
      // 请求在途时码就一直在：不是先取走、失败后再放回。
      expect(f.pending.peek()).assertEqual(CODE_K);
      held.resolve(envelope(20002, '{}'));
      await running;
      expect(f.pending.peek()).assertEqual(CODE_K);
    });

    it('put_back_works_once_and_survives_only_the_recovery_cleanup', 0, () => {
      const p: PendingInviteCode = new PendingInviteCode();
      p.set(CODE_K);
      const taken: TakenInvite = p.takeForRequest();
      p.keepDuring((): void => p.clear());
      p.putBack(taken);
      expect(p.peek()).assertEqual(CODE_K);
      p.clear();
      p.putBack(taken);
      expect(p.peek()).assertNull();
      // 取走后撤回同意（清空），再重新同意并补做清理：旧码不回来。
      p.set(CODE_K);
      const before: TakenInvite = p.takeForRequest();
      p.clear();
      p.keepDuring((): void => p.clear());
      p.putBack(before);
      expect(p.peek()).assertNull();
      const none: TakenInvite = p.takeForRequest();
      p.putBack(none);
      expect(p.peek()).assertNull();
    });
  });
}
