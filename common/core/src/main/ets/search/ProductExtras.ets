// HM-12 收藏、价格走势。只传稳定商品引用。金额始终是安全整数分。
import { CodePoints } from '../text/CodePoints';
import { ApiRequest, ApiResult } from '../network/ApiClient';
import { RetryAfterGate } from '../network/RetryAfterGate';
import { SearchApiPort, disableMillisOf } from './SearchController';

type Fields = Record<string, Object>;

export class ProductRef {
  readonly platform: string;
  readonly key: string;

  constructor(platform: string, key: string) {
    this.platform = platform;
    this.key = key;
  }

  get valid(): boolean {
    return ['taobao', 'jd', 'pdd'].indexOf(this.platform) >= 0 && CodePoints.split(this.key).length >= 3
      && CodePoints.split(this.key).length <= 128 && !/[\u0000-\u001f\u007f]/.test(this.key) && this.key.trim() === this.key;
  }

  get id(): string {
    return this.platform + '/' + this.key;
  }

  fields(): Record<string, string> {
    const params: Record<string, string> = {};
    params['platform'] = this.platform;
    params['product_key'] = this.key;
    return params;
  }

  matches(card: Fields): boolean {
    return this.valid && this.platform === card['platform'] && this.key === card['product_key'];
  }
}

/** 每份只属于一个会话。批删逐批结算，失败时已成功的部分仍通知界面，不重发、不推断后续成功。 */
export class FavoriteEditor {
  private readonly api: SearchApiPort;
  private readonly owner: () => boolean;
  private readonly gate: RetryAfterGate;
  private readonly force: () => void;
  private readonly changes: Map<string, boolean> = new Map<string, boolean>();
  private listeners: (() => void)[] = [];
  private revision: number = 0;
  private writing: boolean = false;
  private retryKey: string | null = null;
  private retryInput: string = '';
  private readonly unsubscribe: () => void;
  private left: boolean = false;

  constructor(api: SearchApiPort, owner: () => boolean, gate: RetryAfterGate, force: () => void) {
    this.api = api;
    this.owner = owner;
    this.gate = gate;
    this.force = force;
    this.unsubscribe = gate.subscribe((): void => this.emit());
  }

  get version(): number {
    return this.revision;
  }

  get blocked(): boolean {
    return this.left || !this.owner() || this.writing || this.gate.active;
  }

  state(ref: ProductRef, baseline: boolean): boolean {
    return !this.left && this.owner() ? this.changes.get(ref.id) ?? baseline : false;
  }

  subscribe(listener: () => void): () => void {
    this.listeners.push(listener);
    return (): void => {
      this.listeners = this.listeners.filter((item: () => void): boolean => item !== listener);
    };
  }

  private emit(): void {
    for (const listener of this.listeners.slice()) {
      try {
        listener();
      } catch (e) {
        // 一个已离开的页面不影响其余观察者。
      }
    }
  }

  leave(): void {
    this.left = true;
    this.unsubscribe();
    this.changes.clear();
    this.retryKey = null;
    this.retryInput = '';
    this.emit();
    this.listeners = [];
  }

  private async send(req: ApiRequest, refs: ProductRef[], add: boolean, permit: () => boolean): Promise<string> {
    const input = req.operationId + JSON.stringify(refs.map((ref: ProductRef): string => ref.id));
    const alive = (): boolean => !this.left && this.owner();
    req.owner = alive;
    req.sendAllowed = (): boolean => alive() && permit() && this.gate.sendAllowed();
    req.idempotencyKey = this.retryInput === input ? this.retryKey : null;
    if (!req.sendAllowed()) {
      return 'favorite.failed';
    }
    let result: ApiResult;
    try {
      result = await this.api.request(req);
    } catch (e) {
      return 'favorite.failed';
    }
    if (!alive()) {
      return 'favorite.failed';
    }
    if (!result.ok) {
      this.retryInput = input;
      this.retryKey = result.code < 0 || result.httpStatus >= 500 ? result.idempotencyKey ?? req.idempotencyKey : null;
      if (result.code === 10405) {
        this.force();
      }
      if (result.code === 42901) {
        this.gate.start(disableMillisOf(result));
        return 'error.42901';
      }
      return result.code === 20001 && result.data['reason'] === 'favorites_full' ?
        'error.20001.favorites_full' : 'favorite.failed';
    }
    this.retryInput = '';
    this.retryKey = null;
    if (add && (!refs[0].matches(result.data) || typeof result.data['favorited_at'] !== 'string'
      || !Number.isFinite(Date.parse(result.data['favorited_at'] as string)))) {
      return 'favorite.failed';
    }
    for (const ref of refs) {
      this.changes.set(ref.id, add);
    }
    this.revision++;
    this.emit();
    return '';
  }

  async set(ref: ProductRef, add: boolean, permit: () => boolean): Promise<string> {
    if (this.blocked || !ref.valid || !permit()) {
      return this.gate.active ? 'error.42901' : 'favorite.failed';
    }
    this.writing = true;
    this.emit();
    try {
      const request = new ApiRequest(add ? 'addFavorite' : 'removeFavorite', ref.fields());
      return await this.send(request, [ref], add, permit);
    } finally {
      this.writing = false;
      this.emit();
    }
  }

  async removeAll(refs: ProductRef[], permit: () => boolean): Promise<string> {
    if (this.blocked || !refs.length || !permit()) {
      return this.gate.active ? 'error.42901' : 'favorite.failed';
    }
    const ids = new Set<string>();
    const selected: ProductRef[] = [];
    for (const ref of refs) {
      if (!ref.valid) {
        return 'favorite.failed';
      }
      if (!ids.has(ref.id)) {
        ids.add(ref.id);
        selected.push(ref);
      }
    }
    this.writing = true;
    this.emit();
    try {
      for (let i = 0; i < selected.length; i += 100) {
        const batch = selected.slice(i, i + 100);
        const fields: Fields = {};
        fields['items'] = batch.map((ref: ProductRef): Record<string, string> => ref.fields());
        const request = new ApiRequest('batchDeleteFavorites', {}, '', JSON.stringify(fields));
        const error = await this.send(request, batch, false, permit);
        if (error) {
          return error;
        }
      }
      return '';
    } finally {
      this.writing = false;
      this.emit();
    }
  }
}

export class DailyPrice {
  readonly date: string;
  readonly day: number;
  readonly fen: number;

  constructor(date: string, day: number, fen: number) {
    this.date = date;
    this.day = day;
    this.fen = fen;
  }
}

export class PriceHistory {
  readonly points: DailyPrice[];
  readonly source: string;
  readonly modeFen: number | null;
  readonly lowFen: number;
  readonly start: string;

  private constructor(points: DailyPrice[], source: string, modeFen: number | null) {
    this.points = points;
    this.source = source;
    this.modeFen = modeFen;
    this.start = points.length ? points[0].date : '';
    let low = points.length ? points[0].fen : 0;
    for (const point of points) {
      low = Math.min(point.fen, low);
    }
    this.lowFen = low;
  }

  static suffix(platform: string, coupon: boolean): string {
    return (platform === 'pdd' ? '.pdd' : '') + (coupon ? '' : '.general');
  }

  static fen(value: Object | null | undefined): number | null {
    return typeof value === 'number' && Number.isSafeInteger(value) && value >= 0 ? value : null;
  }

  private static day(value: string): number | null {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) {
      return null;
    }
    const ms = Date.parse(value + 'T00:00:00Z');
    return !Number.isFinite(ms) || new Date(ms).toISOString().substring(0, 10) !== value ? null : ms / 86400000;
  }

  static parse(data: Fields, platform: string): PriceHistory | null {
    const raw = data['points'];
    const source = data['source_key'];
    const prefix = 'price_trend.source' + (platform === 'pdd' ? '.pdd' : '');
    if (!Array.isArray(raw) || raw.length > 30 || data['window_days'] !== 30
      || typeof source !== 'string' || (source !== prefix && source !== prefix + '.general')) {
      return null;
    }
    const mode = PriceHistory.fen(data['mode_price_fen']);
    const points: DailyPrice[] = [];
    if (data['status'] === 'no_data') {
      return raw.length === 0 && data['start_date'] === null && mode === null ?
        new PriceHistory(points, source, null) : null;
    }
    if (data['status'] !== 'ok' || raw.length < 2) {
      return null;
    }
    for (const value of raw as Object[]) {
      if (!value || typeof value !== 'object' || Array.isArray(value)) {
        return null;
      }
      const item = value as Fields;
      const date = item['date'];
      const fen = PriceHistory.fen(item['final_price_fen']);
      if (typeof date !== 'string' || fen === null) {
        return null;
      }
      const day = PriceHistory.day(date);
      if (day === null || (points.length > 0 && (day <= points[points.length - 1].day || day - points[0].day >= 30))) {
        return null;
      }
      points.push(new DailyPrice(date, day, fen));
    }
    return data['start_date'] === points[0].date ? new PriceHistory(points, source, mode) : null;
  }
}

/** 展开才读，折叠、换品、离页或切换账号后忽略在途响应。 */
export class PriceHistoryReader {
  private readonly api: SearchApiPort;
  private active: (() => boolean) | null = null;
  private readonly scope: () => string;

  constructor(api: SearchApiPort, scope: () => string) {
    this.api = api;
    this.scope = scope;
  }

  cancel(): void {
    const owner = this.active;
    this.active = null;
    if (owner !== null) {
      this.api.cancelOwned(owner);
    }
  }

  async read(ref: ProductRef, apply: (history: PriceHistory | null) => void): Promise<void> {
    this.cancel();
    if (!ref.valid) {
      apply(null);
      return;
    }
    const scope = this.scope();
    const path: Record<string, string> = {};
    path['product_key'] = ref.key;
    const request = new ApiRequest('getProductPriceTrend', path, 'platform=' + encodeURIComponent(ref.platform));
    const owner = (): boolean => this.active === owner && this.scope() === scope;
    this.active = owner;
    request.owner = owner;
    try {
      const result = await this.api.request(request);
      if (owner()) {
        this.active = null;
        apply(result.ok ? PriceHistory.parse(result.data, ref.platform) : null);
      }
    } catch (e) {
      if (owner()) {
        this.active = null;
        apply(null);
      }
    } finally {
      if (this.active === owner) {
        this.active = null;
      }
    }
  }
}
