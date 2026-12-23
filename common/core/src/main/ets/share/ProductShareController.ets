import { ShareActivity } from './ShareActivity';
import { ApiOutcome, ApiRequest, ApiResult } from '../network/ApiClient';
import { ErrorActionMapper } from '../network/ErrorActionMapper';
import { TransportFailure } from '../network/HttpTransport';
import { SearchApiPort } from '../search/SearchController';
import {
  ShareCopyState, ShareHandoffPayload, ShareMaterials, ShareSelection, ShareToggle
} from './ShareModels';

/** 分享页的阶段。 */
export class SharePhase {
  static readonly LOADING: string = 'loading';
  static readonly CONTENT: string = 'content';
  static readonly ERROR: string = 'error';
}

/** 生成失败的种类：决定页面给哪些按钮、【重试】用不用新幂等键。 */
export class ShareErrorKind {
  /** 可重试（回包丢失、超时、断网、临时失败）：同页【重试】复用本次幂等键。 */
  static readonly RETRY: string = 'retry';
  /** 不用重试（下架、未成年、平台不支持、绑定受限等；服务端对 3xxxx 同键重放原结果）：只给【知道了】。 */
  static readonly FINAL: string = 'final';
  /** 30101 / 30111 要先完成平台授权：授权后重新请求用新幂等键（契约 createShare、BR-ID-10 细则）。 */
  static readonly AUTH: string = 'auth';
}

/** 生成分享的请求参数（契约 CreateShareRequest；source_link_id 只记来源，路由参数 link_id 原样给它）。 */
export class ShareRequestParams {
  readonly platform: string;
  readonly productKey: string;
  readonly itemRef: string | null;
  readonly sourceLinkId: string | null;

  constructor(platform: string, productKey: string, itemRef: string | null, sourceLinkId: string | null) {
    this.platform = platform;
    this.productKey = productKey;
    this.itemRef = itemRef;
    this.sourceLinkId = sourceLinkId;
  }

  body(): string {
    const body: Record<string, Object> = {};
    body['platform'] = this.platform;
    body['product_key'] = this.productKey;
    if (this.itemRef !== null && this.itemRef.length > 0) {
      body['item_ref'] = this.itemRef;
    }
    if (this.sourceLinkId !== null && this.sourceLinkId.length > 0) {
      body['source_link_id'] = this.sourceLinkId;
    }
    return JSON.stringify(body);
  }
}

/** 页面读的状态。 */
export class ShareSnapshot {
  phase: string = SharePhase.LOADING;
  materials: ShareMaterials | null = null;
  errorKind: string = '';
  errorCode: number = 0;
  errorReason: string | null = null;
  /** 错误正文的键；null 时页面用 share.generate_failed。 */
  errorTextKey: string | null = null;
  traceId: string = '';
}

/** 直接给【知道了】的业务码（重试拿到的是同一个结论）。 */
const FINAL_CODES: number[] = [10005, 30413, 30121, 30131, 30141, 30143, 30153, 10405];
const AUTH_CODES: number[] = [30101, 30111];

/**
 * 分享页控制器（每个页面实例一个，F2）：
 * - 进页即调 createShare；页面实例持有一个幂等键：本页【重试】（含回包丢失后）复用原键；30101 / 30111 授权后重新请求、换了账号用新键；
 *   退出后再进是新的控制器、新键（契约 createShare：新页面新键新 link，同键重试回原 link）。
 * - 只接受当前账号 + 当前页面实例 + 当前这次请求的回包：出栈、换账号、被更新的请求取代后迟到的回包一律丢弃。
 * - 生成在途时重复点击合并（不发第二个请求）。
 * - 选图、文案、预览都是本页状态；预览只看大图，不发任何请求、不交接（F4）。
 */
export class ProductShareController {
  activity: ShareActivity | null = null;
  readonly params: ShareRequestParams;
  private readonly api: SearchApiPort;
  private readonly newKey: () => string;
  private readonly identity: () => string;
  private readonly state: ShareSnapshot = new ShareSnapshot();
  private key: string = '';
  private keyIdentity: string = '';
  private seq: number = 0;
  private started: boolean = false;
  private left: boolean = false;
  private inFlight: boolean = false;
  private owners: (() => boolean)[] = [];
  /** 本页实际交给网络层的每次请求所用的幂等键（按发出先后；诊断与单测用）。 */
  readonly sentKeys: string[] = [];
  selection: ShareSelection = new ShareSelection(0);
  /** 这张图是否已加载好（页面按取图器给）：没加载好的不能选（BR-TEXT-14 分享编辑·选图区）。 */
  imageReady: (index: number) => boolean = (_i: number): boolean => true;
  copy: ShareCopyState | null = null;
  /** 大图预览（F4）：打开与否、当前第几张（素材下标）。 */
  previewOpen: boolean = false;
  previewIndex: number = 0;
  /** 文案编辑中（正文输入框）与输入框里的草稿。 */
  editing: boolean = false;
  draft: string = '';
  onChange: () => void = () => {
  };

  constructor(params: ShareRequestParams, api: SearchApiPort, newKey: () => string, identity: () => string) {
    this.params = params;
    this.api = api;
    this.newKey = newKey;
    this.identity = identity;
  }

  get snapshot(): ShareSnapshot {
    return this.state;
  }

  get isLeft(): boolean {
    return this.left;
  }

  /** 当前页面实例的幂等键（还没发过为空串）。 */
  get idempotencyKey(): string {
    return this.key;
  }

  get loading(): boolean {
    return this.inFlight;
  }

  /** 进页：只发一次。 */
  start(): void {
    if (this.started || this.left) {
      return;
    }
    this.started = true;
    this.send(false);
  }

  /** 【重试】：在途时合并（返回 false）；授权类失败用新键，其余复用本页的键。 */
  retry(): boolean {
    if (this.left || this.inFlight || this.state.phase !== SharePhase.ERROR) {
      return false;
    }
    this.send(this.state.errorKind === ShareErrorKind.AUTH);
    return true;
  }

  /** 页面确定出栈：作废在途请求，之后的回包与操作一律不处理。 */
  leave(): void {
    this.recipient = null;
    this.left = true;
    this.inFlight = false;
    this.previewOpen = false;
    for (const owner of this.owners) {
      this.api.cancelOwned(owner);
    }
    this.owners = [];
  }

  private send(freshKey: boolean): void {
    this.recipient = null;
    const who: string = this.identity();
    if (freshKey || this.key.length === 0 || who !== this.keyIdentity) {
      this.key = this.newKey();
      this.keyIdentity = who;
    }
    const seq: number = ++this.seq;
    this.inFlight = true;
    const s: ShareSnapshot = this.state;
    s.phase = SharePhase.LOADING;
    s.errorKind = '';
    s.errorCode = 0;
    s.errorReason = null;
    s.errorTextKey = null;
    this.emit();
    const request: ApiRequest = new ApiRequest('createShare', {}, '', this.params.body());
    request.idempotencyKey = this.key;
    const owner: () => boolean = (): boolean => !this.left && this.seq === seq && this.identity() === who;
    request.owner = owner;
    this.owners = [owner];
    this.sentKeys.push(this.key);
    let pending: Promise<ApiResult>;
    try {
      pending = this.api.request(request);
    } catch (e) {
      pending = Promise.resolve(ProductShareController.lost());
    }
    pending.catch((): ApiResult => ProductShareController.lost()).then((result: ApiResult): void => {
      this.settle(seq, who, result);
      if (!this.left && seq === this.seq && this.identity() === who) {
        this.activity?.generated(this.state.phase === SharePhase.CONTENT);
      }
    });
  }

  private static lost(): ApiResult {
    return new ApiResult(ApiOutcome.NETWORK_ERROR, -1, '', {}, '', 0, TransportFailure.DISCONNECT, null, null, null);
  }

  /** 回包落地（只认本页、本次、同一账号）。 */
  private settle(seq: number, who: string, result: ApiResult): void {
    if (this.left || seq !== this.seq) {
      return;
    }
    this.inFlight = false;
    this.owners = [];
    const s: ShareSnapshot = this.state;
    s.traceId = result.traceId;
    if (this.identity() !== who) {
      // 换了账号：旧账号的结果不显示；【重试】按当前账号用新键（send 里按 keyIdentity 判断）。
      this.fail(ShareErrorKind.RETRY, -1, null, null);
      return;
    }
    if (result.outcome === ApiOutcome.SUCCESS) {
      const m: ShareMaterials | null = ShareMaterials.parse(result.data);
      if (m === null) {
        this.fail(ShareErrorKind.RETRY, -1, null, null);
        return;
      }
      s.materials = m;
      this.selection = new ShareSelection(m.materialUrls().length);
      this.copy = new ShareCopyState(m);
      this.editing = false;
      this.draft = '';
      this.previewOpen = false;
      this.previewIndex = 0;
      s.phase = SharePhase.CONTENT;
      this.emit();
      return;
    }
    if (result.outcome === ApiOutcome.BUSINESS_ERROR) {
      const reasonRaw: Object | undefined = result.data['reason'];
      const reason: string | null = typeof reasonRaw === 'string' ? reasonRaw as string : null;
      const code: number = result.code;
      const kind: string = ProductShareController.kindOf(code, reason);
      const textKey: string | null = kind === ShareErrorKind.RETRY && code !== 50301 ? null :
        ErrorActionMapper.pageTextKey(code, reason, result.effect);
      this.fail(kind, code, reason, textKey);
      return;
    }
    // 超时、断连、没有外壳、本地拒绝：结果未明，同页重试复用本次的键。
    this.fail(ShareErrorKind.RETRY, -1, null, null);
  }

  /** 业务码 → 失败种类。 */
  static kindOf(code: number, reason: string | null): string {
    if (AUTH_CODES.indexOf(code) >= 0) {
      return ShareErrorKind.AUTH;
    }
    if (FINAL_CODES.indexOf(code) >= 0 || (code === 50301 && reason === 'not_launched')) {
      return ShareErrorKind.FINAL;
    }
    return ShareErrorKind.RETRY;
  }

  private fail(kind: string, code: number, reason: string | null, textKey: string | null): void {
    const s: ShareSnapshot = this.state;
    s.phase = SharePhase.ERROR;
    s.errorKind = kind;
    s.errorCode = code;
    s.errorReason = reason;
    s.errorTextKey = textKey;
    this.emit();
  }

  private content(): boolean {
    return !this.left && this.state.phase === SharePhase.CONTENT && this.state.materials !== null
      && this.keyIdentity === this.identity();
  }

  // ---------------------------------------------------------------- 选图（F5）

  toggleImage(index: number): boolean {
    if (!this.content() || (!this.selection.isSelected(index) && !this.imageReady(index))) {
      return false;
    }
    this.recipient = null;
    const selected: boolean = this.selection.toggle(index);
    this.emit();
    return selected;
  }

  selectAll(): void {
    if (!this.content()) {
      return;
    }
    this.recipient = null;
    this.selection.selectAll(this.imageReady);
    this.emit();
  }

  deselectAll(): void {
    if (!this.content()) {
      return;
    }
    this.recipient = null;
    this.selection.clear();
    this.emit();
  }

  // ---------------------------------------------------------------- 大图预览（F4）

  /** 点格子打开预览（范围是全部素材、与网格同序）。不发请求、不交接。 */
  openPreview(index: number): boolean {
    if (!this.content() || index < 0 || index >= this.selection.total) {
      return false;
    }
    this.previewIndex = index;
    this.previewOpen = true;
    this.emit();
    return true;
  }

  /** 预览里左右滑。 */
  previewMoved(index: number): void {
    if (!this.previewOpen || index < 0 || index >= this.selection.total || index === this.previewIndex) {
      return;
    }
    this.previewIndex = index;
    this.emit();
  }

  /** 预览右上角的选择圈：勾选 / 取消当前这张。 */
  togglePreviewImage(): boolean {
    if (!this.previewOpen) {
      return false;
    }
    return this.toggleImage(this.previewIndex);
  }

  closePreview(): void {
    if (!this.previewOpen) {
      return;
    }
    this.previewOpen = false;
    this.emit();
  }

  // ---------------------------------------------------------------- 文案

  /** 改勾选：编辑中不能改（IGNORED）；手动编辑过先确认（NEEDS_CONFIRM）。 */
  toggleCopyPart(part: string): string {
    if (!this.content() || this.copy === null || this.editing) {
      return ShareToggle.IGNORED;
    }
    this.recipient = null;
    const result: string = this.copy.toggle(part);
    if (result === ShareToggle.APPLIED) {
      this.emit();
    }
    return result;
  }

  /** 覆盖确认里点【确定】：按新勾选重新生成（手动编辑丢弃）。取消什么都不调。 */
  confirmCopyPart(part: string): void {
    if (!this.content() || this.copy === null || this.editing) {
      return;
    }
    this.recipient = null;
    if (this.copy.confirmToggle(part)) {
      this.emit();
    }
  }

  beginEdit(): void {
    if (!this.content() || this.copy === null || this.editing) {
      return;
    }
    this.editing = true;
    this.recipient = null;
    this.draft = this.copy.body();
    this.emit();
  }

  updateDraft(text: string): void {
    if (this.editing) {
      this.draft = text;
    }
  }

  /** 【完成】：保存编辑。 */
  finishEdit(): void {
    if (!this.editing || this.copy === null) {
      return;
    }
    this.copy.commitEdit(this.draft);
    this.editing = false;
    this.draft = '';
    this.emit();
  }

  /** 【取消】：放弃这次输入，回到编辑前的文案。 */
  cancelEdit(): void {
    if (!this.editing) {
      return;
    }
    this.editing = false;
    this.draft = '';
    this.emit();
  }

  /** 当前要交出去的完整文案（编辑中按已保存的，不含输入框里的草稿）。 */
  currentText(): string {
    return this.copy === null ? '' : this.copy.fullText();
  }

  /** 复制、分享可用：内容态且不在编辑中（编辑中先【完成】或【取消】）。 */
  actionsEnabled(): boolean {
    return this.content() && !this.editing;
  }

  /**
   * 交给系统分享的载荷（F6）：图片按当前选择顺序、文字为当前文案；没有选图只交文字。只读，不改任何状态（取消面板后页面不变）。
   */
  handoff(): ShareHandoffPayload | null {
    if (!this.actionsEnabled() || this.copy === null) {
      return null;
    }
    return new ShareHandoffPayload(this.selection.ordered(), this.copy.fullText());
  }

  private recipient: ShareHandoffPayload | null = null;

  get review(): ShareHandoffPayload | null {
    return this.actionsEnabled() ? this.recipient : null;
  }

  openReview(): void {
    if (!this.previewOpen && this.recipient === null) {
      this.recipient = this.handoff();
      this.emit();
    }
  }

  cancelReview(): void {
    if (this.review !== null) {
      this.activity?.cancelReview();
      this.closeReview();
    }
  }

  closeReview(): void {
    this.recipient = null;
    this.emit();
  }

  moveReviewImage(index: number, step: number): void {
    if (this.review !== null && this.selection.move(index, step)) {
      this.recipient = this.handoff();
      this.emit();
    }
  }

  /** 每次改动产生新快照，旧点击、换号或素材未就绪均不交给系统。 */
  confirmReview(expected: ShareHandoffPayload, ready: boolean): ShareHandoffPayload | null {
    const fresh: ShareHandoffPayload | null = this.handoff();
    if (fresh === null || this.previewOpen || this.review !== expected || (!ready && !fresh.textOnly)
      || fresh.text !== expected.text || fresh.images.join(',') !== expected.images.join(',')) {
      return null;
    }
    this.closeReview();
    return fresh;
  }

  private emit(): void {
    if (this.left) {
      return;
    }
    try {
      this.onChange();
    } catch (e) {
      // 页面回调出错不影响控制器状态。
    }
  }
}
