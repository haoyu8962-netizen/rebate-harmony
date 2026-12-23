import { ApiClient, ApiOutcome, ApiRequest, ApiResult } from '../network/ApiClient';
import { LocalRejectReason } from '../network/NetworkPolicy';
import { LoginService } from './LoginService';

export class MergeStatus {
  static readonly STALE: string = 'stale';
  static readonly MERGED: string = 'merged';
  static readonly EXPIRED: string = 'bind_phone.merge.expired';
  static readonly TARGET_VERIFY: string = 'bind_phone.merge.target_verify';
  static readonly LOGIN_REQUIRED: string = 'bind_phone.merge.login_required';
  static readonly UNCERTAIN: string = 'bind_phone.merge.uncertain';
  static readonly FAILED: string = 'bind_phone.merge.unavailable';
}

/** 一张 30411 确认票，仅保留在内存。只有发起页当次确认可用，换号、离页、换会话作废。 */
class Offer {
  readonly ticket: string;
  readonly account: string;
  readonly generation: number;
  readonly created: number;
  key: string | null = null;

  constructor(ticket: string, account: string, generation: number, created: number) {
    this.ticket = ticket;
    this.account = account;
    this.generation = generation;
    this.created = created;
  }
}

export class PhoneAccountMerge {
  private readonly api: ApiClient;
  private readonly now: () => number;
  private serial: number = 0;
  private pending: Offer | null = null;
  private sending: boolean = false;

  constructor(api: ApiClient, now: () => number) {
    this.api = api;
    this.now = now;
  }

  get revision(): number { return this.serial; }
  get offered(): boolean { return this.pending !== null; }

  set(ticket: string | null): void {
    this.serial++;
    this.pending = null;
    if (ticket === null || ticket.trim().length === 0) {
      return;
    }
    const account: string | null = this.api.sessionAccount();
    if (account !== null && this.api.sessionScope() === 'full') {
      this.pending = new Offer(ticket, account, this.api.sessionGenerationId(), this.now());
    }
  }

  private owns(offer: Offer): boolean {
    return this.api.sessionGenerationId() === offer.generation && this.api.sessionAccount() === offer.account &&
      this.api.sessionScope() === 'full';
  }

  private expired(offer: Offer): boolean {
    const age: number = this.now() - offer.created;
    return !Number.isFinite(age) || age < 0 || age >= 300000;
  }

  async confirm(revision: number, visible: () => boolean, login: LoginService): Promise<string> {
    const offer: Offer | null = this.pending;
    if (this.sending || revision !== this.serial || offer === null || !this.owns(offer) || !visible()) {
      return MergeStatus.STALE;
    }
    if (this.expired(offer)) {
      this.set(null);
      return MergeStatus.EXPIRED;
    }
    this.pending = null;
    this.sending = true;
    const epoch: number = this.api.loginEpoch();
    try {
      const body: Record<string, string> = {};
      body['merge_ticket'] = offer.ticket;
      const request: ApiRequest = new ApiRequest('mergeAccount', {}, '', JSON.stringify(body));
      request.idempotencyKey = offer.key;
      request.autoRetry = false;
      // 只允许本次确认发起。发出以后，即使离页也要接收该账号的最终会话，不允许旧页复写新账号。
      request.owner = (): boolean => this.owns(offer);
      request.sendAllowed = (): boolean => this.serial === revision && visible() && !this.expired(offer);
      request.navigationPermit = visible;
      const result: ApiResult = await this.api.request(request);
      if (result.ok) {
        const target: string | null = this.api.sessionAccount();
        if (target === null || target !== result.data['user_id'] || this.api.loginEpoch() !== epoch + 1) {
          return MergeStatus.STALE;
        }
        await login.finishMergedSession(result);
        return this.api.loginEpoch() === epoch + 1 && this.api.sessionAccount() === target ?
          MergeStatus.MERGED : MergeStatus.STALE;
      }
      if (result.localRejectReason === LocalRejectReason.INVALID_SESSION_TOKENS ||
        result.localRejectReason === LocalRejectReason.SESSION_SAVE_FAILED) {
        // 服务端已成功，源账号会话已失效。只清原会话，绝不触碰后来登录的账号。
        if (this.api.sessionAccount() === offer.account && this.api.loginEpoch() <= epoch + 1) {
          login.clearLocalSession();
        }
        return MergeStatus.LOGIN_REQUIRED;
      }
      if (result.code === 10002) {
        return MergeStatus.LOGIN_REQUIRED;
      }
      if (!this.owns(offer) || this.serial !== revision || !visible()) {
        return MergeStatus.STALE;
      }
      if (result.code === 10010) {
        // 目标手机号账号的加验不能在当前第三方账号上完成。未核销的票仍限原会话、原有效期。
        this.pending = offer;
        return MergeStatus.TARGET_VERIFY;
      }
      if (result.code === 30411) {
        return MergeStatus.EXPIRED;
      }
      if (result.outcome === ApiOutcome.NETWORK_ERROR && result.idempotencyKey !== null && !this.expired(offer)) {
        offer.key = result.idempotencyKey;
        this.pending = offer;
        return MergeStatus.UNCERTAIN;
      }
      return MergeStatus.FAILED;
    } catch (error) {
      return MergeStatus.FAILED;
    } finally {
      this.sending = false;
    }
  }
}
