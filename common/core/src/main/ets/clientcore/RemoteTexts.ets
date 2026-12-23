import { DefaultTexts } from 'generated';
import { LocalDataCleaner } from '../config/LocalDataCleaner';
import { ApiClient, ApiRequest, ApiResult } from '../network/ApiClient';
import { ConfigResolver, JsonRecord } from './ConfigResolver';

class PublishedTexts {
  readonly version: string;
  readonly items: Map<string, string>;

  constructor(version: string, items: Map<string, string>) {
    this.version = version;
    this.items = items;
  }
}

/** BR-TEXT-12。字典和 config.texts 都是纯文本，不把额外的变量或标签交给没有相应渲染能力的页面。 */
export class RemoteTexts implements LocalDataCleaner {
  readonly name: string = 'client_dictionary';
  private readonly read: () => string | null;
  private readonly write: (raw: string | null) => void;
  private readonly current: () => ApiClient | null;
  private readonly environment: () => string | null;
  private readonly publish: (values: Map<string, string>) => void;
  private env: string | null = null;
  private requested: string = '';
  private loaded: boolean = false;
  private saved: PublishedTexts | null = null;
  private config: JsonRecord | null = null;
  private generation: number = 0;
  private stop: (() => void) | null = null;
  private synced: boolean = false;

  constructor(read: () => string | null, write: (raw: string | null) => void, current: () => ApiClient | null,
    environment: () => string | null, publish: (values: Map<string, string>) => void) {
    this.read = read;
    this.write = write;
    this.current = current;
    this.environment = environment;
    this.publish = publish;
  }

  reset(): void {
    this.invalidate();
    this.env = null;
    this.loaded = false;
    this.config = null;
    this.saved = null;
    this.requested = '';
    this.publish(new Map<string, string>());
  }

  async clean(): Promise<void> {
    this.reset();
    this.write(null);
  }

  private invalidate(): void {
    this.generation++;
    this.synced = false;
    const cancel = this.stop;
    this.stop = null;
    if (cancel !== null) {
      cancel();
    }
  }

  private static segment(value: string): boolean {
    return value !== '__proto__' && value !== 'constructor' && value !== 'prototype' && value !== 'admin_dict';
  }

  private static add(out: Map<string, string>, key: string, input: Object | undefined): void {
    if (typeof input !== 'string' || key.length > 256 || !/^[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)*$/.test(key) ||
      !key.split('.').every((part: string): boolean => RemoteTexts.segment(part))) {
      return;
    }
    const text = input as string;
    if (text.trim().length === 0 || text.length > 8192 || /[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/.test(text)
      || /<\/?[a-zA-Z!]|[{}]/.test(text.replace(/\{[a-zA-Z0-9_]+\}/g, ''))) {
      return;
    }
    const builtin = DefaultTexts.bundled(key) ?? '';
    // 远程不能增删占位种类。多处页面依赖包内模板的既定变量，特别是金额、账号、时限和读屏标签。
    const matches: string[] = text.match(/\{[a-zA-Z0-9_]+\}/g) ?? [];
    const expected: string[] = builtin.match(/\{[a-zA-Z0-9_]+\}/g) ?? [];
    if (matches.some((part: string): boolean => !expected.includes(part)) ||
      expected.some((part: string): boolean => !matches.includes(part))) {
      return;
    }
    out.set(key, text);
  }

  private static decode(record: JsonRecord | null): PublishedTexts | null {
    const version = record?.['version'];
    const dict = ConfigResolver.objectOf(record?.['items']);
    if (typeof version !== 'string' || version.length < 1 || version.length > 32 || dict === null) {
      return null;
    }
    const out = new Map<string, string>();
    for (const group of Object.keys(dict)) {
      const entries = ConfigResolver.objectOf(dict[group]);
      if (entries === null || group.includes('.')) {
        return null;
      }
      for (const code of Object.keys(entries)) {
        const key = code.length === 0 ? group : group + '.' + code;
        RemoteTexts.add(out, key, entries[code]);
      }
    }
    return new PublishedTexts(version as string, out);
  }

  private cached(env: string): PublishedTexts | null {
    try {
      const file = ConfigResolver.parseObject(this.read());
      if (file !== null && file['environment'] === env) {
        return RemoteTexts.decode(ConfigResolver.objectOf(file['dictionary']));
      }
    } catch (error) {
      // 缓存读不出时仍可拉新版本。
    }
    return null;
  }

  private render(): void {
    const out = new Map<string, string>();
    const saved = this.saved;
    if (saved !== null && (this.synced || this.requested === '' || saved.version === this.requested)) {
      saved.items.forEach((value: string, key: string): void => {
        out.set(key, value);
      });
    }
    const configured = this.config;
    if (configured !== null) {
      for (const key of Object.keys(configured)) {
        RemoteTexts.add(out, key, configured[key]);
      }
    }
    this.publish(out);
  }

  async sync(version: string, overrides: string | null, allowed: boolean): Promise<void> {
    const env = this.environment();
    if (env !== this.env || env === null) {
      this.reset();
      if (env === null) {
        return;
      }
      this.env = env;
    }
    if (this.requested !== version || !allowed) {
      this.invalidate();
      this.requested = version;
    }
    this.config = ConfigResolver.parseObject(overrides);
    if (!this.loaded) {
      this.loaded = true;
      this.saved = this.cached(env);
    }
    this.render();
    if (!allowed || this.stop !== null || this.synced) {
      return;
    }
    const api = this.current();
    if (api === null) {
      return;
    }
    const serial = ++this.generation;
    const owns = (): boolean => this.generation === serial && env === this.environment() && api === this.current();
    this.stop = (): void => {
      api.cancelOwned(owns);
    };
    try {
      const query = this.saved === null ? '' : 'version=' + encodeURIComponent(this.saved.version);
      const request = new ApiRequest('getDict', {}, query);
      request.owner = owns;
      const result: ApiResult = await api.request(request);
      if (!owns() || !result.ok) {
        return;
      }
      const parsed = RemoteTexts.decode(result.data);
      if (parsed === null) {
        return;
      }
      this.saved = parsed;
      this.synced = true;
      this.render();
      const file: JsonRecord = {};
      file['environment'] = env;
      file['dictionary'] = result.data;
      if (owns()) {
        this.write(JSON.stringify(file));
      }
    } catch (error) {
      // 网络失败沿用匹配版本的缓存，下次前台重试；保存失败不回滚当前有效文案。
    } finally {
      if (this.generation === serial) {
        this.stop = null;
      }
    }
  }
}
