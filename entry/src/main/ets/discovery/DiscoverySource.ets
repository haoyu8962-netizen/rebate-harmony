import { ApiOutcome, ApiRequest, ApiResult, disableMillisOf, RetryAfterGate, SearchApiPort } from 'core';
import { DiscoveryPageData } from './DiscoveryData';

export class DiscoveryResult {
  readonly data: DiscoveryPageData | null;
  readonly message: string;
  readonly restart: boolean;
  readonly trace: string;

  constructor(data: DiscoveryPageData | null, message: string = '', restart: boolean = false, trace: string = '') {
    this.data = data;
    this.message = message;
    this.restart = restart;
    this.trace = trace.slice(-6);
  }
}

/** 一个可见页面独占一条读取链。切平台、换筛选或离开时先作废归属，再取消请求。 */
export class DiscoverySource {
  private readonly port: SearchApiPort;
  private readonly gate: RetryAfterGate;
  private readonly eligible: (platform: string) => boolean;
  private owner: (() => boolean) | null = null;

  constructor(port: SearchApiPort, gate: RetryAfterGate, eligible: (platform: string) => boolean) {
    this.port = port;
    this.gate = gate;
    this.eligible = eligible;
  }

  cancel(): void {
    const old: (() => boolean) | null = this.owner;
    this.owner = null;
    if (old !== null) {
      this.port.cancelOwned(old);
    }
  }

  async load(page: DiscoveryPageData): Promise<DiscoveryResult | null> {
    this.cancel();
    if (!this.eligible(page.platform)) {
      return null;
    }
    if (this.gate.active) {
      return new DiscoveryResult(null, 'error.42901');
    }
    const owner: () => boolean = (): boolean => this.owner === owner && this.eligible(page.platform);
    this.owner = owner;
    try {
      const request: ApiRequest = new ApiRequest(page.ranking ? 'getHotRank' : 'listFavorites', {}, page.query());
      request.owner = owner;
      request.sendAllowed = this.gate.sendAllowed;
      request.autoRetry = false;
      const result: ApiResult = await this.port.request(request);
      if (!owner()) {
        return null;
      }
      if (result.outcome === ApiOutcome.SUCCESS && result.code === 0) {
        const data: DiscoveryPageData | null = page.append(result.data);
        return data ? new DiscoveryResult(data) : new DiscoveryResult(null, 'discovery.changed', true, result.traceId);
      }
      if (result.code === 42901) {
        this.gate.start(disableMillisOf(result));
        return new DiscoveryResult(null, 'error.42901', false, result.traceId);
      }
      if (page.ranking && result.code === 50304 && result.data['reason'] === 'rank_unavailable') {
        return new DiscoveryResult(null, 'error.50304.rank_unavailable', true, result.traceId);
      }
      if (result.code === 20001 && (page.next !== null || page.category !== '')) {
        return new DiscoveryResult(null, 'discovery.changed', true, result.traceId);
      }
      return new DiscoveryResult(null, 'discovery.error', false, result.traceId);
    } catch (e) {
      return owner() ? new DiscoveryResult(null, 'discovery.error') : null;
    } finally {
      if (this.owner === owner) {
        this.owner = null;
      }
    }
  }
}
