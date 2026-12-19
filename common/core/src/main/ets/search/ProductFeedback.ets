// F-PROD-15。记录本次所见的报价，只保留契约允许的字段。页面关闭立即丢弃输入。
import { CodePoints } from '../text/CodePoints';
import { ApiRequest, ApiResult } from '../network/ApiClient';
import { RetryAfterGate } from '../network/RetryAfterGate';
import { SearchApiPort, disableMillisOf } from './SearchController';
import { PriceHistory, ProductRef } from './ProductExtras';

type ProductFields = Record<string, Object>;

export class FeedbackQuote {
  readonly ref: ProductRef;
  readonly source: string;
  private readonly quote: Record<string, Object | null>;

  private constructor(ref: ProductRef, quote: Record<string, Object | null>) {
    this.ref = ref;
    this.quote = quote;
    this.source = ref.id + '|' + JSON.stringify(quote);
  }

  static read(ref: ProductRef, card: ProductFields, rebateVisible: boolean): FeedbackQuote | null {
    const link = card['link_id'];
    const at = card['quoted_at'];
    const finalPrice = PriceHistory.fen(card['final_price_fen']);
    if (!ref.matches(card) || typeof link !== 'string' || (link as string).trim().length === 0
      || (link as string).length > 64 || finalPrice === null || typeof at !== 'string'
      || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})$/.test(at as string)
      || !Number.isFinite(Date.parse(at as string))) {
      return null;
    }
    const quote: Record<string, Object | null> = {};
    quote['platform'] = ref.platform;
    quote['link_id'] = link;
    quote['quoted_at'] = at;
    quote['shown_final_price_fen'] = finalPrice;
    // 接口只收一个数。页面显示区间时保留可见的下限，不展示返利金额时传 null。
    quote['shown_rebate_fen'] = rebateVisible ? PriceHistory.fen(card['rebate_min_fen']) : null;
    const item = card['item_ref'];
    if (typeof item === 'string' && (item as string).length > 0 && CodePoints.split(item as string).length <= 1024) {
      quote['item_ref'] = item;
    }
    return new FeedbackQuote(ref, quote);
  }

  body(reason: string, note: string): string {
    if (!ProductFeedback.reasons.includes(reason) || CodePoints.split(note).length > ProductFeedback.limit) {
      return '';
    }
    const data: Record<string, Object | null> = {};
    Object.keys(this.quote).forEach((key: string): void => {
      data[key] = this.quote[key];
    });
    data['reason'] = reason;
    if (note.trim().length > 0) {
      data['note'] = note.trim();
    }
    return JSON.stringify(data);
  }
}

export class ProductFeedback {
  static readonly reasons: string[] = ['price', 'rebate', 'info', 'other'];
  static readonly limit: number = 100;
  private readonly api: SearchApiPort;
  private readonly eligible: () => boolean;
  private readonly gate: RetryAfterGate;
  private readonly force: () => void;
  private owner: (() => boolean) | null = null;
  private previous: string = '';
  private key: string | null = null;
  private disabled: boolean = false;
  private quote: FeedbackQuote | null = null;
  private readonly unsubscribe: () => void;
  changed: () => void = (): void => {};

  constructor(api: SearchApiPort, eligible: () => boolean, gate: RetryAfterGate, force: () => void) {
    this.api = api;
    this.eligible = eligible;
    this.gate = gate;
    this.force = force;
    this.unsubscribe = gate.subscribe((): void => this.changed());
  }

  static enabled(features: ProductFields | null): boolean {
    const flags = features?.['flags'];
    if (flags === undefined || flags === null) {
      return true;
    }
    if (typeof flags !== 'object' || Array.isArray(flags)) {
      return false;
    }
    const flag = (flags as ProductFields)['product_feedback'];
    return flag === undefined || flag === true;
  }

  static note(text: string): string {
    return CodePoints.split(text).slice(0, ProductFeedback.limit).join('');
  }

  get visible(): boolean {
    return this.eligible() && !this.disabled && this.quote !== null;
  }

  get limited(): boolean {
    return this.gate.active;
  }

  setQuote(value: FeedbackQuote | null): boolean {
    if (this.quote?.source === value?.source) {
      return false;
    }
    this.dismiss();
    this.quote = value;
    return true;
  }

  dismiss(): void {
    const owner = this.owner;
    this.owner = null;
    this.previous = '';
    this.key = null;
    if (owner !== null) {
      this.api.cancelOwned(owner);
    }
  }

  leave(): void {
    this.unsubscribe();
    this.dismiss();
    this.quote = null;
    this.disabled = true;
  }

  async submit(reason: string, note: string): Promise<string> {
    const quote = this.quote;
    if (!this.visible || quote === null || this.owner !== null) {
      return 'error.50001';
    }
    if (this.gate.active) {
      return 'error.42901';
    }
    const text = quote.body(reason, note);
    if (text === '') {
      return 'error.20001';
    }
    const active = (): boolean => this.owner === active && this.quote === quote && this.visible;
    this.owner = active;
    const path: Record<string, string> = {};
    path['product_key'] = quote.ref.key;
    const request = new ApiRequest('submitProductFeedback', path, '', text);
    request.owner = active;
    request.sendAllowed = (): boolean => active() && !this.gate.active;
    request.idempotencyKey = text === this.previous ? this.key : null;
    request.autoRetry = false;
    try {
      const result: ApiResult = await this.api.request(request);
      if (!active()) {
        return 'error.50001';
      }
      const id = result.data['feedback_id'];
      if (result.ok && typeof id === 'string' && (id as string).trim().length > 0) {
        this.previous = '';
        this.key = null;
        return 'feedback.sent';
      }
      this.previous = text;
      this.key = result.code < 0 || result.httpStatus >= 500 || result.ok ?
        result.idempotencyKey ?? request.idempotencyKey : null;
      if (result.code === 42901) {
        this.gate.start(disableMillisOf(result));
      } else if (result.code === 30145) {
        this.disabled = true;
      } else if (result.code === 10405) {
        this.force();
      }
      return result.code > 0 ? 'error.' + result.code : 'error.50001';
    } catch (error) {
      if (active()) {
        this.previous = text;
        this.key = request.idempotencyKey;
      }
      return 'error.50001';
    } finally {
      if (this.owner === active) {
        this.owner = null;
      }
    }
  }
}
