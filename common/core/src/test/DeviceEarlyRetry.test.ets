// BR-ID-11（负责人 2026-12-23 确认）：设备注册退避等待期间，网络恢复、点登录 / 获取验证码各可提前补一次；同一时刻只有一次在进行，
// 失败后仍按原来的时间与间隔继续；20001 拒收的标识不重发，42901 限流时不提前。
import { describe, it, expect } from '@ohos/hypium';
import {
  ApiClient, ApiClientDeps, ApiRequest, ApiResult, DeviceRetryTrigger, LocalRejectReason, MemoryPrivacyStore, NetworkRecovery, PrivacyGate,
  SessionTokenSet, TransportFailure, TransportRequest, TransportResponse
} from '../../Index';
import { CapturingScheduler, RegistryRig, registered } from './ClientCoreIntegration.test';
import { envelope, flush, openLinkRequest, Rig } from './NetworkTestRig';

/** 每次注册的结果由测试决定何时、以什么结果回来。 */
class GateRig {
  readonly scheduler: CapturingScheduler = new CapturingScheduler();
  readonly attempts: ((ok: boolean) => void)[] = [];
  readonly gate: PrivacyGate = new PrivacyGate(new MemoryPrivacyStore(), (): number => 0, '1');

  constructor() {
    this.gate.retryScheduler = this.scheduler;
    this.gate.registerDeviceRegistration((): Promise<boolean> => new Promise<boolean>((resolve: (ok: boolean) => void): void => {
      this.attempts.push(resolve);
    }));
  }

  consent(): void {
    this.gate.agree(0);
    this.gate.onConsented(0);
  }

  async answer(ok: boolean): Promise<void> {
    this.attempts[this.attempts.length - 1](ok);
    await flush();
  }

  /** 断网首次打开：第一次注册失败，正在等第一段退避。 */
  async offlineFirstLaunch(): Promise<void> {
    this.consent();
    await this.answer(false);
    expect(this.attempts.length).assertEqual(1);
    expect(this.delays()).assertEqual('[1000]');
  }

  delays(): string {
    return JSON.stringify(this.scheduler.delays);
  }
}

/** 真实 DeviceRegistry + 假服务，接到闸门。 */
class WiredRig {
  readonly rr: RegistryRig = new RegistryRig();
  readonly scheduler: CapturingScheduler = new CapturingScheduler();
  readonly gate: PrivacyGate = new PrivacyGate(new MemoryPrivacyStore(), (): number => 0, '1');

  async launch(handler: (request: TransportRequest) => Promise<TransportResponse>): Promise<void> {
    this.rr.rig.server.handler = handler;
    this.gate.retryScheduler = this.scheduler;
    this.gate.deviceRetryHeld = (): boolean => this.rr.registry.rateLimited;
    this.gate.registerDeviceRegistration((): Promise<boolean> => this.rr.registry.register());
    this.gate.agree(0);
    this.gate.onConsented(0);
    await flush();
    await flush();
  }

  async early(trigger: DeviceRetryTrigger): Promise<void> {
    this.gate.retryDeviceRegistrationEarly(trigger);
    await flush();
    await flush();
  }

  sent(): number {
    return this.rr.devicesSent().length;
  }
}

export default function deviceEarlyRetryTest() {
  describe('DeviceEarlyRetry', () => {
    it('offline_first_launch_registers_as_soon_as_the_network_recovers', 0, async () => {
      const w: WiredRig = new WiredRig();
      await w.launch((_r: TransportRequest): Promise<TransportResponse> =>
      Promise.resolve(TransportResponse.failed(TransportFailure.DISCONNECT)));
      expect(w.rr.registry.deviceId()).assertNull();
      expect(JSON.stringify(w.scheduler.delays)).assertEqual('[1000]');
      const offline: number = w.sent();

      w.rr.rig.server.handler = (_r: TransportRequest): Promise<TransportResponse> => Promise.resolve(registered('dev-1'));
      const network: NetworkRecovery = new NetworkRecovery(NetworkRecovery.NONE, false,
        (): void => w.gate.retryDeviceRegistrationEarly(DeviceRetryTrigger.NETWORK_RECOVERED));
      network.available(100);
      await flush();
      await flush();
      expect(w.sent()).assertEqual(offline + 1);
      expect(w.rr.registry.deviceId()).assertEqual('dev-1');

      // 已注册：原定时间到点、再点登录都不再发。
      w.scheduler.runNext();
      await w.early(DeviceRetryTrigger.LOGIN_TAP);
      expect(w.sent()).assertEqual(offline + 1);
      expect(JSON.stringify(w.scheduler.delays)).assertEqual('[1000]');
    });

    it('repeated_taps_send_one_request_and_each_trigger_is_used_once_per_wait', 0, async () => {
      const g: GateRig = new GateRig();
      await g.offlineFirstLaunch();
      for (let i: number = 0; i < 5; i++) {
        g.gate.retryDeviceRegistrationEarly(DeviceRetryTrigger.LOGIN_TAP);
      }
      g.gate.retryDeviceRegistrationEarly(DeviceRetryTrigger.NETWORK_RECOVERED);
      expect(g.attempts.length).assertEqual(2);

      await g.answer(false);
      g.gate.retryDeviceRegistrationEarly(DeviceRetryTrigger.LOGIN_TAP);
      expect(g.attempts.length).assertEqual(2);
      // 进行中被忽略的那次不占名额。
      g.gate.retryDeviceRegistrationEarly(DeviceRetryTrigger.NETWORK_RECOVERED);
      expect(g.attempts.length).assertEqual(3);
      await g.answer(false);
      g.gate.retryDeviceRegistrationEarly(DeviceRetryTrigger.NETWORK_RECOVERED);
      expect(g.attempts.length).assertEqual(3);
    });

    it('failed_early_retry_keeps_the_original_schedule', 0, async () => {
      const g: GateRig = new GateRig();
      let waits: number = 0;
      g.gate.onDeviceRetryWait = (): void => {
        waits++;
      };
      await g.offlineFirstLaunch();
      expect(waits).assertEqual(1);
      g.gate.retryDeviceRegistrationEarly(DeviceRetryTrigger.LOGIN_TAP);
      await g.answer(false);
      expect(g.delays()).assertEqual('[1000]');
      expect(waits).assertEqual(1);

      g.scheduler.runNext();
      expect(g.attempts.length).assertEqual(3);
      await g.answer(false);
      expect(g.delays()).assertEqual('[1000,2000]');
      g.gate.retryDeviceRegistrationEarly(DeviceRetryTrigger.LOGIN_TAP);
      expect(g.attempts.length).assertEqual(4);
    });

    it('timer_due_while_early_retry_is_running_does_not_send_a_second_request', 0, async () => {
      const g: GateRig = new GateRig();
      await g.offlineFirstLaunch();
      g.gate.retryDeviceRegistrationEarly(DeviceRetryTrigger.NETWORK_RECOVERED);
      g.scheduler.runNext();
      await flush();
      expect(g.attempts.length).assertEqual(2);
      await g.answer(false);
      expect(g.delays()).assertEqual('[1000,2000]');
      g.scheduler.runNext();
      expect(g.attempts.length).assertEqual(3);
    });

    it('nothing_happens_before_consent_while_registering_or_when_held', 0, async () => {
      const g: GateRig = new GateRig();
      g.gate.retryDeviceRegistrationEarly(DeviceRetryTrigger.LOGIN_TAP);
      expect(g.attempts.length).assertEqual(0);
      g.consent();
      g.gate.retryDeviceRegistrationEarly(DeviceRetryTrigger.NETWORK_RECOVERED);
      expect(g.attempts.length).assertEqual(1);

      g.gate.deviceRetryHeld = (): boolean => true;
      await g.answer(false);
      g.gate.retryDeviceRegistrationEarly(DeviceRetryTrigger.LOGIN_TAP);
      expect(g.attempts.length).assertEqual(1);
      g.gate.deviceRetryHeld = (): boolean => false;
      g.gate.retryDeviceRegistrationEarly(DeviceRetryTrigger.LOGIN_TAP);
      expect(g.attempts.length).assertEqual(2);
    });

    it('withdrawal_and_environment_restart_drop_the_wait_and_late_results', 0, async () => {
      const g: GateRig = new GateRig();
      await g.offlineFirstLaunch();
      g.gate.retryDeviceRegistrationEarly(DeviceRetryTrigger.LOGIN_TAP);
      g.gate.withdraw(0);
      await g.answer(false);
      g.scheduler.runNext();
      g.gate.retryDeviceRegistrationEarly(DeviceRetryTrigger.NETWORK_RECOVERED);
      await flush();
      expect(g.attempts.length).assertEqual(2);
      expect(g.delays()).assertEqual('[1000]');

      const e: GateRig = new GateRig();
      await e.offlineFirstLaunch();
      e.gate.retryDeviceRegistrationEarly(DeviceRetryTrigger.LOGIN_TAP);
      const stale: (ok: boolean) => void = e.attempts[1];
      e.gate.restartDeviceRegistration(true);
      expect(e.attempts.length).assertEqual(3);
      stale(false);
      await flush();
      e.gate.retryDeviceRegistrationEarly(DeviceRetryTrigger.NETWORK_RECOVERED);
      expect(e.attempts.length).assertEqual(3);
      expect(e.delays()).assertEqual('[1000]');
    });

    it('credentials_lost_wait_can_also_be_cut_short', 0, async () => {
      const g: GateRig = new GateRig();
      g.consent();
      await g.answer(true);
      g.gate.restartDeviceRegistration(false);
      expect(g.attempts.length).assertEqual(1);
      g.gate.retryDeviceRegistrationEarly(DeviceRetryTrigger.LOGIN_TAP);
      expect(g.attempts.length).assertEqual(2);
      await g.answer(true);
      g.scheduler.runNext();
      expect(g.attempts.length).assertEqual(2);
      // 循环已结束：下次凭据丢失能重新起一轮。
      g.gate.restartDeviceRegistration(false);
      expect(g.delays()).assertEqual('[1000,1000]');
    });

    it('identifier_rejected_with_20001_is_not_sent_again', 0, async () => {
      const w: WiredRig = new WiredRig();
      await w.launch((_r: TransportRequest): Promise<TransportResponse> =>
      Promise.resolve(envelope(20001, '{"fields":["device_hash"]}')));
      expect(w.sent()).assertEqual(1);
      await w.early(DeviceRetryTrigger.LOGIN_TAP);
      await w.early(DeviceRetryTrigger.NETWORK_RECOVERED);
      expect(w.sent()).assertEqual(1);
    });

    it('rate_limited_registration_is_not_retried_early', 0, async () => {
      const w: WiredRig = new WiredRig();
      await w.launch((_r: TransportRequest): Promise<TransportResponse> => Promise.resolve(envelope(42901, '{}')));
      expect(w.rr.registry.rateLimited).assertTrue();
      expect(w.sent()).assertEqual(1);
      await w.early(DeviceRetryTrigger.LOGIN_TAP);
      expect(w.sent()).assertEqual(1);
      w.scheduler.runNext();
      await flush();
      expect(w.sent()).assertEqual(2);
      w.rr.registry.clear();
      expect(w.rr.registry.rateLimited).assertFalse();
    });

    it('only_login_calls_report_the_missing_device', 0, async () => {
      let reported: number = 0;
      const rig: Rig = new Rig(new SessionTokenSet('old-access', 'old-refresh', 'full', 'user-1'), null, null, null, null, null, null,
        null, null, (deps: ApiClientDeps): ApiClient => {
          deps.loginDeviceMissing = (): void => {
            reported++;
          };
          return new ApiClient(deps);
        });
      rig.credentials.device = null;
      rig.credentials.secret = null;
      const ids: string[] = ['sendSmsCode', 'createOauthAttempt', 'loginBySms', 'loginByWechat', 'loginByApple', 'loginByHuawei',
        'loginOneTap'];
      for (let i: number = 0; i < ids.length; i++) {
        const result: ApiResult = await rig.client.request(new ApiRequest(ids[i], {}, '', '{}'));
        expect(result.localRejectReason).assertEqual(LocalRejectReason.DEVICE_NOT_READY);
        expect(reported).assertEqual(i + 1);
      }
      const other: ApiResult = await rig.client.request(openLinkRequest());
      expect(other.localRejectReason).assertEqual(LocalRejectReason.DEVICE_NOT_READY);
      expect(reported).assertEqual(ids.length);
      expect(rig.server.received.length).assertEqual(0);
    });

    it('only_a_change_from_offline_to_online_counts_as_recovery', 0, () => {
      let recovered: number = 0;
      const network: NetworkRecovery = new NetworkRecovery(100, true, (): void => {
        recovered++;
      });
      network.available(100);
      network.available(101);
      // 旧网络晚到的断开。
      network.lost(100);
      network.available(101);
      expect(recovered).assertEqual(0);
      network.lost(101);
      network.available(102);
      expect(recovered).assertEqual(1);
      // 连上了但还上不了网 → 认证完成。
      network.capabilities(102, false);
      expect(recovered).assertEqual(1);
      network.capabilities(101, true);
      expect(recovered).assertEqual(1);
      network.capabilities(102, true);
      network.capabilities(102, true);
      expect(recovered).assertEqual(2);
      network.offline();
      network.available(102);
      expect(recovered).assertEqual(3);
    });
  });
}
