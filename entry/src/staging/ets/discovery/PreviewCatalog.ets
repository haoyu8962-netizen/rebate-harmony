/** 仅 Debug/Preview 目录内使用。清单与分类只持有商品引用，所有价格来自当次样例报价。 */
export class DirectoryGroup {
  readonly title: string;
  readonly symbol: string;
  readonly words: string[];

  constructor(title: string, symbol: string, words: string[]) {
    this.title = title;
    this.symbol = symbol;
    this.words = words;
  }
}

export class DiscoveryTheme {
  readonly title: string;
  readonly intro: string;
  readonly refs: string[];
  readonly ceiling: number | null;

  constructor(title: string, intro: string, refs: string[], ceiling: number | null = null) {
    this.title = title;
    this.intro = intro;
    this.refs = refs;
    this.ceiling = ceiling;
  }
}

/** 所有金额为整数分。price 为单件最终展示价，已经扣券，不再扣除返利或优惠券。 */
export class PreviewQuote {
  readonly ref: string;
  readonly platform: string;
  readonly title: string;
  readonly price: number;
  readonly coupon: number;
  readonly rebate: number;
  readonly terms: string[];
  readonly style: string;
  readonly quotedAt: number;
  readonly expiresAt: number;

  constructor(ref: string, platform: string, title: string, price: number, coupon: number, rebate: number,
    terms: string[], quotedAt: number, expiresAt: number, style: string = 'single') {
    this.ref = ref;
    this.platform = platform;
    this.title = title;
    this.price = price;
    this.coupon = coupon;
    this.rebate = rebate;
    this.terms = terms;
    this.quotedAt = quotedAt;
    this.expiresAt = expiresAt;
    this.style = style;
  }

  valid(now: number): boolean {
    return this.ref !== '' && this.platform !== '' && this.title.trim() !== ''
      && (this.style === 'single' || this.style === 'group' || this.style === 'from')
      && Number.isSafeInteger(this.price) && this.price > 0 && Number.isSafeInteger(this.coupon) && this.coupon >= 0
      && Number.isSafeInteger(this.price + this.coupon) && Number.isSafeInteger(this.rebate) && this.rebate >= 0
      && Number.isFinite(now) && Number.isFinite(this.quotedAt) && Number.isFinite(this.expiresAt)
      && this.quotedAt <= now && now - this.quotedAt <= 300000 && now < this.expiresAt;
  }
}

export class PreviewCatalog {
  readonly groups: DirectoryGroup[];
  readonly themes: DiscoveryTheme[];
  private readonly quotes: Map<string, PreviewQuote> = new Map<string, PreviewQuote>();
  private readonly platforms: string[];
  private readonly clock: () => number;

  constructor(groups: DirectoryGroup[], themes: DiscoveryTheme[], quotes: PreviewQuote[], platforms: string[],
    clock: () => number) {
    this.groups = groups;
    this.themes = themes;
    this.platforms = platforms;
    this.clock = clock;
    for (const quote of quotes) {
      const old: PreviewQuote | undefined = this.quotes.get(quote.ref);
      if (!old || old.quotedAt <= quote.quotedAt) {
        this.quotes.set(quote.ref, quote);
      }
    }
  }

  get(ref: string): PreviewQuote | null {
    const quote: PreviewQuote | undefined = this.quotes.get(ref);
    return quote && this.platforms.includes(quote.platform) && quote.valid(this.clock()) ? quote : null;
  }

  title(ref: string): string {
    return this.quotes.get(ref)?.title ?? '';
  }

  // 失效收藏是独立状态。过期价格不构成自动移除收藏的依据。
  invalid(ref: string): boolean {
    const quote: PreviewQuote | undefined = this.quotes.get(ref);
    return !quote || quote.style === 'off_shelf';
  }

  // 词只由已登记的类目与本地商品关联提供。忽略 URL、口令和未登记词，不触发搜索、转链或导航。
  activeWords(group: DirectoryGroup): string[] {
    if (!this.groups.includes(group)) {
      return [];
    }
    return group.words.filter((word: string, index: number): boolean => group.words.indexOf(word) === index
      && /^[a-zA-Z0-9\u4e00-\u9fa5 ]{1,20}$/.test(word) && word.trim() === word
      && Array.from(this.quotes.values()).some(q => q.terms.includes(word) && this.get(q.ref) !== null));
  }

  directory(): DirectoryGroup[] {
    return this.groups.filter(group => this.activeWords(group).length > 0);
  }

  results(group: DirectoryGroup, selected: string): string[] {
    const active: string[] = this.activeWords(group);
    const terms: string[] = !selected ? active : active.filter(word => word === selected);
    return Array.from(this.quotes.values()).filter(q => this.get(q.ref) !== null &&
      q.terms.some(word => terms.includes(word))).map(q => q.ref);
  }

  items(theme: DiscoveryTheme, onlyCoupon: boolean, ascending: boolean): string[] {
    if (!this.themes.includes(theme) || (theme.ceiling !== null
      && (!Number.isSafeInteger(theme.ceiling) || theme.ceiling <= 0))) {
      return [];
    }
    const ordered: PreviewQuote[] = [];
    for (const ref of theme.refs) {
      const quote: PreviewQuote | null = this.get(ref);
      if (!quote || (onlyCoupon && quote.coupon <= 0)
        || (theme.ceiling !== null && (quote.style !== 'single' || quote.price > theme.ceiling))
        || ordered.some(item => item.ref === ref)) {
        continue;
      }
      ordered.push(quote);
    }
    if (ascending) {
      ordered.sort((a: PreviewQuote, b: PreviewQuote): number => a.price - b.price
        || theme.refs.indexOf(a.ref) - theme.refs.indexOf(b.ref));
    }
    return ordered.map(row => row.ref);
  }
}
