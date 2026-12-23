// HM-16 只解码 me.more_services 和 search.search_top。数据与自然结果分开，不把服务器输入当作表达式。
import { RouteEntry, RouteSpec } from 'generated';
import { RouteTargetAllowlist } from '../router/GuardState';
import { RouteParamValidator, RouteTargetCheck } from '../router/RouteParamValidator';
import { AppVersion, RouteTable } from '../router/RoutePolicy';
import { RouteSource } from '../router/RouteRequest';
import { HomeAction, HomeIconBadge, HomeJsonObject, HomeJsonValue, HomeReason } from './HomeModels';
import { HomeJson, HomeJsonRead, HomeSectionFilter } from './HomeJson';

export class SlotItem {
  readonly title: string;
  readonly picture: string;
  readonly action: HomeAction;
  readonly until: number;
  badge: HomeIconBadge | null = null;
  digest: string = '';
  verifiedImage: string = '';
  label: string = '';

  constructor(title: string, picture: string, action: HomeAction, until: number) {
    this.title = title;
    this.picture = picture;
    this.action = action;
    this.until = until;
  }

  liveBadge(now: number): HomeIconBadge | null {
    return this.badge !== null && this.badge.liveAt(now) ? this.badge : null;
  }
}

export class SlotContent {
  readonly page: string;
  readonly type: string;
  readonly until: number;
  readonly items: SlotItem[] = [];
  title: string = '';
  label: string = '';
  more: HomeAction | null = null;
  moreLimit: number = 0;
  products: Record<string, Object>[] = [];
  heightRatio: number = 0.25;
  autoplay: number = 0;

  constructor(page: string, type: string, until: number) {
    this.page = page;
    this.type = type;
    this.until = until;
  }

  /** 不留未到开始时间的内容；到期重算并返回下一次需要刷新的时刻。 */
  removeExpired(now: number): number {
    if (now >= this.until) {
      this.items.splice(0, this.items.length);
      this.products = [];
      this.more = null;
      return 0;
    }
    let next = this.until;
    for (let i = this.items.length - 1; i >= 0; i--) {
      const item = this.items[i];
      if (now >= item.until) {
        this.items.splice(i, 1);
        continue;
      }
      item.badge = item.liveBadge(now);
      next = Math.min(next, item.until, item.badge?.expireMs ?? Number.MAX_SAFE_INTEGER);
    }
    return next;
  }

  get empty(): boolean {
    return this.items.length === 0 && this.products.length === 0;
  }
}

export class SlotRules {
  // 上游 home-schema.json 的 $defs/core_route，业务规则 BR-TEXT-28。
  private static readonly FIXED: string[] = ['OrderList', 'OrderDetail', 'FindOrder', 'Wallet', 'Earnings', 'Ledger',
    'Withdraw', 'WithdrawRecords', 'PayoutAccount', 'RealName', 'Reverify', 'ShareHub', 'InviteShare', 'Settings',
    'PrivacyCenter', 'DeleteAccount', 'DataCopy', 'AuthManage', 'Agreement', 'LaborAgreement'];
  readonly version: string;
  private readonly origins: () => RouteTargetAllowlist;
  private readonly lookup: (name: string) => RouteSpec | undefined;
  report: (page: string, kind: string, reason: string, schema: number, version: number) => void =
    (_page: string, _kind: string, _reason: string, _schema: number, _version: number): void => {};

  constructor(version: string, origins: () => RouteTargetAllowlist,
    lookup: (name: string) => RouteSpec | undefined = (name: string): RouteSpec | undefined => RouteTable.spec(name)) {
    this.version = version;
    this.origins = origins;
    this.lookup = lookup;
  }

  allowed(action: HomeAction): boolean {
    const name = action.route;
    if (name === 'ExternalPage' || SlotRules.FIXED.includes(name)) {
      return false;
    }
    const spec = this.lookup(name);
    return spec !== undefined && !spec.debugOnly && spec.entries.includes(RouteEntry.IN_APP)
      && spec.sinceHarmony !== null && AppVersion.isAtLeast(this.version, spec.sinceHarmony)
      && RouteParamValidator.isValid(action.params, spec)
      && RouteTargetCheck.isAllowed(name, action.params, this.origins(), RouteSource.IN_APP);
  }

  private target(raw: HomeJsonValue | undefined): HomeAction | null {
    const obj = HomeJsonRead.objectOf(raw);
    if (obj === null || Object.keys(obj).some((key: string): boolean => !['route', 'params'].includes(key))) {
      return null;
    }
    const params = HomeJsonRead.objectOf(obj['params']);
    if (params !== null && Object.keys(params).some((key: string): boolean => params[key] === null)) {
      return null;
    }
    const action = HomeJson.action(obj);
    return action !== null && this.allowed(action) ? action : null;
  }

  private static display(value: HomeJsonValue | undefined, max: number): string {
    const text = HomeJsonRead.stringOf(value) ?? '';
    return HomeJsonRead.codePoints(text) <= max && !/[\u0000-\u001F\u007F]/.test(text) ? text.trim() : '';
  }

  private static expiry(record: HomeJsonObject, now: number, ceiling: number): number {
    if (record['start_at'] !== undefined) {
      const start = HomeJsonRead.contractInstant(record['start_at']);
      if (start === null || start > now) {
        return 0;
      }
    }
    const end = record['end_at'] === undefined ? ceiling : HomeJsonRead.contractInstant(record['end_at']);
    return end !== null && now < end ? Math.min(end, ceiling) : 0;
  }

  private static service(row: HomeJsonObject, action: HomeAction, until: number, now: number): SlotItem | null {
    const title = SlotRules.display(row['title'], 6);
    const icon = HomeJsonRead.objectOf(row['icon']);
    if (!title || icon === null || Object.keys(icon).length !== 2 || row['image'] !== undefined) {
      return null;
    }
    const url = HomeJsonRead.httpsUrl(icon['url']);
    const digest = HomeJsonRead.stringOf(icon['sha256']) ?? '';
    if (url === null || url.length > 2048 || !/^[a-f0-9]{64}$/.test(digest)
      || !/^https:\/\/[^\s/?#]+\/([^\s?#]*\/)?[a-f0-9]{64}\.(png|svg)$/.test(url)
      || (!url.endsWith('/' + digest + '.png') && !url.endsWith('/' + digest + '.svg'))) {
      return null;
    }
    const item = new SlotItem(title, url, action, until);
    item.digest = digest;
    const badge = HomeJson.iconBadge(row['badge']);
    if (badge !== null && badge.liveAt(now) && badge.kind !== HomeIconBadge.NONE
      && (badge.text === null || (badge.text.trim().length > 0 && !/^[\d０-９]+$/.test(badge.text)))) {
      item.badge = badge;
    }
    return item;
  }

  private static banner(row: HomeJsonObject, action: HomeAction, until: number, label: string): SlotItem | null {
    const url = HomeJsonRead.httpsUrl(row['image']);
    if (url === null || row['badge'] !== undefined) {
      return null;
    }
    const item = new SlotItem(SlotRules.display(row['alt'], 100) || SlotRules.display(row['title'], 100),
      url, action, until);
    item.label = SlotRules.display(row['ad_label'], 24) || label;
    return item;
  }

  decode(page: string, data: Record<string, Object>, now: number): SlotContent | null {
    const version = HomeJsonRead.positiveInt(data['version']);
    const sections = HomeJsonRead.arrayOf(data['sections']);
    if (!['me', 'search'].includes(page) || data['page_key'] !== page || version === null
      || sections === null || sections.length !== 1) {
      return null;
    }
    const section = HomeJsonRead.objectOf(sections[0]);
    if (section === null || section['id'] !== (page === 'me' ? 'more_services' : 'search_top')) {
      return null;
    }
    const schema = HomeJsonRead.positiveInt(section['version']);
    const kind = HomeJsonRead.stringOf(section['type']) ?? '';
    const until = SlotRules.expiry(section, now, Number.MAX_SAFE_INTEGER);
    const source = HomeJsonRead.objectOf(section['data_source']);
    const props: HomeJsonObject = HomeJsonRead.objectOf(section['props']) ?? {};
    if (schema === null || source === null || until === 0 || !HomeSectionFilter.keep(section['min_app_version'],
      section['min_app_version'] === undefined, 'harmony', this.version)) {
      return null;
    }
    const content = new SlotContent(page, kind, until);
    content.label = SlotRules.display(section['ad_label'], 24);
    if (page === 'search' && kind === 'product_scroll') {
      const limit = HomeJsonRead.positiveInt(source['limit']);
      if (source['kind'] !== 'product_pool' || !SlotRules.display(source['pool_id'], 256) || limit === null) {
        return null;
      }
      content.moreLimit = limit;
      content.title = SlotRules.display(props['title'], 20);
      if (props['more_action'] !== undefined) {
        content.more = this.target(props['more_action']);
        if (content.more === null) {
          this.report(page, kind, HomeReason.BAD_ACTION, schema, version);
        }
      }
      return content;
    }
    const rows = HomeJsonRead.arrayOf(source['items']);
    if (kind !== (page === 'me' ? 'icon_grid' : 'banner') || source['kind'] !== 'static' || rows === null
      || (page === 'me' && (rows.length > 12 || (props['columns'] !== undefined && props['columns'] !== 4)))) {
      return null;
    }
    const height = props['height_ratio'];
    if (typeof height === 'number' && (height as number) > 0 && (height as number) <= 1) {
      content.heightRatio = height as number;
    }
    content.autoplay = HomeJsonRead.positiveInt(props['autoplay_ms']) ?? 0;
    let invalidTarget = false;
    for (const raw of rows) {
      const row = HomeJsonRead.objectOf(raw);
      if (row === null) {
        continue;
      }
      const live = SlotRules.expiry(row, now, until);
      if (live === 0) {
        continue;
      }
      const action = this.target(row['action']);
      if (action === null) {
        invalidTarget = true;
        continue;
      }
      const item = page === 'me' ? SlotRules.service(row, action, live, now)
        : SlotRules.banner(row, action, live, content.label);
      if (item !== null) {
        content.items.push(item);
      }
    }
    if (invalidTarget) {
      this.report(page, kind, HomeReason.BAD_ACTION, schema, version);
    }
    return content.empty ? null : content;
  }
}
