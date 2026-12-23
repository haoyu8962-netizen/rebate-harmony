import { RequestSigner } from '../network/RequestSigner';
import { LegalVersions } from '../login/LoginFlow';
import { BridgeJson, BridgeSchema } from '../bridge/BridgeSchema';

export class LegalPage {
  readonly kind: string;
  readonly version: number;
  readonly title: string;
  readonly text: string;

  constructor(kind: string, version: number, title: string, text: string) {
    this.kind = kind;
    this.version = version;
    this.title = title;
    this.text = text;
  }

  static validVersion(value: Object | null | undefined): boolean {
    return typeof value === 'number' && Number.isInteger(value) && value > 0 && value <= 2147483647;
  }
}

/** BR-ID-11。导出时校验文章原文摘要，读取时校验同一安装包里的静态页，四份只要有一份损坏就不用该包。 */
export class LegalBundle {
  private static readonly TYPES: string[] = ['privacy', 'agreement', 'sdk_list', 'collect_list'];
  static readonly MAX_BYTES: number = 4 * 1024 * 1024;
  private readonly pages: Map<string, LegalPage> = new Map<string, LegalPage>();

  static parse(raw: string, env: string, hash: (html: string) => string =
    (html: string): string => new RequestSigner().bodyHash(html)): LegalBundle | null {
    if (raw.length === 0 || raw.length > LegalBundle.MAX_BYTES || (env !== 'prod' && env !== 'staging')) {
      return null;
    }
    try {
      const root: BridgeJson | null = BridgeSchema.objectOf(JSON.parse(raw) as Object);
      if (!root || root['schema'] !== 1 || root['env'] !== env || !Array.isArray(root['pages'])) {
        return null;
      }
      const pages = root['pages'] as Object[];
      if (pages.length !== LegalBundle.TYPES.length) {
        return null;
      }
      const bundle = new LegalBundle();
      for (const rawPage of pages) {
        const page = LegalBundle.check(BridgeSchema.objectOf(rawPage), hash);
        if (page === null || bundle.pages.has(page.kind)) {
          return null;
        }
        bundle.pages.set(page.kind, page);
      }
      return bundle;
    } catch (_) {
      return null;
    }
  }

  private static check(item: BridgeJson | null, hash: (html: string) => string): LegalPage | null {
    if (!item) {
      return null;
    }
    const kind = item['type'];
    const version = item['version'];
    const min = item['min_version'];
    const id = item['article_id'];
    const title = item['title'];
    const html = item['html'];
    const sourceDigest = item['text_sha256'];
    const digest = item['html_sha256'];
    if (typeof kind !== 'string' || LegalBundle.TYPES.indexOf(kind) < 0 ||
      !LegalPage.validVersion(version) || !LegalPage.validVersion(min) || (min as number) > (version as number) ||
      ((kind === 'sdk_list' || kind === 'collect_list') && min !== version) ||
      typeof id !== 'string' || !/^[a-zA-Z0-9_-]{1,64}$/.test(id) || !LegalPage.validVersion(item['article_version']) ||
      typeof title !== 'string' || title.trim().length === 0 || title.length > 400 ||
      typeof sourceDigest !== 'string' || !/^[a-f0-9]{64}$/.test(sourceDigest) ||
      typeof digest !== 'string' || !/^[a-f0-9]{64}$/.test(digest) ||
      typeof html !== 'string' || !html.startsWith('<!doctype html>') || !html.endsWith('</main></body></html>') ||
      !html.includes("default-src 'none'") || /<(script|iframe|img|object|embed|a|link|form|base|svg)\b/i.test(html) ||
      hash(html) !== digest) {
      return null;
    }
    const body = LegalBundle.extract(html);
    return body === null ? null : new LegalPage(kind, version as number, title, body);
  }

  /** 构建工具只产出一个不含子标签的 main。严格按 html.escape 的五种实体解一次，保留原文中的实体与换行。 */
  private static extract(html: string): string | null {
    const begin = html.indexOf('<main>');
    const end = html.indexOf('</main>');
    if (begin < 0 || begin !== html.lastIndexOf('<main>') || end !== html.length - '</main></body></html>'.length) {
      return null;
    }
    const escaped = html.substring(begin + '<main>'.length, end);
    if (escaped.trim().length === 0 || /[<>]|&(?!(amp|lt|gt|quot|#x27);)/.test(escaped)) {
      return null;
    }
    return escaped.replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"')
      .replace(/&#x27;/g, "'").replace(/&amp;/g, '&');
  }

  get(kind: string): LegalPage | null {
    return this.pages.get(kind) ?? null;
  }

  /** 只认服务端 current / LKG 的合法整数，不把示例配置中的版本当作已发布版本。 */
  static deployed(kind: string, legal: string | null): number | null {
    if (legal !== null) {
      try {
        const data = BridgeSchema.objectOf(JSON.parse(legal) as Object);
        const item = data === null ? null : BridgeSchema.objectOf(data[kind]);
        if (item !== null && LegalPage.validVersion(item['version'])) {
          return item['version'] as number;
        }
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  static versions(bundle: LegalBundle | null, legal: string | null, fallback: LegalVersions): LegalVersions {
    const privacy: number = Math.max(bundle?.get('privacy')?.version ?? 0, LegalBundle.deployed('privacy', legal) ?? 0);
    const agreement: number = Math.max(bundle?.get('agreement')?.version ?? 0, LegalBundle.deployed('agreement', legal) ?? 0);
    return new LegalVersions(privacy || fallback.privacy, agreement || fallback.agreement);
  }

  /** 指定版本必须逐字匹配；未指定版本时，首启、二次说明与基本模式优先读本地。 */
  select(params: Record<string, Object>, offlineFirst: boolean, legal: string | null): LegalPage | null {
    const kind = params['type'] ?? 'agreement';
    if (typeof kind !== 'string' || Object.keys(params).some((key: string): boolean => key !== 'type' && key !== 'version')) {
      return null;
    }
    const page = this.get(kind);
    if (page === null) {
      return null;
    }
    if (params['version'] !== undefined) {
      return params['version'] === page.version ? page : null;
    }
    const live = LegalBundle.deployed(kind, legal);
    return offlineFirst && (live === null || live <= page.version) ? page : null;
  }
}
