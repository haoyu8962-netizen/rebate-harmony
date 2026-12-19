import { ApiOutcome, ApiRequest, ApiResult } from '../network/ApiClient';
import { SearchApiPort } from '../search/SearchController';
import { AuthManageController } from '../trade/AuthManageController';
import { JumpTypes, OpenErrorAction, OpenErrorActions } from '../trade/OpenTradeFlow';
import { InstalledState, JumpOutcome } from '../trade/TradeJump';
import { TradeJson } from '../trade/TradeJson';
import { TradeOperations, tradeGuarded } from '../trade/TradeServices';
import { BridgeCall, BridgeResult } from './BridgeHost';
import { BridgeCode } from './BridgeProtocol';
import { BridgeJson } from './BridgeSchema';
import { LinkRuleTable, NormalizedHttpsUrl } from './LinkRules';

export interface WebTradePort {
  api: SearchApiPort;
  active(): boolean;
  allowed(platform: string): boolean;
  key(): string;
  /** 授权管理页由用户亲自操作；回到同一容器才兑现。 */
  authorize(platform: string): Promise<boolean>;
  /** 原生已有的复价、须知、跳转执行器。只接受网络端口的原始回执。 */
  purchase(card: BridgeJson, result: ApiResult): Promise<JumpOutcome | null>;
  explain(result: ApiResult): void;
}

/** H5 无 link_id 的唯一转链入口。不给网页原始跳转、口令、账号或登录凭据。 */
export class BridgeTrade {
  private readonly port: WebTradePort;
  private readonly call: BridgeCall;
  private readonly owner: () => boolean;
  private closed: boolean = false;

  onConverted: () => void = (): void => {
  };

  constructor(call: BridgeCall, port: WebTradePort) {
    this.call = call;
    this.port = port;
    this.owner = (): boolean => !this.closed && this.call.valid() && this.port.active();
  }

  close(): void {
    if (!this.closed) {
      this.closed = true;
      this.port.api.cancelOwned(this.owner);
    }
  }

  private request(req: ApiRequest): Promise<ApiResult> {
    req.owner = this.owner;
    req.sendAllowed = this.owner;
    return tradeGuarded(this.port.api.request(req));
  }

  private async binding(platform: string): Promise<string | null> {
    if (!this.owner()) {
      return null;
    }
    const result = await this.request(new ApiRequest(TradeOperations.LIST_UNION_BINDINGS));
    if (!this.owner() || result.outcome !== ApiOutcome.SUCCESS || !Array.isArray(result.data['items'])) {
      return null;
    }
    for (const item of TradeJson.objects(result.data, 'items')) {
      if (TradeJson.text(item, 'platform') === platform) {
        const status = TradeJson.text(item, 'status') ?? '';
        return ['unbound', 'pending_auth', 'active', 'invalid', 'released', 'blocked'].includes(status) ? status : null;
      }
    }
    return 'unbound';
  }

  private async manage(platform: string, force: boolean): Promise<string | null> {
    if (!AuthManageController.PLATFORMS.includes(platform)) {
      return null;
    }
    const current = await this.binding(platform);
    if (!this.owner() || current === null || current === 'blocked' || (!force && current === 'active')) {
      return current;
    }
    if (!await this.port.authorize(platform) || !this.owner()) {
      return null;
    }
    return this.binding(platform);
  }

  async authorize(): Promise<BridgeResult> {
    const platform = TradeJson.text(this.call.params, 'platform') ?? '';
    if (!AuthManageController.PLATFORMS.includes(platform)) {
      return BridgeResult.fail(BridgeCode.NOT_SUPPORTED);
    }
    const status = await this.manage(platform, false);
    if (!this.owner()) {
      return BridgeResult.fail(BridgeCode.CANCELLED);
    }
    if (status === null) {
      return BridgeResult.fail(BridgeCode.NATIVE_ERROR);
    }
    const data: BridgeJson = {};
    data['status'] = status;
    return BridgeResult.okObject(data);
  }

  /** product_key 是不透明的；缺平台时查权威商品卡，不拆前缀。URL 只用已下发的形态表识别。 */
  private async product(patterns: string | null): Promise<BridgeJson | null> {
    const input = this.call.params;
    const key = TradeJson.text(input, 'product_key');
    const url = TradeJson.text(input, 'url');
    const platform = TradeJson.text(input, 'platform');
    const ref = TradeJson.text(input, 'item_ref');
    if ((key === null) === (url === null) || (ref !== null && key === null)) {
      return null;
    }
    const card: BridgeJson = {};
    if (key !== null) {
      if (platform === null) {
        const path: Record<string, string> = {};
        path['product_key'] = key;
        const response = await this.request(new ApiRequest('getProduct', path,
          ref === null ? '' : 'item_ref=' + encodeURIComponent(ref)));
        if (!this.owner() || response.outcome !== ApiOutcome.SUCCESS ||
          TradeJson.text(response.data, 'platform') === null || response.data['availability'] === 'off_shelf') {
          return null;
        }
        return TradeJson.copy(response.data);
      }
      card['platform'] = platform;
      card['product_key'] = key;
      if (ref !== null) {
        card['item_ref'] = ref;
      }
    } else {
      const normalized = NormalizedHttpsUrl.parse(url ?? '');
      if (normalized === null) {
        return null;
      }
      const rule = LinkRuleTable.parse(patterns)?.matchUrl(normalized,
        [LinkRuleTable.PRODUCT, LinkRuleTable.PROMO, LinkRuleTable.UNION_HOST]);
      const derived = rule?.platform ?? '';
      if ((platform === null && !derived) || (platform !== null && derived && platform !== derived)) {
        return null;
      }
      card['platform'] = platform ?? derived;
    }
    return card;
  }

  static body(input: BridgeJson, platform: string): string {
    const body: BridgeJson = {};
    body['platform'] = platform;
    body['scene'] = 'h5';
    body['installed'] = InstalledState.UNKNOWN;
    for (const name of ['product_key', 'item_ref', 'url', 'spm']) {
      const value = TradeJson.text(input, name);
      if (value !== null) {
        body[name] = value;
      }
    }
    return JSON.stringify(body);
  }

  static result(outcome: JumpOutcome | null): BridgeResult {
    if (outcome === null || outcome.cancelled || outcome.stopped) {
      return BridgeResult.fail(BridgeCode.CANCELLED);
    }
    const steps = outcome.run.executed;
    const last = steps.length > 0 ? steps[steps.length - 1] : '';
    if (outcome.expired || !JumpTypes.KNOWN.includes(last)) {
      return BridgeResult.fail(BridgeCode.NATIVE_ERROR);
    }
    const data: BridgeJson = {};
    data['step'] = last;
    data['jumped'] = [JumpTypes.FINAL_OPENED, JumpTypes.FINAL_BROWSER, JumpTypes.FINAL_COPIED,
      JumpTypes.FINAL_NOT_INSTALLED].includes(outcome.run.final);
    return BridgeResult.okObject(data);
  }

  async convert(patterns: string | null): Promise<BridgeResult> {
    if (!this.owner()) {
      return BridgeResult.fail(BridgeCode.CANCELLED);
    }
    const card = await this.product(patterns);
    if (!this.owner()) {
      return BridgeResult.fail(BridgeCode.CANCELLED);
    }
    if (card === null) {
      return BridgeResult.fail(BridgeCode.INVALID_PARAMS);
    }
    const platform = TradeJson.text(card, 'platform') ?? '';
    const body = BridgeTrade.body(this.call.params, platform);
    // 只有成功完成一次授权，才允许按新幂等键重试一次。无凭据、拒绝和无效账号都不得自动继续。
    for (let i = 0; i < 2; i++) {
      if (!this.owner() || !this.port.allowed(platform)) {
        return BridgeResult.fail(BridgeCode.FORBIDDEN);
      }
      const req = new ApiRequest('convertLink', {}, '', body);
      req.idempotencyKey = this.port.key();
      const result = await this.request(req);
      if (!this.owner()) {
        return BridgeResult.fail(BridgeCode.CANCELLED);
      }
      if (result.outcome === ApiOutcome.SUCCESS) {
        const id = TradeJson.text(result.data, 'link_id');
        if (id === null || TradeJson.text(result.data, 'attempt_id') === null ||
          TradeJson.object(result.data, 'jump') === null || !this.port.allowed(platform)) {
          return BridgeResult.fail(BridgeCode.NATIVE_ERROR);
        }
        try {
          this.onConverted();
        } catch (_) {
          // 观测失败不能改变用户已确认的跳转。
        }
        const converted = TradeJson.with(card, 'link_id', id);
        const jump = await this.port.purchase(converted, result);
        return this.owner() ? BridgeTrade.result(jump) : BridgeResult.fail(BridgeCode.CANCELLED);
      }
      const action = OpenErrorAction.map(result.code, result.data).actionRaw;
      if (action === OpenErrorActions.LOGIN) {
        return BridgeResult.fail(BridgeCode.NOT_LOGGED_IN);
      }
      if (i === 0 && (action === OpenErrorActions.AUTH_SHEET || action === OpenErrorActions.AUTH_JUMP)) {
        const status = await this.manage(platform, true);
        if (this.owner() && status === 'active') {
          continue;
        }
        return BridgeResult.fail(status === 'blocked' ? BridgeCode.FORBIDDEN : BridgeCode.CANCELLED);
      }
      this.port.explain(result);
      return BridgeResult.fail(BridgeCode.NATIVE_ERROR);
    }
    return BridgeResult.fail(BridgeCode.NATIVE_ERROR);
  }
}
