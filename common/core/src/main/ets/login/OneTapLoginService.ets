import { ApiClient, ApiOutcome, ApiRequest, ApiResult, ClientScope } from '../network/ApiClient';
import { LocalRejectReason } from '../network/NetworkPolicy';
import { LegalVersions } from './LoginFlow';
import { LastLoginMethodStore } from './LastLoginMethod';
import { PendingInviteCode, TakenInvite } from '../invite/PendingInviteCode';
import { AttemptTicket, LoginOutcome, LoginService, loginResponseAccount, WriteObserver } from './LoginService';
import { OAuthProvider } from './OAuthLoginFlow';
import { OAuthLoginService } from './OAuthLoginService';
import { OneTapLoginPort } from './OneTapLoginPort';

/** 尝试归属保留到凭证提交，不能在等待后重新绑定到另一个会话、环境或隐私世代。 */
export class OneTapAttempt {
  readonly id: string;
  readonly ticket: AttemptTicket;
  readonly scope: ClientScope;
  submitted: boolean = false;

  constructor(id: string, ticket: AttemptTicket, scope: ClientScope) {
    this.id = id;
    this.ticket = ticket;
    this.scope = scope;
  }
}

/** 一键登录复用短信登录的会话保存、手机号认定、待办恢复和待绑定码。 */
export class OneTapLoginService {
  private readonly client: ApiClient;
  private readonly login: LoginService;
  private readonly legal: LegalVersions;
  private running: boolean = false;

  constructor(client: ApiClient, login: LoginService, legal: LegalVersions) {
    this.client = client;
    this.login = login;
    this.legal = legal;
  }

  async createAttempt(): Promise<OneTapAttempt | null> {
    const ticket: AttemptTicket = this.login.attemptTicket();
    const scope: ClientScope = this.client.captureScope();
    const body: Record<string, Object> = {};
    body['provider'] = OAuthProvider.HUAWEI;
    body['purpose'] = 'login';
    const request: ApiRequest = new ApiRequest(OAuthLoginService.CREATE_OPERATION, {}, '', JSON.stringify(body));
    // 03 §4.2 五类声明之一（华为一键登录取授权尝试 purpose=login；LOCK-harmony 段 2，D10-1710）。
    request.sendsWhenIdentityUnknown = true;
    request.owner = ticket.owner;
    try {
      const result: ApiResult = await this.client.request(request);
      if (!result.ok || !this.login.ticketValid(ticket) || !this.client.scopeValid(scope)) {
        return null;
      }
      const id: Object | undefined = result.data['attempt_id'];
      return typeof id === 'string' && (id as string).length > 0 ?
        new OneTapAttempt(id as string, ticket, scope) : null;
    } finally {
      this.login.releaseTicket(ticket);
    }
  }

  /**
   * currentConsent（FU-HM-0729 评审 r1，R1-01）：页面此刻的同意时刻（未同意为 null）。请求在途期间网络层可能 10401 校时重签、
   * 10402 重新注册后重放原请求体：每一次实际发送前都现读，必须仍等于请求体里的 consent_at，否则不发、旧尝试作废（现读为未同意 →
   * AGREEMENT_REQUIRED；仍同意但时刻变了 → STALE，需重新授权）。已发出过的待绑定码不放回，在途新收到的码也不动。
   * null = 沿用 consentAt（旧调用语义不变）。
   */
  async loginHuawei(attempt: OneTapAttempt, code: string, consentAt: number | null,
    restricted: boolean, currentConsent: (() => number | null) | null = null): Promise<LoginOutcome> {
    if (consentAt === null || !Number.isSafeInteger(consentAt)) {
      return new LoginOutcome(LoginOutcome.AGREEMENT_REQUIRED);
    }
    if (this.running || this.login.busy) {
      return new LoginOutcome(LoginOutcome.BUSY);
    }
    if (code.length === 0 || attempt.submitted || !this.login.ticketValid(attempt.ticket)
      || !this.client.scopeValid(attempt.scope)) {
      return new LoginOutcome(LoginOutcome.STALE);
    }
    const ticket: AttemptTicket = this.login.attemptTicket();
    const methodStore: LastLoginMethodStore | null = this.login.lastLoginMethod;
    const revision: number = methodStore?.revision ?? -1;
    // 所有本地关口通过后才消费；不在结算时清容器，避免删掉请求在途时新收到的码（G18）。
    const pending: PendingInviteCode | null = this.login.pendingInvite;
    const invite: TakenInvite | null = restricted || pending === null ? null : pending.takeForRequest();
    const request: ApiRequest = new ApiRequest(OneTapLoginPort.OPERATION_ID, {}, '',
      OneTapLoginPort.body(attempt.id, code, this.legal, consentAt, invite === null ? null : invite.code));
    request.owner = ticket.owner;
    const consentHeld: () => boolean = (): boolean => currentConsent === null || currentConsent() === consentAt;
    request.sendAllowed = consentHeld;
    const written: WriteObserver = WriteObserver.attach(request);
    attempt.submitted = true;
    this.running = true;
    try {
      const result: ApiResult = await this.client.request(request);
      if (result.ok) {
        const verified: ((account: string | null) => void) | null = this.login.onPhoneVerifiedSession;
        if (verified !== null && this.client.sessionReadable()) {
          const account: string | null = loginResponseAccount(result.data, this.client.sessionAccount());
          if (account !== null) {
            verified(account);
          }
        }
        // 已有手机号，不走第三方绑手机引导。新号非购买场景可进入同一个选填页。
        const outcome: LoginOutcome = await this.login.finishSessionLogin(result, ticket, false, restricted, true);
        if (outcome.stateRaw === LoginOutcome.LOGGED_IN && methodStore !== null) {
          methodStore.record(LastLoginMethodStore.HUAWEI_ONE_TAP, revision);
        }
        return outcome;
      }
      // 只放回没发出的；服务端报错不放回：契约还没写明哪些错误一定没建号。
      if (pending !== null && invite !== null && LoginService.neverSent(result, written)) {
        pending.putBack(invite);
      }
      if (!this.login.ticketValid(ticket)) {
        return new LoginOutcome(LoginOutcome.STALE);
      }
      if (result.outcome === ApiOutcome.LOCAL_REJECT && result.localRejectReason === LocalRejectReason.SEND_BLOCKED
        && currentConsent !== null && OneTapLoginService.consentNow(currentConsent) === null) {
        return new LoginOutcome(LoginOutcome.AGREEMENT_REQUIRED);
      }
      // 设备未就绪、撤回清理没做完都不算作废（同 LoginService、OAuthLoginService）：落到下面的通用提示，不能点了没反应。
      if (result.outcome === ApiOutcome.LOCAL_REJECT
        && result.localRejectReason !== LocalRejectReason.SESSION_SAVE_FAILED
        && result.localRejectReason !== LocalRejectReason.INVALID_SESSION_TOKENS
        && !this.login.deviceUnavailable(result)) {
        return new LoginOutcome(LoginOutcome.STALE);
      }
      return new LoginOutcome('service_error', LoginService.GENERIC_KEY, null, 0, [], null, null, result.trace6);
    } finally {
      this.running = false;
      this.login.releaseTicket(ticket);
    }
  }

  /** 现读同意时刻；读取出错或非法时间按未同意。 */
  private static consentNow(currentConsent: () => number | null): number | null {
    try {
      const value: number | null = currentConsent();
      return value === null || !Number.isSafeInteger(value) ? null : value;
    } catch (e) {
      return null;
    }
  }
}
