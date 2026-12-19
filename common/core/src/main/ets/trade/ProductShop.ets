// BR-PRICE-21 店铺块。店名与评分可独立展示，进店仅由服务端明确许可。客户端不构造店铺网址。
import { ProductRef } from '../search/ProductExtras';
import { TradeJson } from './TradeJson';

export class ShopScore {
  readonly key: string;
  readonly value: string;

  constructor(key: string, value: string) {
    this.key = key;
    this.value = value;
  }
}

export class ProductShop {
  readonly name: string;
  readonly logo: string;
  readonly scores: ShopScore[] = [];
  readonly enter: boolean;

  constructor(card: Record<string, Object>, supported: boolean = false) {
    this.name = (TradeJson.text(card, 'shop_name') ?? '').trim();
    const logo = TradeJson.text(card, 'shop_logo') ?? '';
    this.logo = /^https:\/\/[^\s/]+\/[^\s]*$/i.test(logo) ? logo : '';
    this.enter = supported && ProductShop.canEnter(card);
    const seen = new Set<string>();
    for (const score of TradeJson.objects(card, 'shop_scores')) {
      const key = TradeJson.text(score, 'key') ?? '';
      const value = TradeJson.text(score, 'value') ?? '';
      if (!['desc', 'serv', 'lgst', 'level'].includes(key) || !value.trim() || seen.has(key)) {
        continue;
      }
      seen.add(key);
      this.scores.push(new ShopScore('shop.score.' + key, value));
    }
  }

  get present(): boolean {
    return !!this.name || this.scores.length > 0 || this.enter || this.logo.length > 0;
  }

  static canEnter(card: Record<string, Object>): boolean {
    const ref = new ProductRef(TradeJson.text(card, 'platform') ?? '', TradeJson.text(card, 'product_key') ?? '');
    return card['shop_entry'] === true && ref.valid && card['availability'] === 'ok'
      && !!TradeJson.text(card, 'link_id');
  }

  static body(card: Record<string, Object>, installed: string): string {
    const out: Record<string, Object> = {};
    out['platform'] = TradeJson.text(card, 'platform') ?? '';
    out['installed'] = installed;
    const ref = TradeJson.text(card, 'item_ref');
    if (ref !== null && ref.length > 0) {
      out['item_ref'] = ref;
    }
    return JSON.stringify(out);
  }
}
