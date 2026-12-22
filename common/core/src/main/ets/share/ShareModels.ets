import { DefaultTexts } from 'generated';

/**
 * 分享页（ProductShare，APP-13s / HM-10s）的纯逻辑：createShare 回包解析、图片勾选顺序、文案勾选与编辑、交给系统分享的载荷。
 * 不碰界面与系统接口；页面（features/product ProductShareView）与 App 组合（entry share/AppShare）只经这里改状态。
 * 依据：契约 openapi createShare（ShareMaterials / ShareCopy / ShareCopyParts）、BR-TEXT-20「分享页文案」、BR-PRICE-17 固定口径句、
 * design/ui-rules/shopping-flow.md §3「同一分享页」。
 */

/** 文案里可勾选的段（契约 ShareCopyPart）；拼接按这个顺序（契约 ShareCopyParts「the client joins the ticked parts line by line in this order」）。 */
export class ShareCopyPart {
  static readonly TITLE: string = 'title';
  static readonly PRICE_LINE: string = 'price_line';
  static readonly PRE_COUPON_LINE: string = 'pre_coupon_line';
  static readonly COUPON_LINE: string = 'coupon_line';
  static readonly TPWD_LINE: string = 'tpwd_line';
  static readonly LINK_LINE: string = 'link_line';
  static readonly ORDER: string[] = [ShareCopyPart.TITLE, ShareCopyPart.PRICE_LINE, ShareCopyPart.PRE_COUPON_LINE,
    ShareCopyPart.COUPON_LINE, ShareCopyPart.TPWD_LINE, ShareCopyPart.LINK_LINE];
}

function stringOf(raw: Object | null | undefined): string | null {
  return typeof raw === 'string' ? raw as string : null;
}

function nonEmpty(raw: Object | null | undefined): string | null {
  const s: string | null = stringOf(raw);
  return s !== null && s.length > 0 ? s : null;
}

function intOf(raw: Object | null | undefined): number | null {
  return typeof raw === 'number' && Number.isSafeInteger(raw as number) ? raw as number : null;
}

function objectOf(raw: Object | null | undefined): Record<string, Object> | null {
  return raw !== null && raw !== undefined && typeof raw === 'object' && !Array.isArray(raw) ?
    raw as Record<string, Object> : null;
}

/** createShare 成功回包的 data（契约 ShareMaterials），只留页面用得到的字段；必填字段缺失或类型不对时 parse 返回 null。 */
export class ShareMaterials {
  linkId: string = '';
  shareUrl: string = '';
  /** 淘宝口令；京东、拼多多为 null。 */
  tpwd: string | null = null;
  /** 海报（服务端出图前恒为 null，D10-426）。 */
  posterUrl: string | null = null;
  /** 联盟商品接口给的图片地址（原样，最多 9 张）。 */
  images: string[] = [];
  defaultText: string = '';
  /** 实际返回的段（null 与缺省都不放进来，契约：两者同等对待，不显示该段与它的勾选框）。 */
  parts: Map<string, string> = new Map<string, string>();
  /** 默认勾选的段（只含 parts 里有的）。 */
  includeDefault: string[] = [];
  estMinFen: number = 0;
  estMaxFen: number = 0;
  estBasis: string = '';
  quotedAt: string = '';

  static parse(data: Record<string, Object>): ShareMaterials | null {
    const m: ShareMaterials = new ShareMaterials();
    const linkId: string | null = nonEmpty(data['link_id']);
    const shareUrl: string | null = nonEmpty(data['share_url']);
    const copy: Record<string, Object> | null = objectOf(data['copy']);
    const est: Record<string, Object> | null = objectOf(data['est_promo']);
    const images: Object | null | undefined = data['images'];
    if (linkId === null || shareUrl === null || copy === null || est === null || !Array.isArray(images)) {
      return null;
    }
    const defaultText: string | null = nonEmpty(copy['default_text']);
    const parts: Record<string, Object> | null = objectOf(copy['parts']);
    const include: Object | null | undefined = copy['include_default'];
    const min: number | null = intOf(est['rebate_min_fen']);
    const max: number | null = intOf(est['rebate_max_fen']);
    if (defaultText === null || parts === null || !Array.isArray(include) || min === null || max === null) {
      return null;
    }
    m.linkId = linkId;
    m.shareUrl = shareUrl;
    m.tpwd = nonEmpty(data['tpwd']);
    m.posterUrl = nonEmpty(data['poster_url']);
    for (const item of images as Object[]) {
      const image: Record<string, Object> | null = objectOf(item);
      const url: string | null = image === null ? null : nonEmpty(image['url']);
      if (url !== null) {
        m.images.push(url);
      }
    }
    m.defaultText = defaultText;
    for (const part of ShareCopyPart.ORDER) {
      const line: string | null = nonEmpty(parts[part]);
      if (line !== null) {
        m.parts.set(part, line);
      }
    }
    for (const raw of include as Object[]) {
      const part: string | null = stringOf(raw);
      if (part !== null && m.parts.has(part) && m.includeDefault.indexOf(part) < 0) {
        m.includeDefault.push(part);
      }
    }
    m.estMinFen = min;
    m.estMaxFen = max;
    m.estBasis = stringOf(est['rebate_basis']) ?? '';
    m.quotedAt = stringOf(data['quoted_at']) ?? '';
    return m;
  }

  /** 有券（返回了券前价或券面额段）：口径句用 price_basis，勾选名「券后价」；否则 price_basis.general、「售价」。 */
  hasCoupon(): boolean {
    return this.parts.has(ShareCopyPart.COUPON_LINE) || this.parts.has(ShareCopyPart.PRE_COUPON_LINE);
  }

  /**
   * 页面上的全部素材，与网格同序：poster_url 非空时排第 1 格（「含二维码」），后面是 images 原顺序。预览、勾选序号、交给系统分享的
   * 下标都按这个列表。
   */
  materialUrls(): string[] {
    const out: string[] = [];
    if (this.posterUrl !== null) {
      out.push(this.posterUrl);
    }
    for (const url of this.images) {
      out.push(url);
    }
    return out;
  }

  /** 第 index 格是不是海报（含二维码）。 */
  isPoster(index: number): boolean {
    return this.posterUrl !== null && index === 0;
  }

  /** 「只复制淘口令 / 只复制链接」与口令卡复制的内容：淘宝口令，没有口令时为分享链接。 */
  tokenText(): string {
    return this.tpwd ?? this.shareUrl;
  }
}

/**
 * 图片勾选与分享顺序（F5 推荐默认，集中在这里便于改口）：交给系统的顺序默认按勾选先后，允许预览调整；取消某张后后面的序号前移；【全选】按网格顺序补上
 * 未选的。下标是 ShareMaterials.materialUrls() 的下标。
 */
export class ShareSelection {
  readonly total: number;
  private order: number[] = [];

  constructor(total: number) {
    this.total = total;
  }

  get count(): number {
    return this.order.length;
  }

  isSelected(index: number): boolean {
    return this.order.indexOf(index) >= 0;
  }

  /** 分享序号（1 起）；没选为 0。 */
  orderOf(index: number): number {
    return this.order.indexOf(index) + 1;
  }

  /** 能选的（已加载好的）图都已选上；一张都不能选时为 false。 */
  allSelected(ready: (index: number) => boolean = (_i: number): boolean => true): boolean {
    let any: boolean = false;
    for (let i: number = 0; i < this.total; i++) {
      if (ready(i)) {
        any = true;
        if (!this.isSelected(i)) {
          return false;
        }
      }
    }
    return any;
  }

  /** 切换一格，返回切换后是否选中；下标越界不动、返回 false。 */
  toggle(index: number): boolean {
    if (!this.valid(index)) {
      return false;
    }
    const at: number = this.order.indexOf(index);
    if (at >= 0) {
      this.order.splice(at, 1);
      return false;
    }
    this.order.push(index);
    return true;
  }

  /** 设为指定状态（已是该状态不动）。 */
  set(index: number, selected: boolean): void {
    if (this.isSelected(index) !== selected) {
      this.toggle(index);
    }
  }

  /** 全选：按网格顺序把没选的接在已选的后面（已选的序号不变）；还没加载好的图不选。 */
  selectAll(ready: (index: number) => boolean = (_i: number): boolean => true): void {
    for (let i: number = 0; i < this.total; i++) {
      if (!this.isSelected(i) && ready(i)) {
        this.order.push(i);
      }
    }
  }

  /** 取消全选。 */
  clear(): void {
    this.order = [];
  }

  /** 预览时允许与前一张或后一张交换位置。 */
  move(index: number, step: number): boolean {
    const at: number = this.order.indexOf(index);
    const to: number = at + step;
    if ((step !== -1 && step !== 1) || at < 0 || to < 0 || to >= this.order.length) {
      return false;
    }
    this.order[at] = this.order[to];
    this.order[to] = index;
    return true;
  }

  /** 已选下标，按分享顺序（副本）。 */
  ordered(): number[] {
    return this.order.slice();
  }

  private valid(index: number): boolean {
    return Number.isInteger(index) && index >= 0 && index < this.total;
  }
}

/** 文案里的一个勾选项。 */
export class ShareCopyOption {
  readonly part: string;
  /** 勾选名的文案键（share.include.*）。 */
  readonly labelKey: string;
  /** 必选（末尾固定的口令 / 链接行）：勾选框选中且禁用。 */
  readonly required: boolean;

  constructor(part: string, labelKey: string, required: boolean) {
    this.part = part;
    this.labelKey = labelKey;
    this.required = required;
  }
}

/** 改勾选的结果。 */
export class ShareToggle {
  /** 已改。 */
  static readonly APPLIED: string = 'applied';
  /** 手动编辑过：先确认「会重新生成文案，你的修改不保留」，确认后调 confirmToggle。 */
  static readonly NEEDS_CONFIRM: string = 'needs_confirm';
  /** 不能改（必选项、未返回的段、编辑中）。 */
  static readonly IGNORED: string = 'ignored';
}

/**
 * 分享文案（BR-TEXT-20 细则「分享页文案」）：正文 = 勾选的可选段按契约顺序逐行拼接（或用户编辑后的正文）；末尾固定接「口令 / 链接行」
 * 与口径句（BR-PRICE-17），这两行不能勾掉、不能编辑。编辑后再改勾选先确认，取消保留原编辑与勾选，确认才按新勾选重新生成。
 */
export class ShareCopyState {
  /** 返回了的段，按契约顺序；必选项也在里面（禁用）。 */
  readonly options: ShareCopyOption[] = [];
  /** 末尾固定的口令 / 链接段：有 tpwd_line 用它，否则 link_line；都没有为 null。 */
  readonly requiredPart: string | null;
  /** 末尾口径句按有券与否取 price_basis / price_basis.general。 */
  readonly basisLine: string;
  private readonly lines: Map<string, string>;
  private readonly checked: Set<string> = new Set<string>();
  private editedBody: string | null = null;

  constructor(m: ShareMaterials) {
    this.lines = m.parts;
    this.requiredPart = m.parts.has(ShareCopyPart.TPWD_LINE) ? ShareCopyPart.TPWD_LINE :
      (m.parts.has(ShareCopyPart.LINK_LINE) ? ShareCopyPart.LINK_LINE : null);
    const coupon: boolean = m.hasCoupon();
    for (const part of ShareCopyPart.ORDER) {
      if (m.parts.has(part)) {
        this.options.push(new ShareCopyOption(part, ShareCopyState.labelKey(part, coupon), part === this.requiredPart));
      }
    }
    for (const part of m.includeDefault) {
      if (part !== this.requiredPart) {
        this.checked.add(part);
      }
    }
    this.basisLine = ShareCopyState.basisOf(m);
  }

  /** 勾选名的文案键（契约 texts share.include.*）。 */
  static labelKey(part: string, coupon: boolean): string {
    switch (part) {
      case ShareCopyPart.TITLE:
        return 'share.include.title';
      case ShareCopyPart.PRICE_LINE:
        return coupon ? 'share.include.price' : 'share.include.sale_price';
      case ShareCopyPart.PRE_COUPON_LINE:
        return 'share.include.pre_coupon';
      case ShareCopyPart.COUPON_LINE:
        return 'share.include.coupon';
      case ShareCopyPart.TPWD_LINE:
        return 'share.include.tpwd';
      default:
        return 'share.include.link';
    }
  }

  static basisOf(m: ShareMaterials): string {
    // 不从 default_text 最后一行提取任意内容，避免将额外收益说明拼入对外文案。
    return DefaultTexts.text(m.hasCoupon() ? 'price_basis' : 'price_basis.general') ?? '';
  }

  isChecked(part: string): boolean {
    return part === this.requiredPart ? true : this.checked.has(part);
  }

  get edited(): boolean {
    return this.editedBody !== null;
  }

  /** 按当前勾选拼出的正文（不含末尾固定两行）。 */
  composedBody(): string {
    const out: string[] = [];
    for (const option of this.options) {
      if (!option.required && this.checked.has(option.part)) {
        out.push(this.lines.get(option.part) ?? '');
      }
    }
    return out.join('\n');
  }

  /** 当前正文：编辑过用编辑后的，否则按勾选拼出的。 */
  body(): string {
    return this.editedBody ?? this.composedBody();
  }

  /** 末尾固定的两行（口令 / 链接行、口径句），不能删改。 */
  tail(): string {
    const out: string[] = [];
    if (this.requiredPart !== null) {
      out.push(this.lines.get(this.requiredPart) ?? '');
    }
    if (this.basisLine.length > 0) {
      out.push(this.basisLine);
    }
    return out.join('\n');
  }

  /** 交出去（复制、系统分享）的完整文案。 */
  fullText(): string {
    const body: string = this.body().trim();
    const tail: string = this.tail();
    if (body.length === 0) {
      return tail;
    }
    return tail.length === 0 ? body : body + '\n' + tail;
  }

  /** 改一个段的勾选：编辑过时先要确认（NEEDS_CONFIRM，不改任何东西）。 */
  toggle(part: string): string {
    if (!this.toggleable(part)) {
      return ShareToggle.IGNORED;
    }
    if (this.editedBody !== null) {
      return ShareToggle.NEEDS_CONFIRM;
    }
    this.flip(part);
    return ShareToggle.APPLIED;
  }

  /** 确认覆盖：丢掉手动编辑，按新勾选重新生成。 */
  confirmToggle(part: string): boolean {
    if (!this.toggleable(part)) {
      return false;
    }
    this.editedBody = null;
    this.flip(part);
    return true;
  }

  /** 保存编辑：与按勾选拼出的正文相同时视为没编辑过（之后改勾选不用确认）。 */
  commitEdit(text: string): void {
    this.editedBody = text === this.composedBody() ? null : text;
  }

  private toggleable(part: string): boolean {
    return part !== this.requiredPart && this.lines.has(part);
  }

  private flip(part: string): void {
    if (this.checked.has(part)) {
      this.checked.delete(part);
    } else {
      this.checked.add(part);
    }
  }
}

/** 交给系统分享的内容：图片（素材下标，按分享顺序）与文字（当前文案，含编辑）。 */
export class ShareHandoffPayload {
  readonly images: number[];
  readonly text: string;

  constructor(images: number[], text: string) {
    this.images = images;
    this.text = text;
  }

  /** 没有选图：只交文字。 */
  get textOnly(): boolean {
    return this.images.length === 0;
  }
}

/** 图片字节的格式（按文件头判断，不信任地址后缀）：交给系统分享时作扩展名与 UTD；认不出为空串（按加载失败处理）。 */
export class ShareImageKind {
  static readonly PNG: string = 'png';
  static readonly JPEG: string = 'jpg';
  static readonly GIF: string = 'gif';
  static readonly WEBP: string = 'webp';
  static readonly BMP: string = 'bmp';

  static extOf(bytes: Uint8Array): string {
    if (ShareImageKind.starts(bytes, [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
      return ShareImageKind.PNG;
    }
    if (ShareImageKind.starts(bytes, [0xFF, 0xD8, 0xFF])) {
      return ShareImageKind.JPEG;
    }
    if (ShareImageKind.starts(bytes, [0x47, 0x49, 0x46, 0x38])) {
      return ShareImageKind.GIF;
    }
    if (bytes.length >= 12 && ShareImageKind.starts(bytes, [0x52, 0x49, 0x46, 0x46]) && bytes[8] === 0x57
      && bytes[9] === 0x45 && bytes[10] === 0x42 && bytes[11] === 0x50) {
      return ShareImageKind.WEBP;
    }
    if (ShareImageKind.starts(bytes, [0x42, 0x4D])) {
      return ShareImageKind.BMP;
    }
    return '';
  }

  private static starts(bytes: Uint8Array, head: number[]): boolean {
    if (bytes.length < head.length) {
      return false;
    }
    for (let i: number = 0; i < head.length; i++) {
      if (bytes[i] !== head[i]) {
        return false;
      }
    }
    return true;
  }
}
