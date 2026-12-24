// 获取验证码被 42901 限流时的等待显示（BR-TEXT-14 细则「获取验证码被限流时的等待显示」）：文案分段在 SendWaitText，剩余秒数在
// LoginService.sendState，等待走完的播报在 BindPhoneAnnouncer.tick；登录页与绑手机页只按它们取字。
import { describe, it, expect } from '@ohos/hypium';
import {
  BindPhoneAnnouncer, LegalVersions, LoginHost, LoginPageFlow, LoginService, PhoneEntry, SendWaitText, SmsCountdown,
  TransportRequest, TransportResponse
} from '../../Index';
import { DefaultTexts } from 'generated';
import { envelope, flush, Rig } from './NetworkTestRig';

class QuietHost implements LoginHost {
  updateState(): string {
    return 'supported';
  }

  hasPendingAction(): boolean {
    return false;
  }

  closeLogin(): void {
  }

  resumePending(): void {
  }

  discardPending(): void {
  }

  enterForceUpdate(): void {
  }

  sessionChanged(): void {
  }

  sessionSynced(): void {
  }

  sessionEnded(): void {
  }
}

const PHONE: string = '13900000000';
const OTHER: string = '13800138000';
const SMS: string = '/v1/auth/sms-codes';

function shown(baseKey: string, sec: number): string {
  const wait: SendWaitText = SendWaitText.of(baseKey, sec);
  return (DefaultTexts.text(wait.textKey) ?? '').replace('{' + wait.name + '}', String(wait.value));
}

/** 第 okCount 次之后的发码都回 42901（Retry-After = waitSec）。 */
function rigOf(okCount: number, waitSec: number): Rig {
  const rig: Rig = new Rig(null);
  let calls: number = 0;
  rig.server.handler = (request: TransportRequest): Promise<TransportResponse> => {
    if (request.url.indexOf(SMS) >= 0 && ++calls > okCount) {
      const headers: Record<string, string> = {};
      headers['retry-after'] = String(waitSec);
      return Promise.resolve(envelope(42901, '{}', headers));
    }
    return Promise.resolve(envelope(0, '{"resend_after_sec":60,"expires_in_sec":300}'));
  };
  return rig;
}

function serviceOf(rig: Rig): LoginService {
  return new LoginService(rig.client, rig.tokens, new QuietHost(), LegalVersions.bundled(), (): number => rig.nowMillis);
}

function openPage(rig: Rig, service: LoginService): LoginPageFlow {
  const flow: LoginPageFlow = new LoginPageFlow(service, (): number => rig.nowMillis);
  flow.agreement.check();
  flow.phone = PHONE;
  return flow;
}

export default function loginRateLimitWaitTest() {
  describe('LoginRateLimitWait', () => {
    it('wait_text_switches_units_and_rounds_up', 0, () => {
      expect(shown(SendWaitText.GET_CODE, 1)).assertEqual('1 秒后可获取验证码');
      expect(shown(SendWaitText.GET_CODE, 60)).assertEqual('60 秒后可获取验证码');
      expect(shown(SendWaitText.GET_CODE, 61)).assertEqual('2 分钟后可获取验证码');
      expect(shown(SendWaitText.GET_CODE, 3599)).assertEqual('60 分钟后可获取验证码');
      expect(shown(SendWaitText.GET_CODE, 3600)).assertEqual('1 小时后可获取验证码');
      expect(shown(SendWaitText.GET_CODE, 3601)).assertEqual('2 小时后可获取验证码');
      expect(shown(SendWaitText.RESEND, 60)).assertEqual('60 秒后可重新获取');
      expect(shown(SendWaitText.RESEND, 120)).assertEqual('2 分钟后可重新获取');
      expect(shown(SendWaitText.RESEND, 86400)).assertEqual('24 小时后可重新获取');
    });

    it('phone_step_limit_counts_down_survives_reopening_and_follows_the_number', 0, async () => {
      const rig: Rig = rigOf(0, 600);
      const service: LoginService = serviceOf(rig);
      const flow: LoginPageFlow = openPage(rig, service);
      await flow.tapGetCode();
      expect(flow.step).assertEqual(LoginPageFlow.STEP_PHONE);
      expect(flow.sendFeedback?.stateRaw).assertEqual(SmsCountdown.STATE_RATE_LIMITED);
      expect(flow.sendFeedback?.textKey).assertEqual(SendWaitText.NOTICE);
      expect(service.sendState(PHONE).rateLimitedSec).assertEqual(600);
      rig.nowMillis += 10 * 1000;
      service.invalidateAttempt();
      const again: LoginPageFlow = openPage(rig, service);
      expect(service.sendState(again.phone).rateLimitedSec).assertEqual(590);
      expect(service.sendState(OTHER).rateLimitedSec).assertEqual(0);
      expect(service.sendState('139 0000 0000').rateLimitedSec).assertEqual(590);
      await again.tapGetCode();
      expect(rig.server.count(SMS)).assertEqual(1);
      rig.nowMillis += 590 * 1000;
      expect(service.sendState(PHONE).rateLimitedSec).assertEqual(0);
      expect(service.sendState(PHONE).needsTimer(false)).assertFalse();
      await flush();
    });

    it('resend_limited_after_countdown_keeps_the_issued_code_usable', 0, async () => {
      const rig: Rig = rigOf(1, 600);
      const service: LoginService = serviceOf(rig);
      const flow: LoginPageFlow = openPage(rig, service);
      await flow.tapGetCode();
      expect(flow.step).assertEqual(LoginPageFlow.STEP_CODE);
      expect(service.sendState(PHONE).countdownSec).assertEqual(60);
      expect(service.sendState(PHONE).rateLimitedSec).assertEqual(0);
      rig.nowMillis += 60 * 1000;
      await flow.tapResend();
      expect(flow.step).assertEqual(LoginPageFlow.STEP_CODE);
      expect(service.sendState(PHONE).countdownSec).assertEqual(0);
      expect(service.sendState(PHONE).rateLimitedSec).assertEqual(600);
      expect(service.phoneEntry(PHONE, true).kind).assertEqual(PhoneEntry.CONTINUE);
      await flush();
    });

    it('limit_end_is_announced_once_with_the_contract_text', 0, () => {
      const announcer: BindPhoneAnnouncer = new BindPhoneAnnouncer();
      announcer.tick(PHONE, 0);
      expect(announcer.tick(PHONE, 2)).assertNull();
      expect(announcer.tick(PHONE, 1)).assertNull();
      const key: string = announcer.tick(PHONE, 0)?.textKey ?? '';
      expect(DefaultTexts.text(key) ?? '').assertEqual('可以重新获取验证码');
      expect(announcer.tick(PHONE, 0)).assertNull();
    });

    it('notice_is_announced_each_time_it_appears', 0, () => {
      const announcer: BindPhoneAnnouncer = new BindPhoneAnnouncer();
      expect(announcer.limitedNotice(0)).assertNull();
      expect(announcer.limitedNotice(120)?.textKey).assertEqual(SendWaitText.NOTICE);
      expect(announcer.limitedNotice(119)).assertNull();
      // 换成没被限流的号码，再换回来：红字重新出现，再播一次。
      expect(announcer.limitedNotice(0)).assertNull();
      expect(announcer.limitedNotice(100)?.textKey).assertEqual(SendWaitText.NOTICE);
    });

    it('covered_page_stays_silent_and_only_speaks_what_is_still_true', 0, () => {
      const announcer: BindPhoneAnnouncer = new BindPhoneAnnouncer();
      announcer.tick(PHONE, 5);
      announcer.visible = false;
      // 被盖住期间等待走完：不播，回来也不补播。
      expect(announcer.tick(PHONE, 0)).assertNull();
      announcer.visible = true;
      expect(announcer.tick(PHONE, 0)).assertNull();
      // 被盖住期间才被限流：回来时红字还在，播一次。
      announcer.visible = false;
      expect(announcer.limitedNotice(90)).assertNull();
      announcer.visible = true;
      expect(announcer.limitedNotice(80)?.textKey).assertEqual(SendWaitText.NOTICE);
      expect(announcer.limitedNotice(79)).assertNull();
    });
  });
}
