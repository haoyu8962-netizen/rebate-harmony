import { ApiOutcome, ApiRequest } from '../network/ApiClient';
import { PushLanding, PushLookupResult } from '../router/PushLanding';
import { SearchApiPort } from '../search/SearchController';
import { TradeJson } from '../trade/TradeJson';

/** 载荷只取消息编号，经当前账号的只读接口取目标。不接受推送里的页面名、参数、网址或已读状态。 */
export class PushMessageReader {
  private readonly api: SearchApiPort;
  private readonly current: () => boolean;
  private owner: (() => boolean) | null = null;

  constructor(api: SearchApiPort, current: () => boolean) {
    this.api = api;
    this.current = current;
  }

  static validId(id: string): boolean {
    return /^[a-zA-Z0-9_-]{1,64}$/.test(id) && !/\s/.test(id);
  }

  cancel(): void {
    const owner = this.owner;
    this.owner = null;
    if (owner !== null) {
      this.api.cancelOwned(owner);
    }
  }

  async read(id: string): Promise<PushLookupResult> {
    this.cancel();
    if (!PushMessageReader.validId(id) || !this.current()) {
      return PushLookupResult.failed();
    }
    const path: Record<string, string> = {};
    path['message_id'] = id;
    const request = new ApiRequest('getMessage', path);
    const active = (): boolean => this.owner === active && this.current();
    this.owner = active;
    request.owner = active;
    request.sendAllowed = active;
    const timer = setTimeout((): void => {
      if (this.owner === active) {
        this.cancel();
      }
    }, PushLanding.LOOKUP_TIMEOUT_MILLIS);
    try {
      const result = await this.api.request(request);
      if (!active()) {
        return PushLookupResult.failed();
      }
      if (result.outcome === ApiOutcome.BUSINESS_ERROR && result.code === 30701) {
        return PushLookupResult.notFound();
      }
      if (result.outcome !== ApiOutcome.SUCCESS || TradeJson.text(result.data, 'message_id') !== id) {
        return PushLookupResult.failed();
      }
      const target = TradeJson.object(result.data, 'route');
      const route = TradeJson.text(target, 'route');
      const params = TradeJson.object(target, 'params');
      if (target === null || !route || (target['params'] !== undefined && params === null)) {
        return PushLookupResult.failed();
      }
      return PushLookupResult.found(route, params ?? {});
    } catch (error) {
      return PushLookupResult.failed();
    } finally {
      clearTimeout(timer);
      if (this.owner === active) {
        this.owner = null;
      }
    }
  }
}
