// 每个可见页面独立持有。所有展示和点击均绑定同一份快照，失效后不再显示或转交旧内容。
import { HomeContractPort, HomeTimer, SystemHomeTimer } from './HomeController';
import { HomeAction } from './HomeModels';
import { HomeJsonRead } from './HomeJson';
import { SlotContent, SlotItem, SlotRules } from './OperationSlots';
import { ProductRef } from '../search/ProductExtras';

export class SlotSnapshot {
  readonly content: SlotContent;
  readonly revision: number;

  constructor(content: SlotContent, revision: number) {
    this.content = content;
    this.revision = revision;
  }
}

export class SlotReader {
  private readonly page: string;
  private readonly api: HomeContractPort;
  private readonly rules: SlotRules;
  private readonly timer: HomeTimer;
  private readonly clock: () => number;
  private readonly scope: () => string;
  private serial: number = 0;
  private revision: number = 0;
  private scopeId: string = '';
  private alarm: number = -1;
  private display: SlotSnapshot | null = null;
  open: (action: HomeAction) => void = (_action: HomeAction): void => {};
  image: (item: SlotItem) => Promise<string> = (_item: SlotItem): Promise<string> => Promise.resolve('');
  cancelImages: () => void = (): void => {};

  constructor(page: string, api: HomeContractPort, rules: SlotRules, scope: () => string,
    clock: () => number = Date.now, timer: HomeTimer = new SystemHomeTimer()) {
    this.page = page;
    this.api = api;
    this.rules = rules;
    this.scope = scope;
    this.clock = clock;
    this.timer = timer;
  }

  clear(): void {
    const previous = this.serial++;
    this.scopeId = '';
    this.display = null;
    if (this.alarm >= 0) {
      this.timer.cancel(this.alarm);
      this.alarm = -1;
    }
    this.api.cancel(previous);
    this.cancelImages();
  }

  private active(): boolean {
    return this.scopeId.length > 0 && this.scopeId === this.scope();
  }

  private static products(data: Record<string, Object>, limit: number): Record<string, Object>[] {
    const items = HomeJsonRead.arrayOf(data['items']);
    const result: Record<string, Object>[] = [];
    const seen = new Set<string>();
    if (items === null) {
      return result;
    }
    for (const raw of items) {
      const object = HomeJsonRead.objectOf(raw);
      if (object === null) {
        continue;
      }
      const ref = new ProductRef(HomeJsonRead.stringOf(object['platform']) ?? '',
        HomeJsonRead.stringOf(object['product_key']) ?? '');
      if (!ref.valid || seen.has(ref.id) || (HomeJsonRead.stringOf(object['title']) ?? '').trim().length === 0) {
        continue;
      }
      seen.add(ref.id);
      result.push(object as Record<string, Object>);
      if (result.length >= limit) {
        break;
      }
    }
    return result;
  }

  async load(publish: (value: SlotSnapshot | null) => void): Promise<void> {
    this.clear();
    publish(null);
    const generation = this.serial;
    this.scopeId = this.scope();
    const owns = (): boolean => this.serial === generation && this.active();
    if (!owns()) {
      return;
    }
    try {
      const result = await this.api.getPage(this.page, false, owns);
      if (!owns() || !result.ok) {
        return;
      }
      const content = this.rules.decode(this.page, result.data, this.clock());
      if (content === null) {
        return;
      }
      if (content.type === 'product_scroll') {
        const valid = (): boolean => owns() && this.clock() < content.until;
        const rows = await this.api.listSectionItems('search', 'search_top', null, false, valid);
        if (!valid() || !rows.ok) {
          return;
        }
        content.products = SlotReader.products(rows.data, content.moreLimit);
      }
      const render = (): void => {
        if (generation !== this.serial) {
          return;
        }
        if (this.alarm >= 0) {
          this.timer.cancel(this.alarm);
          this.alarm = -1;
        }
        const now = this.clock();
        const next = content.removeExpired(now);
        if (!owns() || content.empty) {
          this.clear();
          publish(null);
          return;
        }
        this.display = new SlotSnapshot(content, ++this.revision);
        publish(this.display);
        if (next !== Number.MAX_SAFE_INTEGER && owns()) {
          this.alarm = this.timer.schedule(Math.max(1, Math.min(2147483647, next - now)), render);
        }
      };
      render();
      if (this.page === 'me' && owns()) {
        // 图标与文字独立。只打开两个取图任务，图标失败时原位置保留系统符号。
        const queue = content.items.slice();
        const worker = async (): Promise<void> => {
          while (queue.length > 0 && owns()) {
            const item = queue.shift();
            if (item === undefined || this.clock() >= item.until) {
              continue;
            }
            try {
              const image = await this.image(item);
              if (owns() && image.length > 0 && this.clock() < item.until && content.items.includes(item)) {
                item.verifiedImage = image;
                render();
              }
            } catch (err) {
              continue;
            }
          }
        };
        await Promise.all([worker(), worker()]);
      }
    } catch (err) {
      if (owns()) {
        this.clear();
        publish(null);
      }
    }
  }

  tap(view: SlotSnapshot | null, action: HomeAction): boolean {
    if (view === null || view !== this.display || !this.active() || !this.rules.allowed(action)) {
      return false;
    }
    const c = view.content;
    const now = this.clock();
    if (now >= c.until || (action !== c.more && !c.items.some((item: SlotItem): boolean =>
      item.action === action && item.until > now))) {
      return false;
    }
    this.open(action);
    return true;
  }

  canOpenProduct(view: SlotSnapshot | null, data: Record<string, Object>): boolean {
    return view !== null && this.display === view && this.active() && view.content.until > this.clock()
      && view.content.products.includes(data);
  }
}
