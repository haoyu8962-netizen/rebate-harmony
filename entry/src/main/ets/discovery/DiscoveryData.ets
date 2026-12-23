import { Routes, RouteSpec } from 'generated';

type Fields = Record<string, Object>;

function record(value: Object | null | undefined): Fields | null {
  return value && typeof value === 'object' && !Array.isArray(value) ? value as Fields : null;
}

function text(value: Object | null | undefined): string {
  return typeof value === 'string' ? value as string : '';
}

function validKey(key: string): boolean {
  const length: number = Array.from(key).length;
  return length >= 3 && length <= 128;
}

export class RankOption {
  readonly id: string;
  readonly label: string;

  constructor(id: string, label: string) {
    this.id = id;
    this.label = label;
  }
}

/** 没有 rank_platforms 不请求榜单，不从搜索平台或选品池推导。 */
export class DiscoveryPlatforms {
  static valid(code: string): boolean {
    const spec: RouteSpec | undefined = Routes.spec('HotRankList');
    return spec?.params.find(p => p.name === 'platform')?.enumValues?.includes(code) === true;
  }

  static ranks(json: string | null): string[] {
    if (json === null) {
      return [];
    }
    try {
      const platforms: Object = (JSON.parse(json) as Fields)['rank_platforms'];
      if (!Array.isArray(platforms)) {
        return [];
      }
      const out: string[] = [];
      for (const item of platforms as Object[]) {
        const code: string = text(item);
        if (DiscoveryPlatforms.valid(code) && !out.includes(code)) {
          out.push(code);
        }
      }
      return out;
    } catch (e) {
      return [];
    }
  }
}

/** 失效收藏仅保留标题和图片。详情跳转不携带返利金额、链接或未知字段。 */
export class DiscoveryItem {
  readonly platform: string;
  readonly key: string;
  readonly card: Fields | null;
  readonly title: string;
  readonly image: string;
  readonly rank: number;
  readonly sales: string;
  readonly invalid: boolean;

  private constructor(platform: string, key: string, card: Fields, invalid: boolean, rank: number, sales: string) {
    this.platform = platform;
    this.key = key;
    this.invalid = invalid;
    this.card = invalid ? null : card;
    this.title = text(card['title']);
    this.image = text(card['image']);
    this.rank = rank;
    this.sales = sales;
  }

  static rankItem(item: Fields, platform: string, last: number): DiscoveryItem | null {
    const card: Fields | null = record(item['product_card']);
    const rank: Object = item['rank'];
    const sales: Object | null = item['sales_text'];
    if (!card || !DiscoveryPlatforms.valid(platform) || card['platform'] !== platform || typeof rank !== 'number' || !Number.isInteger(rank)
      || rank <= last || rank > 2147483647 || (sales !== null && typeof sales !== 'string')) {
      return null;
    }
    const key: string = text(card['product_key']);
    if (!validKey(key) && !(card['product_key'] === null && card['rebate_basis'] === 'amount_unknown')) {
      return null;
    }
    return new DiscoveryItem(platform, key, card, false, rank, text(sales));
  }

  static favorite(item: Fields): DiscoveryItem | null {
    const card: Fields | null = record(item['product_card']);
    const platform: string = text(item['platform']);
    const key: string = text(item['product_key']);
    const invalid: Object = item['invalid'];
    if (!card || !DiscoveryPlatforms.valid(platform) || !validKey(key) || typeof invalid !== 'boolean'
      || !Number.isFinite(Date.parse(text(item['favorited_at'])))) {
      return null;
    }
    if (!invalid && (card['platform'] !== platform || card['product_key'] !== key)) {
      return null;
    }
    return new DiscoveryItem(platform, key, card, invalid, 0, '');
  }

  /** 暂无返利仅作汇总，失效记录仍可逐条选择删除。 */
  get noRebate(): boolean {
    return !this.invalid && this.card !== null
      && (this.card['rebate_basis'] === 'no_rebate' || this.card['rebate_max_fen'] === 0);
  }

  get id(): string {
    return this.platform + '/' + this.key;
  }

  detail(): Fields | null {
    if (!this.card || !validKey(this.key) || this.card['availability'] === 'off_shelf') {
      return null;
    }
    const params: Fields = {};
    params['platform'] = this.platform;
    params['product_key'] = this.key;
    const ref: string = text(this.card['item_ref']);
    if (ref.length > 0 && Array.from(ref).length <= 1024) {
      params['item_ref'] = ref;
    }
    return params;
  }
}

/** 快照只在当前页面内使用。追加异常时返回 null，不拼接跨频道、乱序或循环翻页的数据。 */
export class DiscoveryPageData {
  readonly platform: string;
  readonly category: string;
  readonly rows: DiscoveryItem[] = [];
  readonly categories: RankOption[] = [];
  readonly cursors: string[] = [];
  channel: string = '';
  next: string | null = null;

  constructor(platform: string = '', category: string = '') {
    this.platform = platform;
    this.category = category;
  }

  get ranking(): boolean {
    return this.platform !== '';
  }

  query(): string {
    const fields: string[] = [];
    if (this.ranking) {
      fields.push('platform=' + encodeURIComponent(this.platform));
      if (this.category) {
        fields.push('category=' + encodeURIComponent(this.category));
      }
    }
    if (this.next !== null) {
      fields.push('cursor=' + encodeURIComponent(this.next));
    }
    return fields.join('&');
  }

  private loadCategories(data: Fields): boolean {
    const raw: Object = data['categories'];
    if (data['notice_key'] !== 'rank.notice' || !Array.isArray(raw)) {
      return false;
    }
    for (const value of raw as Object[]) {
      const category: Fields | null = record(value);
      if (!category) {
        return false;
      }
      const id: string = text(category['category_id']);
      const label: string = text(category['name']);
      if (!id || Array.from(id).length > 64 || !label.trim() || this.categories.some(c => c.id === id)) {
        return false;
      }
      this.categories.push(new RankOption(id, label));
    }
    return !this.category || this.categories.some(c => c.id === this.category);
  }

  append(data: Fields): DiscoveryPageData | null {
    const raw: Object = data['items'];
    const cursor: Object | null = data['next_cursor'];
    if (!Array.isArray(raw) || raw.length > (this.ranking ? 20 : 50)
      || (cursor !== null && (!text(cursor) || this.cursors.includes(text(cursor))))) {
      return null;
    }
    const next: DiscoveryPageData = new DiscoveryPageData(this.platform, this.category);
    if (this.ranking) {
      next.channel = text(data['channel']);
      if (!next.channel.trim() || (this.channel && this.channel !== next.channel) || !next.loadCategories(data)) {
        return null;
      }
    }
    next.rows.push(...this.rows);
    next.cursors.push(...this.cursors);
    if (cursor !== null) {
      next.next = text(cursor);
      next.cursors.push(next.next);
    }
    let last: number = next.rows.length > 0 ? next.rows[next.rows.length - 1].rank : 0;
    for (const rawItem of raw as Object[]) {
      const item: Fields | null = record(rawItem);
      if (!item) {
        return null;
      }
      const row: DiscoveryItem | null = this.ranking ? DiscoveryItem.rankItem(item, this.platform, last)
        : DiscoveryItem.favorite(item);
      if (!row) {
        return null;
      }
      if (this.ranking || !next.rows.some(old => old.platform === row.platform && old.key === row.key)) {
        next.rows.push(row);
      }
      last = row.rank;
    }
    return next;
  }
}
