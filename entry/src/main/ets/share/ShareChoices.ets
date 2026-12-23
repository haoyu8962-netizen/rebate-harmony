/** 识别与收藏页只选择可用商品。收藏永远不携带收藏接口登记的 link 或旧 item_ref 生成分享。 */
export class ShareChoice {
  readonly platform: string;
  readonly key: string;
  readonly card: Record<string, Object>;
  readonly favorite: boolean;

  constructor(card: Record<string, Object>, favorite: boolean) {
    this.platform = card['platform'] as string;
    this.key = card['product_key'] as string;
    this.card = card;
    this.favorite = favorite;
  }

  get title(): string {
    const value: Object | undefined = this.card['title'];
    return typeof value === 'string' ? value as string : '';
  }

  matchesTitle(query: string): boolean {
    return this.title.toLowerCase().includes(query.trim().toLowerCase());
  }

  static from(card: Record<string, Object> | null, favorite: boolean): ShareChoice | null {
    if (card === null || card['availability'] !== 'ok' || card['stale'] === true
      || (card['rebate_basis'] !== 'normal' && card['rebate_basis'] !== 'price_compare_risk')) {
      return null;
    }
    const age: Object | undefined = card['age_sec'];
    if (age !== undefined && (typeof age !== 'number' || !Number.isSafeInteger(age as number)
      || (age as number) < 0 || (age as number) > 300)) {
      return null;
    }
    const code: Object | undefined = card['platform'];
    const id: Object | undefined = card['product_key'];
    const amount: Object | undefined = card['rebate_max_fen'];
    if (typeof code !== 'string' || (code as string).length === 0 || typeof id !== 'string'
      || (id as string).length < 3 || (id as string).length > 128 || typeof amount !== 'number'
      || !Number.isSafeInteger(amount as number) || (amount as number) <= 0) {
      return null;
    }
    return new ShareChoice(card, favorite);
  }

  /** 分享入口只列出配置中已开通且运行时未停服的平台。 */
  static enabledPlatforms(features: string | null, purchase: (platform: string) => string): string[] {
    if (!features) {
      return [];
    }
    try {
      const json: Record<string, Object> = JSON.parse(features) as Record<string, Object>;
      const status: Record<string, Object> = json['platform_status'] as Record<string, Object>;
      if (!status || typeof status !== 'object' || Array.isArray(status)) {
        return [];
      }
      return Object.keys(status).filter((code: string): boolean => status[code] === 'on' && purchase(code) === 'on');
    } catch (e) {
      return [];
    }
  }

  /** 给详情种子与卡片显示用。跳转分享时收藏只传 platform 和 product_key。 */
  params(): Record<string, Object> {
    const params: Record<string, Object> = {};
    params['platform'] = this.platform;
    params['product_key'] = this.key;
    const link: Object | undefined = this.card['link_id'];
    if (!this.favorite && typeof link === 'string' && (link as string).length > 0) {
      params['link_id'] = link;
    }
    return params;
  }
}

export class ShareFavorites {
  readonly choices: ShareChoice[] = [];
  readonly cursors: string[] = [];
  skipped: number = 0;
  cursor: string | null = null;

  /** 只在整页有效时返回新快照，出错时保留此前的勾选和游标。 */
  append(data: Record<string, Object>): ShareFavorites | null {
    const items: Object | undefined = data['items'];
    const cursor: Object | null | undefined = data['next_cursor'];
    if (!Array.isArray(items) || (cursor !== null && (typeof cursor !== 'string'
      || (cursor as string).length === 0 || this.cursors.indexOf(cursor as string) >= 0))) {
      return null;
    }
    const next: ShareFavorites = new ShareFavorites();
    next.choices.push(...this.choices);
    next.skipped = this.skipped;
    next.cursors.push(...this.cursors);
    if (cursor !== null) {
      next.cursor = cursor as string;
      next.cursors.push(cursor as string);
    }
    for (const raw of items as Object[]) {
      if (raw === null || typeof raw !== 'object' || Array.isArray(raw)) {
        return null;
      }
      const item: Record<string, Object> = raw as Record<string, Object>;
      const card: Object | undefined = item['product_card'];
      if (item['invalid'] !== false || !card || typeof card !== 'object' || Array.isArray(card)) {
        next.skipped++;
        continue;
      }
      const choice: ShareChoice | null = ShareChoice.from(card as Record<string, Object>, true);
      if (choice === null || choice.platform !== item['platform'] || choice.key !== item['product_key']) {
        next.skipped++;
        continue;
      }
      if (!next.choices.some((old: ShareChoice): boolean => old.platform === choice.platform && old.key === choice.key)) {
        next.choices.push(choice);
      }
    }
    return next;
  }
}
