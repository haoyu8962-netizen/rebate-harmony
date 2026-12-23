import { ApiOutcome, ApiRequest, ApiResult } from '../network/ApiClient';
import { SearchApiPort } from '../search/SearchController';
import { PublicPhotoUrl } from '../share/PublicPhotoUrl';
import { TradeJson } from '../trade/TradeJson';

export class DataCopyItem {
  readonly id: string;
  readonly generated: number;
  readonly expires: number;

  constructor(id: string, generated: number, expires: number) {
    this.id = id;
    this.generated = generated;
    this.expires = expires;
  }
}

export interface DataCopySaver {
  save(url: string, active: () => boolean): Promise<string>;
  cancel(): void;
}

/** 只接收本人列表中的有效副本。短时链接只在点击后获取，绝不存入页面模型或系统浏览器历史。 */
@ObservedV2
export class DataCopies {
  static readonly SAVED: string = 'saved';
  static readonly CANCELLED: string = 'cancelled';
  static readonly FAILED: string = 'failed';
  /** 本机与服务端时间相差不超过 5 分钟时不校准（ApiClient.serverNow），判断「生成时间」「链接时效」要留出这段误差。 */
  private static readonly CLOCK_TOLERANCE: number = 300000;
  /** 下载链接的时效（毫秒）。 */
  private static readonly LINK_LIFE: number = 300000;
  @Trace phase: string = 'loading';
  @Trace downloading: string = '';
  @Trace items: DataCopyItem[] = [];
  @Trace messageKey: string = '';
  private readonly api: SearchApiPort;
  private readonly saver: DataCopySaver | null;
  private readonly current: () => boolean;
  private readonly now: () => number;
  private owner: (() => boolean) | null = null;
  private closed: boolean = false;
  private sweep: number = -1;

  constructor(api: SearchApiPort, current: () => boolean, saver: DataCopySaver | null = null,
    now: () => number = Date.now) {
    this.api = api;
    this.current = current;
    this.saver = saver;
    this.now = now;
  }

  private static timestamp(data: Record<string, Object>, name: string): number {
    const time = TradeJson.text(data, name);
    if (!time || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})$/.test(time)) {
      return 0;
    }
    const ms = Date.parse(time);
    return Number.isFinite(ms) && ms > 0 ? ms : 0;
  }

  static read(data: Record<string, Object>, now: number): DataCopyItem[] {
    const copies: DataCopyItem[] = [];
    const seen = new Set<string>();
    for (const row of TradeJson.objects(data, 'items')) {
      const id = TradeJson.text(row, 'copy_id');
      const status = TradeJson.text(row, 'status');
      const generated = DataCopies.timestamp(row, 'generated_at');
      const expires = DataCopies.timestamp(row, 'expires_at');
      if (!id || id.length > 64 || !/^[a-zA-Z0-9_-]+$/.test(id) || /\s/.test(id) || seen.has(id) ||
        (status !== 'ready' && status !== 'delivered') || !generated || generated > now + DataCopies.CLOCK_TOLERANCE || expires <= now) {
        continue;
      }
      seen.add(id);
      copies.push(new DataCopyItem(id, generated, expires));
    }
    return copies.sort((a: DataCopyItem, b: DataCopyItem): number => b.generated - a.generated);
  }

  static link(data: Record<string, Object>, copy: DataCopyItem, now: number): string | null {
    const url = TradeJson.text(data, 'url');
    const until = DataCopies.timestamp(data, 'url_expires_at');
    if (!url || url.length > 2048 || !PublicPhotoUrl.allowed(url) || url.includes('#') || until <= now ||
      until > copy.expires || until - now > DataCopies.LINK_LIFE + DataCopies.CLOCK_TOLERANCE) {
      return null;
    }
    return url;
  }

  /** 服务端交付格式为加密 ZIP，无归档注释。HTML 错误页、未加密文件或缺尾文件不落到用户目录。 */
  static archive(head: Uint8Array, end: Uint8Array, size: number): boolean {
    if (size < 98 || head.length < 10 || end.length !== 22 || head[0] !== 80 || head[1] !== 75 ||
      head[2] !== 3 || head[3] !== 4 || (head[6] & 1) !== 1 || end[0] !== 80 || end[1] !== 75 ||
      end[2] !== 5 || end[3] !== 6 || end[20] !== 0 || end[21] !== 0) {
      return false;
    }
    const view = new DataView(end.buffer, end.byteOffset, end.byteLength);
    return view.getUint16(10, true) > 0 && view.getUint32(12, true) >= 46 &&
      view.getUint32(16, true) >= 30 && view.getUint32(12, true) + view.getUint32(16, true) === size - 22;
  }

  private clearTimer(): void {
    if (this.sweep !== -1) {
      clearTimeout(this.sweep);
      this.sweep = -1;
    }
  }

  private refreshExpiry(): void {
    this.clearTimer();
    if (!this.current() || this.closed) {
      this.items = [];
      return;
    }
    const now = this.now();
    this.items = this.items.filter((copy: DataCopyItem): boolean => copy.expires > now);
    if (this.items.length > 0) {
      let delay = 86400000;
      for (const copy of this.items) {
        delay = Math.min(delay, copy.expires - now);
      }
      this.sweep = setTimeout((): void => this.refreshExpiry(), delay);
    }
  }

  private start(): (() => boolean) | null {
    if (!this.current() || this.closed || this.owner !== null) {
      return null;
    }
    const active = (): boolean => !this.closed && this.owner === active && this.current();
    this.owner = active;
    this.messageKey = '';
    return active;
  }

  private async send(request: ApiRequest, active: () => boolean): Promise<ApiResult> {
    request.owner = active;
    request.sendAllowed = active;
    request.navigationPermit = active;
    return this.api.request(request);
  }

  async load(): Promise<void> {
    const active = this.start();
    if (active === null) {
      return;
    }
    this.clearTimer();
    this.phase = 'loading';
    this.items = [];
    try {
      const result = await this.send(new ApiRequest('listMyDataCopies'), active);
      if (!active()) {
        return;
      }
      if (result.outcome === ApiOutcome.SUCCESS && Array.isArray(result.data['items'])) {
        this.items = DataCopies.read(result.data, this.now());
        this.phase = 'ready';
        this.refreshExpiry();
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

  async download(copy: DataCopyItem): Promise<void> {
    const saver = this.saver;
    if (!saver || !this.items.includes(copy) || this.phase !== 'ready') {
      return;
    }
    const active = this.start();
    if (active === null) {
      return;
    }
    this.downloading = copy.id;
    try {
      if (copy.expires <= this.now()) {
        this.messageKey = 'data_copy.unavailable';
        return;
      }
      const params: Record<string, string> = {};
      params['id'] = copy.id;
      const result = await this.send(new ApiRequest('getMyDataCopyDownload', params), active);
      if (!active()) {
        return;
      }
      if (result.outcome === ApiOutcome.BUSINESS_ERROR && result.code === 30701) {
        this.items = this.items.filter((item: DataCopyItem): boolean => item.id !== copy.id);
        this.messageKey = 'data_copy.unavailable';
        return;
      }
      const url = result.outcome === ApiOutcome.SUCCESS ? DataCopies.link(result.data, copy, this.now()) : null;
      if (url === null) {
        this.messageKey = 'data_copy.failed';
        return;
      }
      const saved = await saver.save(url, (): boolean => active() && this.now() < copy.expires);
      if (active() && saved !== DataCopies.CANCELLED) {
        this.messageKey = saved === DataCopies.SAVED ? 'data_copy.saved' : 'data_copy.failed';
      }
    } catch (error) {
      if (active()) {
        this.messageKey = 'data_copy.failed';
      }
    } finally {
      if (this.owner === active) {
        this.owner = null;
        this.downloading = '';
        this.refreshExpiry();
      }
    }
  }

  leave(): void {
    this.closed = true;
    this.clearTimer();
    this.items = [];
    this.downloading = '';
    this.messageKey = '';
    const active = this.owner;
    this.owner = null;
    this.saver?.cancel();
    if (active !== null) {
      this.api.cancelOwned(active);
    }
  }
}
