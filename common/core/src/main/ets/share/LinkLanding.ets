import { ApiOutcome, ApiRequest } from '../network/ApiClient';
import { SearchApiPort } from '../search/SearchController';
import { ProductDetailState } from '../search/SearchProductFlow';
import { CardPatch } from '../trade/CardPatch';
import { TradeJson } from '../trade/TradeJson';
import { PublicPhotoUrl } from './PublicPhotoUrl';

/** 只读的分享商品。打开、重试和改价都不能把链接改造成收件人自己的商品链接。 */
@ObservedV2
export class LinkLanding {
  @Trace phase: string = 'loading';
  @Trace card: Record<string, Object> | null = null;
  @Trace own: boolean = false;
  @Trace timedOut: boolean = false;
  @Trace blocked: boolean = false;
  @Trace platformStatus: string = 'on';
  @Trace hint: string = '';
  private readonly api: SearchApiPort;
  private readonly current: () => boolean;
  private readonly id: string;
  private readonly status: (platform: string) => string;
  private owner: (() => boolean) | null = null;
  private closed: boolean = false;

  constructor(api: SearchApiPort, id: string, current: () => boolean, status: (platform: string) => string) {
    this.api = api;
    this.id = id;
    this.current = current;
    this.status = status;
  }

  static validId(value: string): boolean {
    return /^[a-zA-Z0-9_-]{1,64}$/.test(value) && !/\s/.test(value);
  }

  /** 白名单构造。绝不把服务端附带的归属、个性化收益、CTA、任意跳转参数转交展示或购买流程。 */
  static publicCard(raw: Record<string, Object>): Record<string, Object> | null {
    const id = TradeJson.text(raw, 'link_id');
    const platform = TradeJson.text(raw, 'platform') ?? '';
    const availability = TradeJson.text(raw, 'availability') ?? '';
    if (!id || !LinkLanding.validId(id) || !['taobao', 'jd', 'pdd'].includes(platform) ||
      !['ok', 'off_shelf', 'coupon_gone', 'ref_expired', 'price_unavailable', 'unknown'].includes(availability)) {
      return null;
    }
    const card: Record<string, Object> = {};
    card['link_id'] = id;
    card['platform'] = platform;
    card['availability'] = availability;
    for (const name of ['title', 'shop_name', 'shop_type', 'source', 'product_key', 'item_ref', 'ad_label', 'quoted_at']) {
      const value = TradeJson.text(raw, name);
      if (value) {
        card[name] = value;
      }
    }
    const image = TradeJson.text(raw, 'image');
    if (image && PublicPhotoUrl.allowed(image)) {
      card['image'] = image;
    }
    for (const name of ['price_fen', 'coupon_fen', 'final_price_fen', 'age_sec', CardPatch.REVISION]) {
      const amount = TradeJson.fen(raw, name);
      if (amount !== null && amount >= 0) {
        card[name] = amount;
      }
    }
    card['is_presale'] = TradeJson.flag(raw, 'is_presale');
    card['stale'] = TradeJson.flag(raw, 'stale');
    card[CardPatch.PRICE_PENDING] = TradeJson.flag(raw, CardPatch.PRICE_PENDING);
    card['disclaimer_keys'] = TradeJson.texts(raw, 'disclaimer_keys').filter((key: string): boolean =>
      ['price_basis', 'price_basis.general', 'presale.price_note'].includes(key));
    return card;
  }

  async load(): Promise<void> {
    if (this.closed || !this.current() || this.owner !== null || this.phase === 'invalid') {
      return;
    }
    if (!LinkLanding.validId(this.id)) {
      this.invalidate();
      return;
    }
    this.phase = 'loading';
    this.card = null;
    this.own = false;
    const active = (): boolean => !this.closed && this.current() && this.owner === active;
    this.owner = active;
    const params: Record<string, string> = {};
    params['link_id'] = this.id;
    const request = new ApiRequest('getLink', params);
    request.fromProductCard = false;
    request.owner = active;
    request.sendAllowed = active;
    request.navigationPermit = active;
    try {
      const result = await this.api.request(request);
      if (!active()) {
        return;
      }
      if (result.outcome === ApiOutcome.BUSINESS_ERROR && result.code === 30144) {
        this.invalidate();
      } else if (result.outcome === ApiOutcome.SUCCESS) {
        this.show(result.data);
      } else {
        this.phase = 'failed';
      }
    } catch (error) {
      if (active()) {
        this.phase = 'failed';
      }
    } finally {
      if (this.owner === active) {
        this.owner = null;
      }
    }
  }

  private show(data: Record<string, Object>): void {
    const raw = TradeJson.object(data, 'product_card');
    const kind = TradeJson.text(data, 'link_kind');
    if (!raw || (kind !== 'share' && kind !== 'other') || TradeJson.text(raw, 'link_id') !== this.id) {
      this.invalidate();
      return;
    }
    const card = LinkLanding.publicCard(raw);
    if (!card) {
      this.invalidate();
      return;
    }
    const quoted = TradeJson.text(data, 'quoted_at');
    if (quoted && Number.isFinite(Date.parse(quoted))) {
      card['quoted_at'] = quoted;
    }
    this.card = card;
    this.own = kind === 'share' && data['viewer_is_sharer'] === true;
    this.phase = 'ready';
    this.refreshStatus();
  }

  refreshStatus(): void {
    if (this.card !== null) {
      this.platformStatus = this.status(TradeJson.text(this.card, 'platform') ?? '');
    }
  }

  static canBuy(card: Record<string, Object>, status: string): boolean {
    return status === 'on' && card['availability'] !== 'off_shelf' && !ProductDetailState.priceUnavailable(card);
  }

  buy(action: (card: Record<string, Object>) => void): void {
    this.refreshStatus();
    const card = this.card;
    if (this.phase === 'ready' && card !== null && !this.closed && this.current() && !this.blocked &&
      !this.timedOut && LinkLanding.canBuy(card, this.platformStatus)) {
      action(card);
    }
  }

  updateCard(target: Record<string, Object>, transform: (card: Record<string, Object>) => Record<string, Object>): void {
    const before = this.card;
    if (!this.closed && before !== null && this.current() && CardPatch.sameCard(before, target)) {
      const after = LinkLanding.publicCard(transform(before));
      if (!after || after['platform'] !== before['platform']) {
        this.invalidate();
      } else {
        this.card = after;
        this.refreshStatus();
      }
    }
  }

  refetchCard(_target: Record<string, Object>,
    _merge: (current: Record<string, Object>, fresh: Record<string, Object>) => Record<string, Object>): void {
    // 绝不调用 getProduct 或重新转链。30144 由购买执行器直接通知 invalidate。
  }

  resetForSession(): void {
    this.own = false;
    const old = this.owner;
    if (old !== null) {
      this.owner = null;
      this.phase = 'failed';
      this.api.cancelOwned(old);
    }
  }

  invalidate(): void {
    this.card = null;
    this.own = false;
    this.timedOut = false;
    this.hint = '';
    this.phase = 'invalid';
  }

  leave(): void {
    this.closed = true;
    this.invalidate();
    const previous = this.owner;
    this.owner = null;
    if (previous !== null) {
      this.api.cancelOwned(previous);
    }
  }
}
