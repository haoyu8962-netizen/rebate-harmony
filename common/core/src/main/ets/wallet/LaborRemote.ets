// HM-08 仅原生签署。先核对劳务状态、协议版本与文章原文，再把可完整呈现的正文交给页面。
import { ApiRequest, ApiResult } from '../network/ApiClient';
import { LocalRejectReason } from '../network/NetworkPolicy';
import { RequestSigner } from '../network/RequestSigner';
import { WalletJson, WalletRecord } from './WalletJson';
import { LaborAgreementPort, WalletApiPort } from './WalletSession';

/** TipTap 正文只渲染为纯文本。链接原址显示但不执行，不能完整展现的节点（含图片）不允许转成可签协议。 */
export class AgreementText {
  static render(raw: string): string | null {
    if (raw.length === 0 || raw.length > 200000) {
      return null;
    }
    try {
      const root = WalletJson.objectOf(JSON.parse(raw) as Object);
      if (root === null || root['type'] !== 'doc') {
        return null;
      }
      const text = AgreementText.node(root, 0);
      return text === null || text.trim().length === 0 ? null : text.trim();
    } catch (e) {
      return null;
    }
  }

  private static leaf(node: WalletRecord): string | null {
    const text = WalletJson.text(node, 'text');
    if (!text || /[\u0000-\u0008\u000b\u000c\u000e-\u001f]/.test(text)) {
      return null;
    }
    if (node['marks'] === undefined) {
      return text;
    }
    if (!Array.isArray(node['marks'])) {
      return null;
    }
    let out: string = text;
    for (const raw of node['marks'] as Object[]) {
      const mark = WalletJson.objectOf(raw);
      if (!mark || (mark['type'] !== 'bold' && mark['type'] !== 'italic' && mark['type'] !== 'link')) {
        return null;
      }
      if (mark['type'] === 'link') {
        const attrs = WalletJson.objectOf(mark['attrs']);
        const href = attrs === null ? null : WalletJson.text(attrs, 'href');
        if (!href || href.trim().length === 0) {
          return null;
        }
        out += ' (' + href + ')';
      }
    }
    return out;
  }

  private static node(node: WalletRecord, depth: number): string | null {
    const type = WalletJson.text(node, 'type');
    if (!type || depth > 20 || (type === 'doc' && depth > 0)) {
      return null;
    }
    if (type === 'text' || type === 'hardBreak' || type === 'horizontalRule') {
      if (node['content'] !== undefined) {
        return null;
      }
      return type === 'text' ? AgreementText.leaf(node) : (type === 'hardBreak' ? '\n' : '\n——\n');
    }
    if (['doc', 'heading', 'paragraph', 'listItem', 'orderedList', 'bulletList', 'blockquote'].indexOf(type) < 0
      || node['text'] !== undefined) {
      return null;
    }
    if (node['content'] === undefined) {
      return type === 'paragraph' ? '\n' : null;
    }
    if (!Array.isArray(node['content'])) {
      return null;
    }
    const attrs = WalletJson.objectOf(node['attrs']);
    let index: number = 1;
    if (type === 'orderedList' && attrs !== null && attrs['start'] !== undefined) {
      const start = attrs['start'];
      if (typeof start !== 'number' || !Number.isSafeInteger(start) || start < 1) {
        return null;
      }
      index = start;
    }
    const pieces: string[] = [];
    for (const raw of node['content'] as Object[]) {
      const child = WalletJson.objectOf(raw);
      if (!child || ((type === 'bulletList' || type === 'orderedList') && child['type'] !== 'listItem')) {
        return null;
      }
      const piece = AgreementText.node(child, depth + 1);
      if (piece === null || !Number.isSafeInteger(index)) {
        return null;
      }
      const prefix = type === 'bulletList' ? '• ' : (type === 'orderedList' ? String(index++) + '. ' : '');
      pieces.push(prefix + piece);
    }
    return pieces.join('') + (type === 'paragraph' || type === 'heading' || type === 'blockquote' ? '\n' : '');
  }
}

export class LaborRemote implements LaborAgreementPort {
  private readonly api: WalletApiPort;
  private readonly owner: () => boolean;
  private readonly readAllowed: () => boolean;
  private readonly writeAllowed: () => boolean;
  private readonly hash: (body: string) => string;
  private revision: number = 0;
  private confirmedVersion: number = 0;
  private confirmedHash: string = '';
  private retryKey: string | null = null;
  private signing: boolean = false;

  constructor(api: WalletApiPort, owner: () => boolean, readAllowed: () => boolean, writeAllowed: () => boolean,
    hash: (body: string) => string = (body: string): string => new RequestSigner().bodyHash(body)) {
    this.api = api;
    this.owner = owner;
    this.readAllowed = readAllowed;
    this.writeAllowed = writeAllowed;
    this.hash = hash;
  }

  private static bad(): ApiResult {
    return ApiResult.rejected(LocalRejectReason.BAD_REQUEST);
  }

  private async call(req: ApiRequest, seq: number, allowed: () => boolean): Promise<ApiResult> {
    const current = (): boolean => seq === this.revision && this.owner();
    try {
      if (current() && allowed()) {
        req.owner = current;
        req.sendAllowed = allowed;
        const result = await this.api.request(req);
        if (current()) {
          return result;
        }
      }
    } catch (e) {
      // 本地拒绝，页面不承认签署成功。
    }
    return ApiResult.rejected(LocalRejectReason.CANCELLED);
  }

  private clear(): void {
    this.confirmedVersion = 0;
    this.confirmedHash = '';
    this.retryKey = null;
  }

  async getLaborAgreement(): Promise<ApiResult> {
    if (this.signing) {
      return ApiResult.rejected(LocalRejectReason.CANCELLED);
    }
    this.clear();
    const seq = ++this.revision;
    const state = await this.call(new ApiRequest('getLaborAgreement'), seq, this.readAllowed);
    if (!state.ok) {
      return state;
    }
    const version = state.data['version'];
    const digest = state.data['text_sha256'];
    const needSign = state.data['need_sign'];
    const signed = state.data['signed_version'];
    if (typeof version !== 'number' || !Number.isSafeInteger(version) || version < 1 || version > 2147483647
      || typeof needSign !== 'boolean' || typeof digest !== 'string' || !/^[0-9a-f]{64}$/.test(digest)
      || (!needSign && (typeof signed !== 'number' || !Number.isSafeInteger(signed) || signed < 1 || signed > version))) {
      return LaborRemote.bad();
    }
    const type: Record<string, string> = {};
    type['type'] = 'labor_agreement';
    const meta = await this.call(new ApiRequest('getAgreementVersion', type, 'version=' + version), seq, this.readAllowed);
    if (!meta.ok) {
      return meta;
    }
    const id = meta.data['article_id'];
    const revision = meta.data['article_version'];
    if (meta.data['type'] !== type['type'] || meta.data['version'] !== version || meta.data['text_sha256'] !== digest
      || typeof id !== 'string' || !/^[A-Za-z0-9_-]{1,64}$/.test(id)
      || typeof revision !== 'number' || !Number.isSafeInteger(revision) || revision < 1) {
      return LaborRemote.bad();
    }
    const article: Record<string, string> = {};
    article['article_id'] = id;
    const doc = await this.call(new ApiRequest('getArticle', article, 'version=' + revision), seq, this.readAllowed);
    if (!doc.ok) {
      return doc;
    }
    const body = doc.data['body'];
    if (doc.data['article_id'] !== id || doc.data['category'] !== 'agreement' || doc.data['version'] !== revision
      || typeof body !== 'string' || body.length > 200000) {
      return LaborRemote.bad();
    }
    try {
      if (this.hash(body) !== digest) {
        return LaborRemote.bad();
      }
    } catch (e) {
      return LaborRemote.bad();
    }
    const text = AgreementText.render(body);
    if (!text || seq !== this.revision || !this.owner()) {
      return LaborRemote.bad();
    }
    if (needSign) {
      this.confirmedVersion = version;
      this.confirmedHash = digest;
    }
    const view: Record<string, Object> = {};
    view['version'] = String(version);
    view['text_sha256'] = digest;
    view['text'] = text;
    view['need_sign'] = needSign;
    if (typeof signed === 'number' && Number.isSafeInteger(signed) && signed > 0 && signed <= version) {
      view['signed_version'] = String(signed);
    }
    return new ApiResult(state.outcome, state.code, state.msg, view, state.traceId, state.httpStatus,
      state.failure, state.localRejectReason, state.effect, state.idempotencyKey);
  }

  async signLaborAgreement(version: string, textSha256: string): Promise<ApiResult> {
    if (this.signing || this.confirmedVersion < 1 || version !== String(this.confirmedVersion)
      || textSha256 !== this.confirmedHash || !this.owner()) {
      return LaborRemote.bad();
    }
    const fields: Record<string, Object> = {};
    fields['version'] = this.confirmedVersion;
    fields['text_sha256'] = this.confirmedHash;
    fields['agreed'] = true;
    const request = new ApiRequest('signLaborAgreement', {}, '', JSON.stringify(fields));
    request.idempotencyKey = this.retryKey;
    this.signing = true;
    try {
      const result = await this.call(request, this.revision, this.writeAllowed);
      if (result.ok || result.code === 10004) {
        this.clear();
      } else if (result.code < 0 || result.httpStatus >= 500) {
        this.retryKey = result.idempotencyKey ?? this.retryKey;
      } else {
        this.retryKey = null;
      }
      return result;
    } finally {
      this.signing = false;
    }
  }
}
