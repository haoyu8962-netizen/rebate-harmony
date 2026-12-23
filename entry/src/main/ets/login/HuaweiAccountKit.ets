import { authentication, LoginWithHuaweiIDButton, loginComponentManager } from '@kit.AccountKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import {
  HuaweiAccountRules, HuaweiQuickLoginPort, QuickLoginCredential, QuickLoginCredentialKind, QuickLoginFallback,
  QuickLoginPrefetch, OAuthProvider, ThirdPartyAuthAdapter, ThirdPartyAuthKind, ThirdPartyAuthResult
} from 'core';
import { CouliInteraction, CouliRadius } from 'designsystem';

/** 普通账号登录不预取手机号，不消费或复用一键凭证。 */
export class HuaweiAccountAuth implements ThirdPartyAuthAdapter {
  readonly provider: string = OAuthProvider.HUAWEI;
  private readonly consented: () => boolean;

  private readonly reverify: boolean;

  constructor(consented: () => boolean, reverify: boolean = false) {
    this.consented = consented;
    this.reverify = reverify;
  }

  adapterAvailable(): boolean {
    return this.consented() && (this.reverify ? HuaweiAccountRules.reverifyLive() : HuaweiAccountRules.ordinaryLive());
  }

  installed(): boolean | null {
    return this.adapterAvailable() ? true : null;
  }

  async authorize(nonce: string): Promise<ThirdPartyAuthResult> {
    if (!this.adapterAvailable() || !nonce) {
      return ThirdPartyAuthResult.of(ThirdPartyAuthKind.UNAVAILABLE);
    }
    try {
      const request = new authentication.HuaweiIDProvider().createLoginWithHuaweiIDRequest();
      const state = util.generateRandomUUID();
      request.state = state;
      request.nonce = nonce;
      request.forceLogin = true;
      const client = new authentication.AuthenticationController();
      const response = await client.executeRequest(request) as authentication.LoginWithHuaweiIDResponse;
      const value = response.data?.authorizationCode;
      if (!this.adapterAvailable() || response.state !== state || !value || !value.trim()) {
        return ThirdPartyAuthResult.of(ThirdPartyAuthKind.FAILED);
      }
      return new ThirdPartyAuthResult(ThirdPartyAuthKind.CREDENTIAL, null, null, null, value);
    } catch (error) {
      const code = (error as BusinessError).code;
      return ThirdPartyAuthResult.of(code === 1001502012 ? ThirdPartyAuthKind.CANCELLED : ThirdPartyAuthKind.FAILED);
    }
  }
}

/** 只有 QuickLoginFlow 通过隐私和真实接口两道检查后才构造系统控制器。 */
export class HuaweiAccountKit implements HuaweiQuickLoginPort {
  private button: loginComponentManager.LoginWithHuaweiIDButtonController | null = null;
  private checked: boolean = false;
  private revision: number = 0;
  private readonly available: () => boolean;
  private clicked: () => Promise<void> = (): Promise<void> => Promise.resolve();
  private credential: (result: QuickLoginCredential) => Promise<void> =
    (_result: QuickLoginCredential): Promise<void> => Promise.resolve();

  constructor(available: () => boolean) {
    this.available = available;
  }

  get control(): loginComponentManager.LoginWithHuaweiIDButtonController | null {
    return this.button;
  }

  async prefetchAnonymousPhone(): Promise<QuickLoginPrefetch> {
    this.release();
    const expected = this.revision;
    if (!this.available()) {
      return QuickLoginPrefetch.failed(QuickLoginFallback.UNSUPPORTED);
    }
    try {
      const request = new authentication.HuaweiIDProvider().createAuthorizationWithHuaweiIDRequest();
      const state = util.generateRandomUUID();
      request.state = state;
      request.forceAuthorization = false;
      request.scopes = ['quickLoginAnonymousPhone'];
      const client = new authentication.AuthenticationController();
      const response = await client.executeRequest(request) as authentication.AuthorizationWithHuaweiIDResponse;
      if (this.revision !== expected || !this.available()) {
        return QuickLoginPrefetch.failed(QuickLoginFallback.UNSUPPORTED);
      }
      const result = HuaweiAccountRules.anonymous(state, response.state,
        response.data?.extraInfo?.['quickLoginAnonymousPhone']);
      if (result.anonymousPhone !== null) {
        this.connect(expected);
      }
      return result;
    } catch (failure) {
      this.release();
      return HuaweiAccountRules.prefetchError((failure as BusinessError).code);
    }
  }

  listen(clicked: () => Promise<void>, credential: (result: QuickLoginCredential) => Promise<void>): void {
    this.clicked = clicked;
    this.credential = credential;
  }

  setAgreement(accepted: boolean): void {
    this.checked = accepted;
    try {
      this.button?.setAgreementStatus(accepted ? loginComponentManager.AgreementStatus.ACCEPTED :
        loginComponentManager.AgreementStatus.NOT_ACCEPTED);
    } catch (error) {
      this.checked = false;
      this.failed();
    }
  }

  continueLogin(): void {
    const control = this.button;
    if (!this.checked || control === null || !this.available()) {
      return;
    }
    try {
      control.continueLogin((error: BusinessError): void => {
        if (error && error.code !== 0 && this.button === control) {
          this.failed();
        }
      });
    } catch (error) {
      this.failed();
    }
  }

  release(): void {
    this.revision++;
    this.button = null;
    this.checked = false;
  }

  private failed(): void {
    this.credential(QuickLoginCredential.of(QuickLoginCredentialKind.ERROR)).catch((): void => {});
  }

  private connect(revision: number): void {
    const control = new loginComponentManager.LoginWithHuaweiIDButtonController();
    const current = (): boolean => this.revision === revision && this.button === control && this.available();
    control.setAgreementStatus(loginComponentManager.AgreementStatus.NOT_ACCEPTED);
    control.onClickEvent((error: BusinessError, event: loginComponentManager.ClickEvent): void => {
      if (current() && !error && event === loginComponentManager.ClickEvent.HUAWEI_ID_LOGIN_BUTTON) {
        this.clicked().catch((): void => this.failed());
      }
    });
    control.onClickLoginWithHuaweiIDButton((error: BusinessError, data: loginComponentManager.HuaweiIDCredential): void => {
      if (!current()) {
        return;
      }
      const result = HuaweiAccountRules.credential(error?.code ?? 0, data?.authorizationCode);
      this.credential(result).catch((): void => this.failed());
    });
    this.button = control;
  }
}

@Builder
export function huaweiLoginButton(port: HuaweiQuickLoginPort) {
  if (port instanceof HuaweiAccountKit && (port as HuaweiAccountKit).control !== null) {
    LoginWithHuaweiIDButton({
      params: {
        style: loginComponentManager.Style.BUTTON_RED,
        loginType: loginComponentManager.LoginType.QUICK_LOGIN,
        borderRadius: CouliRadius.button,
        supportDarkMode: true,
        verifyPhoneNumber: true
      },
      controller: (port as HuaweiAccountKit).control as loginComponentManager.LoginWithHuaweiIDButtonController
    })
      .width('100%')
      .height(CouliInteraction.minTouchTarget)
      .id('login_quick_button')
  }
}
