// 撤回同意的本机清理失败、之后又重新同意：四个登录入口都要提示，并且再清一次后用户能登录。真实 PrivacyGate、WithdrawalCleanupRun、
// ApiClient 与登录执行器；不连任何地址。
import { describe, it, expect } from '@ohos/hypium';
import {
  ApiClient, ApiClientDeps, ApiRequest, ApiResult, AuthFeedback, CleanReport, LegalVersions, LocalDataCleaner, LocalDataCleanerRegistry, LoginOutcome,
  MemoryPrivacyStore, OAuthLoginOutcome, OAuthProvider, PendingInviteCode, PrivacyDecision, PrivacyGate,
  PrivacyWithdrawalCleaners, RetryScheduler, SendCodeOutcome, WithdrawalCleanupRun
} from '../../Index';
import { OneTapAttempt, OneTapLoginService } from '../main/ets/login/OneTapLoginService';
import { Deferred, envelope, flush } from './NetworkTestRig';
import { OAuthFixture } from './App05bFixture';

const CONSENT_AT: number = 1790661600000;
const PHONE: string = '13800138000';
const SMS_CODES: string = '/v1/auth/sms-codes';

/** 请求进客户端那一刻先调用 onEnter：用来在提交边界上改本机状态。 */
class EnterClient extends ApiClient {
  onEnter: () => void = (): void => {
  };

  request(request: ApiRequest): Promise<ApiResult> {
    this.onEnter();
    return super.request(request);
  }
}

/** 退避重试从不到期：恢复不能靠等。 */
class NeverScheduler implements RetryScheduler {
  schedule(_delayMillis: number, _action: () => void): void {
  }
}

/** 设备身份清理项：broken 时删不掉；gates 里有等待时先停住（用来让两次清理重叠）。 */
class DeviceCleaner implements LocalDataCleaner {
  readonly name: string = PrivacyWithdrawalCleaners.DEVICE_IDENTITY;
  broken: boolean = false;
  calls: number = 0;
  readonly gates: Promise<void>[] = [];
  private readonly wipe: () => void;

  constructor(wipe: () => void) {
    this.wipe = wipe;
  }

  async clean(): Promise<void> {
    this.calls++;
    const gate: Promise<void> | undefined = this.gates.shift();
    if (gate !== undefined) {
      await gate;
    }
    if (this.broken) {
      throw new Error('device identity not deleted');
    }
    this.wipe();
  }
}

/** 撤回意图写不进去的存储。 */
class FlakyStore extends MemoryPrivacyStore {
  intentBroken: boolean = false;

  persistWithdrawalIntent(): void {
    if (this.intentBroken) {
      throw new Error('intent not saved');
    }
    super.persistWithdrawalIntent();
  }
}

/** 与 AppPrivacy + AppLogin 同一套接线。 */
class Recovery {
  readonly fx: OAuthFixture = new OAuthFixture();
  readonly pending: PendingInviteCode = new PendingInviteCode();
  readonly registry: LocalDataCleanerRegistry = new LocalDataCleanerRegistry();
  readonly store: FlakyStore = new FlakyStore();
  readonly gate: PrivacyGate = new PrivacyGate(this.store, (): number => CONSENT_AT, '1');
  readonly cleaner: DeviceCleaner;
  readonly run: WithdrawalCleanupRun;
  registrations: number = 0;
  done: number = 0;
  cleared: number = 0;

  constructor() {
    this.cleaner = new DeviceCleaner((): void => {
      this.fx.rig.credentials.device = null;
      this.fx.rig.credentials.secret = null;
    });
    this.registry.register(this.cleaner);
    PrivacyWithdrawalCleaners.registerPlaceholders(this.registry);
    // ClipboardController.installCleaner 的清理前第一步会清空待绑定码。
    this.registry.setBeforeClear('clipboard', (): void => this.pending.clear());
    this.run = new WithdrawalCleanupRun(this.registry);
    this.run.onDone = (_r: CleanReport): void => {
      this.done++;
      this.gate.withdrawalCleanupDone();
    };
    this.gate.onWithdrawalCleared = (): void => {
      this.cleared++;
      this.sync();
      this.gate.resumeAfterCleanup();
    };
    this.gate.withdrawalCleanup = (): void => {
      this.run.runFor(this.gate, this.pending);
    };
    this.gate.retryScheduler = new NeverScheduler();
    this.gate.registerDeviceRegistration((): Promise<boolean> => {
      this.registrations++;
      if (!this.gate.credentialsReadable()) {
        return Promise.resolve(false);
      }
      this.fx.rig.credentials.device = 'device-new';
      this.fx.rig.credentials.secret = 'test-only.install.device-a';
      return Promise.resolve(true);
    });
    this.fx.service.pendingInvite = this.pending;
    this.fx.service.onCredentialsUnreadable = (): void => this.recover();
    this.gate.coldStart(CONSENT_AT);
    this.agree();
  }

  /** AppPrivacy.recoverWithdrawalCleanup。 */
  recover(): void {
    this.pending.keepDuring((): void => {
      this.gate.retryPendingWithdrawalCleanup();
    });
  }

  /** AppPrivacy.agree。 */
  agree(): void {
    this.recover();
    this.gate.agree(CONSENT_AT);
    this.sync();
    this.gate.onConsented(CONSENT_AT);
  }

  withdraw(): void {
    this.gate.withdraw(CONSENT_AT);
    this.sync();
  }

  sync(): void {
    this.fx.rig.context.readable = this.gate.credentialsReadable();
    this.fx.rig.context.privacyRaw = this.gate.state(CONSENT_AT).decisionRaw;
  }
}

export default function loginCleanupRecoveryTest() {
  describe('LoginCleanupRecovery', () => {
    it('unreadable_credentials_are_told_on_every_login_entry_and_trigger_one_cleanup_each', 0, async () => {
      const f: OAuthFixture = new OAuthFixture(null, null, (d: ApiClientDeps): ApiClient => new EnterClient(d));
      let retries: number = 0;
      f.service.onCredentialsUnreadable = (): void => {
        retries++;
      };
      const oneTap: OneTapLoginService = new OneTapLoginService(f.rig.client, f.service, new LegalVersions(3, 2));
      const attempt: OneTapAttempt | null = await oneTap.createAttempt();
      expect(attempt !== null).assertTrue();
      const before: number = f.rig.server.received.length;
      f.rig.context.readable = false;

      const sent: SendCodeOutcome = await f.service.sendCode(PHONE);
      expect(sent.stateRaw).assertEqual('service_error');
      expect(sent.textKey).assertEqual('error.50001');
      expect(retries).assertEqual(1);

      const sms: LoginOutcome = await f.service.login(PHONE, '123456', CONSENT_AT, '', false);
      expect(sms.stateRaw).assertEqual('service_error');
      expect(sms.textKey).assertEqual('error.50001');
      expect(retries).assertEqual(2);

      const wechat: OAuthLoginOutcome = await f.oauth.loginWith(OAuthProvider.WECHAT, CONSENT_AT);
      expect(AuthFeedback.ofOAuth(wechat).kind).assertEqual(AuthFeedback.TOAST);
      expect(wechat.stateRaw).assertEqual('service_error');
      expect(wechat.textKey).assertEqual('error.50001');
      expect(retries).assertEqual(3);

      // 一键登录：提交前就不可读的按归属变了作废；这里测提交那一刻才被拦下。
      f.rig.context.readable = true;
      (f.rig.client as EnterClient).onEnter = (): void => {
        f.rig.context.readable = false;
      };
      const huawei: LoginOutcome = await oneTap.loginHuawei(attempt as OneTapAttempt, 'hw-code', CONSENT_AT, false);
      expect(huawei.stateRaw).assertEqual('service_error');
      expect(huawei.textKey).assertEqual('error.50001');
      expect(retries).assertEqual(4);
      expect(f.rig.server.received.length).assertEqual(before);
    });

    it('other_local_rejections_stay_silent_and_do_not_clean', 0, async () => {
      const f: OAuthFixture = new OAuthFixture();
      let retries: number = 0;
      f.service.onCredentialsUnreadable = (): void => {
        retries++;
      };
      f.rig.context.settled = false;
      expect((await f.service.sendCode(PHONE)).stateRaw).assertEqual(LoginOutcome.STALE);
      f.rig.context.settled = true;
      f.rig.credentials.device = null;
      expect((await f.service.sendCode(PHONE)).stateRaw).assertEqual('service_error');
      expect(retries).assertEqual(0);
    });

    it('a_throwing_cleanup_still_tells_the_user', 0, async () => {
      const f: OAuthFixture = new OAuthFixture();
      f.service.onCredentialsUnreadable = (): void => {
        throw new Error('cleanup unavailable');
      };
      f.rig.context.readable = false;
      expect((await f.service.sendCode(PHONE)).textKey).assertEqual('error.50001');
    });

    it('agreeing_again_finishes_the_failed_cleanup_and_login_works_at_once', 0, async () => {
      const r: Recovery = new Recovery();
      await flush();
      r.cleaner.broken = true;
      r.withdraw();
      await flush();
      expect(r.gate.credentialsReadable()).assertFalse();
      r.cleaner.broken = false;
      r.agree();
      await flush();
      expect(r.gate.state(CONSENT_AT).decisionRaw).assertEqual(PrivacyDecision.CONSENTED);
      expect(r.gate.credentialsReadable()).assertTrue();
      expect(r.fx.rig.credentials.device).assertEqual('device-new');
      expect((await r.fx.service.sendCode(PHONE)).stateRaw).assertEqual('code_sent');
      expect(r.fx.rig.server.count(SMS_CODES)).assertEqual(1);
    });

    it('tapping_login_retries_the_cleanup_and_the_next_tap_sends_the_code', 0, async () => {
      const r: Recovery = new Recovery();
      await flush();
      r.cleaner.broken = true;
      r.withdraw();
      await flush();
      r.agree();
      await flush();
      expect(r.gate.credentialsReadable()).assertFalse();
      // 存储一直坏着：每次点都有提示，请求不发出。
      expect((await r.fx.service.sendCode(PHONE)).textKey).assertEqual('error.50001');
      await flush();
      expect(r.gate.credentialsReadable()).assertFalse();
      // 重新同意之后用户又确认了一个邀请码；存储恢复后点登录，这次仍提示，但清理与设备注册都补上，码还在。
      expect(r.pending.set('K7M2QX')).assertTrue();
      r.cleaner.broken = false;
      const registered: number = r.registrations;
      expect((await r.fx.service.sendCode(PHONE)).textKey).assertEqual('error.50001');
      await flush();
      expect(r.gate.credentialsReadable()).assertTrue();
      expect(r.registrations).assertEqual(registered + 1);
      expect(r.pending.peek()).assertEqual('K7M2QX');
      expect(r.fx.rig.server.count(SMS_CODES)).assertEqual(0);
      expect((await r.fx.service.sendCode(PHONE)).stateRaw).assertEqual('code_sent');
      expect(r.fx.rig.server.count(SMS_CODES)).assertEqual(1);
    });

    it('sms_login_blocked_by_the_cleanup_keeps_the_invite_for_the_next_try', 0, async () => {
      const r: Recovery = new Recovery();
      await flush();
      r.cleaner.broken = true;
      r.withdraw();
      await flush();
      r.agree();
      await flush();
      expect(r.pending.set('K7M2QX')).assertTrue();
      r.cleaner.broken = false;
      // 这次被没做完的清理拦下：补做清理会同步清空容器，请求取走的码仍要放回。
      expect((await r.fx.service.login(PHONE, '123456', CONSENT_AT, '', false)).textKey).assertEqual('error.50001');
      await flush();
      expect(r.fx.rig.server.count('/v1/auth/login/sms')).assertEqual(0);
      expect(r.pending.peek()).assertEqual('K7M2QX');
      await r.fx.service.login(PHONE, '123456', CONSENT_AT, '', false);
      const body: Record<string, Object> =
        JSON.parse(r.fx.rig.server.last('/v1/auth/login/sms').body ?? '{}') as Record<string, Object>;
      expect(body['invite_code'] as string).assertEqual('K7M2QX');
    });

    it('foreground_cleanup_keeps_the_invite_confirmed_after_consenting_again', 0, async () => {
      const r: Recovery = new Recovery();
      await flush();
      r.cleaner.broken = true;
      expect(r.pending.set('K7M2QX')).assertTrue();
      r.withdraw();
      expect(r.pending.peek()).assertNull();
      await flush();
      r.agree();
      await flush();
      expect(r.pending.set('K7M2QX')).assertTrue();
      // 回前台（AppPrivacy.retryWithdrawalCleanup）：补清理还是失败、之后成功，码都在。
      expect(r.gate.retryPendingWithdrawalCleanup()).assertTrue();
      await flush();
      expect(r.gate.credentialsReadable()).assertFalse();
      expect(r.pending.peek()).assertEqual('K7M2QX');
      r.cleaner.broken = false;
      expect(r.gate.retryPendingWithdrawalCleanup()).assertTrue();
      await flush();
      expect(r.gate.credentialsReadable()).assertTrue();
      expect(r.pending.peek()).assertEqual('K7M2QX');
      // 再次撤回：照常清掉。
      r.withdraw();
      expect(r.pending.peek()).assertNull();
    });

    it('cleanup_started_by_the_late_save_keeps_the_invite_confirmed_after_consenting_again', 0, async () => {
      const r: Recovery = new Recovery();
      await flush();
      r.store.intentBroken = true;
      r.cleaner.broken = true;
      r.withdraw();
      await flush();
      r.agree();
      await flush();
      expect(r.pending.set('K7M2QX')).assertTrue();
      r.store.intentBroken = false;
      r.cleaner.broken = false;
      const calls: number = r.cleaner.calls;
      // 读凭据时补写成功，PrivacyGate 自己又发起一次清理。
      expect(r.gate.credentialsReadable()).assertFalse();
      expect(r.cleaner.calls).assertEqual(calls + 1);
      await flush();
      expect(r.gate.credentialsReadable()).assertTrue();
      expect(r.pending.peek()).assertEqual('K7M2QX');
    });

    it('overlapping_cleanups_finish_only_after_the_last_one', 0, async () => {
      const r: Recovery = new Recovery();
      await flush();
      r.cleaner.broken = true;
      r.withdraw();
      await flush();
      r.agree();
      await flush();
      r.cleaner.broken = false;
      const first: Deferred = new Deferred();
      const slow: Deferred = new Deferred();
      r.cleaner.gates.push(first.promise.then((): void => {
      }), slow.promise.then((): void => {
      }));
      r.recover();
      r.recover();
      await flush();
      first.resolve(envelope(0, '{}'));
      await flush();
      // 先结束的那次不宣布完成：否则设备先注册好，又被还在跑的这次删掉。
      expect(r.done).assertEqual(0);
      expect(r.gate.credentialsReadable()).assertFalse();
      slow.resolve(envelope(0, '{}'));
      await flush();
      expect(r.done).assertEqual(1);
      expect(r.gate.credentialsReadable()).assertTrue();
      expect(r.fx.rig.credentials.device).assertEqual('device-new');
    });

    it('intent_saved_right_when_the_cleanup_finishes_does_not_start_another_cleanup', 0, async () => {
      const r: Recovery = new Recovery();
      await flush();
      r.store.intentBroken = true;
      r.withdraw();
      await flush();
      r.agree();
      const calls: number = r.cleaner.calls;
      const registered: number = r.registrations;
      // 清理跑完、交付完成的那一刻存储恢复。
      r.run.onSettled = (): void => {
        r.store.intentBroken = false;
      };
      r.recover();
      await flush();
      expect(r.cleaner.calls).assertEqual(calls + 1);
      expect(r.cleared).assertEqual(1);
      expect(r.registrations).assertEqual(registered + 1);
      expect(r.gate.credentialsReadable()).assertTrue();
      expect(r.fx.rig.credentials.device).assertEqual('device-new');
    });

    it('intent_saved_long_after_the_cleanup_still_registers_the_device', 0, async () => {
      const r: Recovery = new Recovery();
      await flush();
      r.store.intentBroken = true;
      r.withdraw();
      await flush();
      r.agree();
      await flush();
      expect(r.gate.credentialsReadable()).assertFalse();
      expect(r.cleared).assertEqual(0);
      const calls: number = r.cleaner.calls;
      const registered: number = r.registrations;
      // 清理早已成功，只差写入；下一次读凭据时补上，设备注册要跟着恢复。
      r.store.intentBroken = false;
      expect(r.gate.credentialsReadable()).assertTrue();
      await flush();
      expect(r.cleaner.calls).assertEqual(calls);
      expect(r.cleared).assertEqual(1);
      expect(r.registrations).assertEqual(registered + 1);
      expect(r.fx.rig.credentials.device).assertEqual('device-new');
      expect((await r.fx.service.sendCode(PHONE)).stateRaw).assertEqual('code_sent');
    });

    it('an_earlier_success_does_not_release_credentials_while_a_new_cleanup_runs', 0, async () => {
      const r: Recovery = new Recovery();
      await flush();
      r.store.intentBroken = true;
      r.withdraw();
      await flush();
      // 第一次清理已成功、只差写入；重新同意又清一次，这次还没跑完时写入恢复。
      const slow: Deferred = new Deferred();
      r.cleaner.gates.push(slow.promise.then((): void => {
      }));
      r.agree();
      await flush();
      r.store.intentBroken = false;
      expect(r.gate.credentialsReadable()).assertFalse();
      await flush();
      expect(r.gate.credentialsReadable()).assertFalse();
      expect(r.cleared).assertEqual(0);
      slow.resolve(envelope(0, '{}'));
      await flush();
      expect(r.gate.credentialsReadable()).assertTrue();
      expect(r.cleared).assertEqual(1);
      expect(r.fx.rig.credentials.device).assertEqual('device-new');
    });

    it('one_retry_starts_one_cleanup_even_when_the_intent_is_saved_by_it', 0, async () => {
      const r: Recovery = new Recovery();
      await flush();
      r.store.intentBroken = true;
      r.cleaner.broken = true;
      r.withdraw();
      await flush();
      r.store.intentBroken = false;
      r.cleaner.broken = false;
      const calls: number = r.cleaner.calls;
      r.recover();
      await flush();
      expect(r.cleaner.calls).assertEqual(calls + 1);
      expect(r.gate.credentialsReadable()).assertTrue();
    });

    it('cleanup_finishing_in_basic_mode_does_not_register_the_device', 0, async () => {
      const r: Recovery = new Recovery();
      await flush();
      const registered: number = r.registrations;
      r.withdraw();
      await flush();
      expect(r.done).assertEqual(1);
      expect(r.gate.credentialsReadable()).assertTrue();
      expect(r.registrations).assertEqual(registered);
      expect(r.fx.rig.credentials.device).assertNull();
    });

    it('withdrawing_itself_still_drops_the_pending_invite', 0, async () => {
      const r: Recovery = new Recovery();
      await flush();
      r.pending.set('K7M2QX');
      r.withdraw();
      await flush();
      expect(r.pending.peek()).assertNull();
    });
  });
}
