import { ApiClient, ApiRequest, ApiResult } from '../network/ApiClient';
import { ErrorActionMapper } from '../network/ErrorActionMapper';
import { RequestSigner } from '../network/RequestSigner';
import { shanghaiIso } from '../me/MePresentation';
import { PrivacyDecision, PrivacyStore } from './PrivacyGate';

/** 只有成功确认的设备级首启同意才有回执。回执不保存原始设备号或账号。 */
export interface ConsentReceipt {
  readReceipt(): string;
  writeReceipt(receipt: string): void;
}

/** BR-ID-12。共享 PrivacyGate 的注册重试循环，不另起定时器，保留真正点击的时间与版本。 */
export class FirstConsent {
  private readonly store: PrivacyStore;
  private readonly receipt: ConsentReceipt;
  private readonly scope: () => string | null;
  private readonly hash: (s: string) => string;
  private readonly clock: () => number;
  private inflight: Promise<boolean> | null = null;
  private scopeKey: string = '';
  private confirmed: string = '';
  private retryKey: string = '';
  private retryAt: number = 0;

  constructor(store: PrivacyStore, receipt: ConsentReceipt, scope: () => string | null,
    hash: (s: string) => string = (s: string): string => new RequestSigner().bodyHash(s),
    clock: () => number = (): number => Date.now()) {
    this.store = store;
    this.receipt = receipt;
    this.scope = scope;
    this.hash = hash;
    this.clock = clock;
  }

  private ready(): boolean {
    return this.store.decisionRaw === PrivacyDecision.CONSENTED && !this.store.basicMode &&
      !this.store.withdrawalIntent && !this.store.withdrawalCleanupPending;
  }

  async report(client: ApiClient | null): Promise<boolean> {
    if (!this.ready()) {
      return false;
    }
    const at = this.store.consentedAtMillis;
    const v = this.store.consentedVersion;
    if (at === null || !Number.isSafeInteger(at) || at <= 0 || at > 8640000000000000 - 28800000 ||
      v === null || !/^[1-9][0-9]{0,9}$/.test(v) || Number(v) > 2147483647) {
      // 无法还原旧安装的点击时间时不能补造一条同意记录。
      return true;
    }
    const scope: string | null = this.scope();
    if (client === null || !scope) {
      return false;
    }
    const key: string = this.hash(scope + '|' + v + '|' + String(at));
    if (key === this.confirmed || key === this.receipt.readReceipt()) {
      return true;
    }
    if (key === this.retryKey && this.clock() < this.retryAt) {
      return false;
    }
    if (this.inflight !== null && this.scopeKey === key) {
      return this.inflight;
    }
    const valid = (): boolean => this.ready() && this.store.consentedVersion === v &&
      this.store.consentedAtMillis === at && this.scope() === scope;
    const fields: Record<string, Object> = {};
    fields['type'] = 'privacy';
    fields['version'] = Number(v);
    fields['channel'] = 'first_launch';
    fields['accepted'] = true;
    fields['client_at'] = shanghaiIso(at);
    const request = new ApiRequest('recordConsent', {}, '', JSON.stringify(fields));
    request.owner = valid;
    request.sendAllowed = valid;
    const task = this.send(client, request, key, valid);
    this.scopeKey = key;
    this.inflight = task;
    try {
      return await task;
    } finally {
      if (this.inflight === task) {
        this.inflight = null;
        this.scopeKey = '';
      }
    }
  }

  private async send(client: ApiClient, request: ApiRequest, key: string, valid: () => boolean): Promise<boolean> {
    try {
      const result: ApiResult = await client.request(request);
      if (!valid()) {
        return false;
      }
      if (result.code === 42901) {
        const headers: Record<string, string> = {};
        headers['Retry-After'] = result.retryAfter ?? '';
        this.retryKey = key;
        this.retryAt = this.clock() + ErrorActionMapper.retryAfterMillis(headers);
      }
      if (!result.ok) {
        return false;
      }
      this.confirmed = key;
      this.receipt.writeReceipt(key);
      return true;
    } catch (_) {
      return false;
    }
  }
}
