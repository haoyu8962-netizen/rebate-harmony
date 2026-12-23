import { ThirdPartyAuthAdapter, ThirdPartyAuthKind, ThirdPartyAuthResult } from '../login/OAuthLoginService';
import { ApiOutcome, ApiRequest, ApiResult } from '../network/ApiClient';
import { SearchApiPort } from '../search/SearchController';
import { TradeJson } from '../trade/TradeJson';
import { MeDraftTexts } from './MeDraftTexts';

/** 页面只保留核实方式和次数。证件、凭证、授权尝试不进入状态、日志、重试队列或待办动作。 */
@ObservedV2
export class Reverify {
  @Trace mode: string = 'loading';
  @Trace providers: string[] = [];
  @Trace limit: number = 0;
  @Trace busy: boolean = false;
  @Trace message: string = '';
  private readonly api: SearchApiPort;
  private readonly current: () => boolean;
  private readonly adapters: ThirdPartyAuthAdapter[];
  private readonly key: () => string;
  private owner: (() => boolean) | null = null;
  private closed: boolean = false;
  onPassed: () => void = (): void => {};

  constructor(api: SearchApiPort, current: () => boolean, adapters: ThirdPartyAuthAdapter[], key: () => string) {
    this.api = api;
    this.current = current;
    this.adapters = adapters;
    this.key = key;
  }

  static validId(value: string): boolean {
    return value.length === 18 && /^[0-9]{17}[0-9Xx]$/.test(value);
  }

  leave(): void {
    this.closed = true;
    this.abort();
  }

  abort(): void {
    const owner = this.owner;
    this.owner = null;
    this.busy = false;
    if (owner !== null) {
      this.api.cancelOwned(owner);
    }
  }

  private begin(): (() => boolean) | null {
    if (this.closed || this.busy || !this.current() || this.mode === 'passed') {
      return null;
    }
    const active = (): boolean => this.owner === active && this.current() && !this.closed;
    this.owner = active;
    this.message = '';
    this.busy = true;
    return active;
  }

  private end(owner: () => boolean): void {
    if (this.owner === owner) {
      this.busy = false;
      this.owner = null;
    }
  }

  private adapter(name: string): ThirdPartyAuthAdapter | null {
    if (name === 'wechat' || name === 'huawei') {
      for (const a of this.adapters) {
        if (a.provider === name && a.adapterAvailable() && a.installed() !== false) {
          return a;
        }
      }
    }
    return null;
  }

  private send(op: string, active: () => boolean, body: Record<string, Object> | null = null): Promise<ApiResult> {
    const request = new ApiRequest(op, {}, '', body === null ? null : JSON.stringify(body));
    request.owner = active;
    request.sendAllowed = active;
    request.navigationPermit = active;
    if (op === 'reverifyByIdNumber' || op === 'reverifyByOauth') {
      request.idempotencyKey = this.key();
    }
    return this.api.request(request);
  }

  private passed(): void {
    this.mode = 'passed';
    this.providers = [];
    this.onPassed();
  }

  async load(): Promise<void> {
    const active = this.begin();
    if (active === null) {
      return;
    }
    this.mode = 'loading';
    this.providers = [];
    this.limit = 0;
    try {
      const result = await this.send('getReverify', active);
      if (!active()) {
        return;
      }
      const data = result.data;
      if (result.outcome !== ApiOutcome.SUCCESS) {
        this.mode = 'failed';
      } else if (data['required'] === false) {
        this.passed();
      } else if (data['required'] === true) {
        this.acceptMethod(data);
      } else {
        this.mode = 'failed';
      }
    } catch (error) {
      if (active()) {
        this.mode = 'failed';
      }
    } finally {
      this.end(active);
    }
  }

  private acceptMethod(data: Record<string, Object>): void {
    const method = TradeJson.text(data, 'method');
    this.limit = TradeJson.fen(data, 'fail_limit') ?? 0;
    const left = TradeJson.fen(data, 'fail_remaining');
    if (method === 'manual' || left === 0) {
      this.mode = 'manual';
    } else if ((method !== 'id_number' && method !== 'oauth') || this.limit < 1 || left === null ||
      left < 0 || left > this.limit) {
      this.mode = 'failed';
    } else if (method === 'id_number') {
      this.mode = method;
    } else {
      const names = TradeJson.texts(data, 'providers');
      this.providers = ['wechat', 'huawei'].filter((name: string): boolean =>
        names.includes(name) && this.adapter(name) !== null);
      this.mode = this.providers.length > 0 ? 'oauth' : 'manual';
    }
  }

  async submitId(value: string): Promise<void> {
    if (this.mode !== 'id_number' || !Reverify.validId(value)) {
      return;
    }
    const active = this.begin();
    if (active !== null) {
      const body: Record<string, Object> = {};
      body['id_no'] = value.toUpperCase();
      await this.compare('reverifyByIdNumber', active, body);
    }
  }

  async authorize(name: string): Promise<void> {
    if (this.mode !== 'oauth' || !this.providers.includes(name)) {
      return;
    }
    const adapter = this.adapter(name);
    if (adapter === null) {
      this.message = MeDraftTexts.text('error.20004');
      return;
    }
    const active = this.begin();
    if (active === null) {
      return;
    }
    try {
      const create: Record<string, Object> = {};
      create['purpose'] = 'reverify';
      create['provider'] = name;
      const result = await this.send('createOauthAttempt', active, create);
      if (!active()) {
        return;
      }
      const id = TradeJson.text(result.data, 'attempt_id');
      const nonce = TradeJson.text(result.data, 'nonce');
      if (result.outcome !== ApiOutcome.SUCCESS || !id || !nonce || !id.trim() || !nonce.trim() ||
        this.adapter(name) !== adapter) {
        this.message = MeDraftTexts.text('error.20004');
        return;
      }
      const auth: ThirdPartyAuthResult = await adapter.authorize(nonce);
      if (!active() || auth.kind === ThirdPartyAuthKind.CANCELLED) {
        return;
      }
      const credential: string | null = name === 'wechat' ? auth.code : auth.authorizationCode;
      if (auth.kind !== ThirdPartyAuthKind.CREDENTIAL || (name === 'wechat' && auth.state !== nonce) ||
        credential === null || !credential.trim() || this.adapter(name) !== adapter) {
        this.message = MeDraftTexts.text('error.20004');
        return;
      }
      const body: Record<string, Object> = {};
      body['provider'] = name;
      body['attempt_id'] = id;
      body[name === 'wechat' ? 'code' : 'authorization_code'] = credential;
      await this.compare('reverifyByOauth', active, body);
    } catch (error) {
      if (active()) {
        this.message = MeDraftTexts.text('me.network_error');
      }
    } finally {
      this.end(active);
    }
  }

  private async compare(op: string, active: () => boolean, body: Record<string, Object>): Promise<void> {
    try {
      const result = await this.send(op, active, body);
      if (!active()) {
        return;
      }
      if (result.outcome === ApiOutcome.SUCCESS && result.data['passed'] === true) {
        this.passed();
      } else if (result.outcome === ApiOutcome.BUSINESS_ERROR) {
        this.failed(result.code, result.data);
      } else {
        // 可能已比对过，先重新读取剩余次数，禁止直接重发。
        this.mode = 'failed';
      }
    } catch (error) {
      if (active()) {
        this.mode = 'failed';
      }
    } finally {
      this.end(active);
    }
  }

  private failed(code: number, data: Record<string, Object>): void {
    if (code === 20005) {
      const left = TradeJson.fen(data, 'fail_remaining');
      const limit = TradeJson.fen(data, 'fail_limit');
      if (left === null || limit === null || limit < 1 || left < 0 || left >= limit) {
        this.mode = 'failed';
        return;
      }
      this.limit = limit;
      if (left === 0) {
        this.mode = 'manual';
        this.providers = [];
        this.message = MeDraftTexts.format1('reverify.id.fail_limit', 'fail_limit', String(limit));
      } else {
        this.message = MeDraftTexts.format1('error.20005', 'fail_remaining', String(left));
      }
    } else if (code === 10010 && data['method'] === 'manual') {
      this.mode = 'manual';
      this.providers = [];
    } else if (code === 20001 || code === 20004) {
      this.message = MeDraftTexts.text('error.' + code);
    } else {
      this.mode = 'failed';
    }
  }
}
