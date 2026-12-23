import { CodePoints } from 'core';
import { ApiOutcome, ApiRequest, ApiResult, SearchApiPort } from 'core';

/** B4-07 / HM-16 只取热词和输入框占位词。每次搜索页可见期间单独持有，不缓存响应，不处理 keyword_routes。 */
export class SearchHotWords {
  private static readonly LIMIT: number = 10;
  private static readonly WORD_MAX: number = 20;
  private readonly port: SearchApiPort;
  private readonly eligible: () => boolean;
  private readonly isKeyword: (word: string) => boolean;
  private owner: (() => boolean) | null = null;
  private words: string[] = [];

  constructor(port: SearchApiPort, eligible: () => boolean, isKeyword: (word: string) => boolean) {
    this.port = port;
    this.eligible = eligible;
    this.isKeyword = isKeyword;
  }

  static parse(data: Record<string, Object>, isKeyword: (word: string) => boolean): string[] {
    const raw: Object | undefined = data['hot_words'];
    const words: string[] = [];
    if (!Array.isArray(raw)) {
      return words;
    }
    const items: Object[] = raw as Object[];
    for (const item of items.slice(0, SearchHotWords.LIMIT)) {
      if (item === null || typeof item !== 'object' || Array.isArray(item)) {
        continue;
      }
      const value: Object | undefined = (item as Record<string, Object>)['text'];
      if (typeof value !== 'string' || CodePoints.split(value as string).length > SearchHotWords.WORD_MAX) {
        continue;
      }
      const word: string = (value as string).trim();
      if (word.length > 0 && words.indexOf(word) < 0 && !/[\u0000-\u001f\u007f]|[a-z][a-z0-9+.-]*:\/\//i.test(word)
        && isKeyword(word)) {
        words.push(word);
      }
    }
    return words;
  }

  /** 默认词只是输入提示，不写入输入框、历史或搜索请求。 */
  static placeholder(data: Record<string, Object>, isKeyword: (word: string) => boolean): string {
    const value: Object | undefined = data['default_word'];
    if (typeof value !== 'string' || CodePoints.split(value as string).length > SearchHotWords.WORD_MAX
      || /[\u0000-\u001f\u007f]|[a-z][a-z0-9+.-]*:\/\//i.test(value as string)) {
      return '';
    }
    const word: string = (value as string).trim();
    return word.length > 0 && isKeyword(word) ? word : '';
  }

  async load(publish: (words: string[], placeholder: string) => void): Promise<void> {
    this.cancel();
    const owner: () => boolean = (): boolean => this.owner === owner && this.eligible();
    this.owner = owner;
    try {
      if (!owner()) {
        return;
      }
      const request: ApiRequest = new ApiRequest('getSearchHotWords');
      request.owner = owner;
      request.singleShot = true;
      request.autoRetry = false;
      const result: ApiResult = await this.port.request(request);
      if (owner() && result.outcome === ApiOutcome.SUCCESS && result.code === 0) {
        this.words = SearchHotWords.parse(result.data, this.isKeyword);
        publish(this.words.slice(), SearchHotWords.placeholder(result.data, this.isKeyword));
      }
    } catch (e) {
      // 可选模块：失败不覆盖原有输入、历史和错误提示。
    }
  }

  canSelect(word: string): boolean {
    return this.owner !== null && this.owner() && this.words.indexOf(word) >= 0 && this.isKeyword(word);
  }

  cancel(): void {
    const old: (() => boolean) | null = this.owner;
    this.owner = null;
    this.words = [];
    if (old !== null) {
      this.port.cancelOwned(old);
    }
  }
}
