import { ApiClient, ApiRequest, ApiResult } from '../network/ApiClient';
import { RequestSigner } from '../network/RequestSigner';
import { ErrorActionMapper } from '../network/ErrorActionMapper';
import { shanghaiIso } from '../me/MePresentation';
import { AgreementText } from '../wallet/LaborRemote';
import { LegalPage } from './LegalBundle';

export type RenewalPrompt = (title: string, text: string, valid: () => boolean) => Promise<boolean>;

class Revision {
  readonly id: string;
  readonly article: number;
  readonly version: number;
  readonly digest: string;

  constructor(id: string, article: number, version: number, digest: string) {
    this.id = id;
    this.article = article;
    this.version = version;
    this.digest = digest;
  }

  matches(other: Revision | null): boolean {
    return other !== null && this.id === other.id && this.article === other.article &&
      this.version === other.version && this.digest === other.digest;
  }
}

/** 登录后 10004（privacy / agreement）。读取、展示、二次核对和确认只归原用户，页面改变后不得继续。 */
export class ConsentRenewal {
  private key: string = '';
  private flight: Promise<boolean> | null = null;
  private blocked: string = '';
  private until: number = 0;
  private readonly hash: (body: string) => string;
  private readonly clock: () => number;

  constructor(hash: (body: string) => string = (body: string): string => new RequestSigner().bodyHash(body),
    clock: () => number = (): number => Date.now()) {
    this.hash = hash;
    this.clock = clock;
  }

  async request(client: ApiClient, kind: string, valid: () => boolean, prompt: RenewalPrompt): Promise<boolean> {
    const generation: number = client.sessionGenerationId();
    const owner = (): boolean => valid() && client.sessionGenerationId() === generation && !!client.sessionAccount();
    const key: string = String(generation) + '|' + kind;
    if ((kind !== 'privacy' && kind !== 'agreement') || !owner() ||
      (this.blocked === key && this.clock() < this.until)) {
      return false;
    }
    if (this.flight !== null) {
      return this.key === key && await this.flight && owner();
    }
    this.key = key;
    const task = this.run(client, kind, key, owner, prompt);
    this.flight = task;
    try {
      return await task && owner();
    } finally {
      if (this.flight === task) {
        this.flight = null;
        this.key = '';
      }
    }
  }

  private async call(client: ApiClient, req: ApiRequest, owner: () => boolean, key: string): Promise<ApiResult | null> {
    if (!owner()) {
      return null;
    }
    req.owner = owner;
    req.navigationPermit = owner;
    req.sendAllowed = owner;
    const result = await client.request(req);
    if (!owner()) {
      return null;
    }
    if (result.code === 42901) {
      const headers: Record<string, string> = {};
      headers['Retry-After'] = result.retryAfter ?? '';
      this.blocked = key;
      this.until = this.clock() + ErrorActionMapper.retryAfterMillis(headers);
    }
    return result.ok ? result : null;
  }

  private async current(client: ApiClient, kind: string, key: string, owner: () => boolean): Promise<Revision | null> {
    const params: Record<string, string> = {};
    params['type'] = kind;
    const result = await this.call(client, new ApiRequest('getAgreementVersion', params), owner, key);
    if (!result || result.data['type'] !== kind) {
      return null;
    }
    const id = result.data['article_id'];
    const version = result.data['version'];
    const min = result.data['min_version'];
    const article = result.data['article_version'];
    const digest = result.data['text_sha256'];
    if (typeof id !== 'string' || !/^[A-Za-z0-9_-]{1,64}$/.test(id) || !LegalPage.validVersion(version) ||
      !LegalPage.validVersion(article) || !LegalPage.validVersion(min) || (min as number) > (version as number) ||
      typeof digest !== 'string' || !/^[a-f0-9]{64}$/.test(digest)) {
      return null;
    }
    return new Revision(id, article as number, version as number, digest);
  }

  private async run(client: ApiClient, kind: string, key: string, owner: () => boolean,
    prompt: RenewalPrompt): Promise<boolean> {
    try {
      const revision = await this.current(client, kind, key, owner);
      if (!revision) {
        return false;
      }
      const path: Record<string, string> = {};
      path['article_id'] = revision.id;
      const record = await this.call(client, new ApiRequest('getArticle', path, 'version=' + revision.article), owner, key);
      if (!record || record.data['article_id'] !== revision.id || record.data['category'] !== 'agreement' ||
        record.data['version'] !== revision.article) {
        return false;
      }
      const title = record.data['title'];
      const body = record.data['body'];
      if (typeof title !== 'string' || !title.trim() || title.length > 400 || typeof body !== 'string' ||
        body.length > 200000 || this.hash(body) !== revision.digest) {
        return false;
      }
      const text = AgreementText.render(body);
      if (!text || !owner() || !await prompt(title + ' · v' + revision.version, text, owner) || !owner()) {
        return false;
      }
      const tap = this.clock();
      if (!revision.matches(await this.current(client, kind, key, owner))) {
        return false;
      }
      const fields: Record<string, Object> = {};
      fields['type'] = kind;
      fields['version'] = revision.version;
      fields['accepted'] = true;
      fields['channel'] = 'privacy_center';
      fields['client_at'] = shanghaiIso(tap);
      const req = new ApiRequest('recordConsent', {}, '', JSON.stringify(fields));
      req.requiresSession = true;
      return await this.call(client, req, owner, key) !== null;
    } catch (_) {
      return false;
    }
  }
}
