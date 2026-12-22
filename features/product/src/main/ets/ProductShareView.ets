import {
  ProductShareController, ShareCopyOption, ShareErrorKind, ShareHandoffPayload, ShareImageLoader, ShareImageStatus,
  ShareMaterials, SharePhase, ShareSnapshot, ShareToggle, trace6Of, withTrace6
} from 'core';
import {
  CouliAlertDialog, CouliAlertOptions, CouliButton, CouliButtonSize, CouliButtonVariant, CouliColors, CouliFontWeight,
  CouliFormat, CouliIcon, CouliLayout, CouliRadius, CouliSpacing, CouliTextArea, CouliTextModifier, CouliTypography,
  ImagePlaceholder, ImagePlaceholderState, PlatformBadge, PriceTag, PriceTagSize, ProductCardData,
  ShareCopyEditor, ShareCopyItem, ShareMaterial, ShareMaterialPicker
} from 'designsystem';
import { ShareImageViewer, ShareViewerItem } from 'designsystem/Share';
import { ProductTexts } from './ProductDetailView';

/**
 * 分享页文案键（APP-13s / HM-10s）。契约已有的（share.*、price_basis*、product.gallery.position*、share_hub.rule_note、error.*）直接取；
 * 契约没有的由 entry 的草稿表 ShareDraftTexts 给（TODO(N-27) 待定稿）。
 */
export class ProductShareKeys {
  static readonly TITLE: string = 'share.page_title';
  static readonly GENERATING: string = 'share.generating';
  static readonly CANCEL: string = 'share.cancel';
  static readonly GOT_IT: string = 'share.got_it';
  static readonly RETRY: string = 'share.retry';
  static readonly AUTHORIZE: string = 'share.authorize';
  static readonly GENERATE_FAILED: string = 'share.generate_failed';
  static readonly EST_PROMO: string = 'share.est_promo';
  static readonly EST_NOTE: string = 'share.est_note';
  static readonly IMAGES_TITLE: string = 'share.images.title';
  static readonly IMAGES_COUNT: string = 'share.images.count';
  static readonly SELECT_ALL: string = 'share.images.select_all';
  static readonly DESELECT_ALL: string = 'share.images.deselect_all';
  static readonly IMAGES_HINT: string = 'share.images.hint';
  static readonly IMAGES_HINT_NOT_READY: string = 'share.images.hint_not_ready';
  static readonly SAVE: string = 'share.save_images';
  static readonly SAVING: string = 'share.saving';
  static readonly SAVE_ONE: string = 'image_viewer.save_one';
  static readonly IMAGE_LABEL: string = 'share.images.label';
  static readonly POSTER_LABEL: string = 'share.images.poster';
  static readonly IMAGE_FAILED: string = 'share.images.failed';
  static readonly IMAGE_OPEN_HINT: string = 'share.images.open_hint';
  static readonly ORDER_HINT: string = 'share.images.order';
  static readonly COPY_TITLE: string = 'share.copy.title';
  static readonly EDIT: string = 'share.copy.edit';
  static readonly EDITING: string = 'share.copy.editing';
  static readonly EDITED: string = 'share.copy.edited';
  static readonly EDIT_DONE: string = 'share.copy.done';
  static readonly INCLUDE_TITLE: string = 'share.copy.include';
  static readonly REQUIRED_SUFFIX: string = 'share.copy.required';
  static readonly TAIL_NOTE: string = 'share.copy.tail_note';
  static readonly LOCKED_NOTE: string = 'share.copy.locked_note';
  static readonly COPY_NOTE: string = 'share.copy.note';
  static readonly EDIT_INPUT: string = 'share.copy.input';
  static readonly TOKEN_TPWD: string = 'share.token.tpwd';
  static readonly TOKEN_LINK: string = 'share.token.link';
  static readonly TOKEN_COPY: string = 'share.token.copy';
  static readonly COPY_TPWD_ONLY: string = 'share.copy_tpwd_only';
  static readonly COPY_LINK_ONLY: string = 'share.copy_link_only';
  static readonly COPY_TEXT: string = 'share.copy_text';
  static readonly SYSTEM_SHARE: string = 'share.system_share';
  static readonly EDITING_BAR: string = 'share.editing_bar';
  static readonly RULE_NOTE: string = 'share_hub.rule_note';
  static readonly REGEN_CONFIRM: string = 'share.copy_text.regen_confirm';
  static readonly CONFIRM: string = 'share.confirm';
  static readonly VIEWER_CLOSE: string = 'share.viewer.close';
  static readonly POSITION: string = 'product.gallery.position';
  static readonly POSITION_A11Y: string = 'product.gallery.position.a11y';
  static readonly PLATFORM_NAME_PREFIX: string = 'platform.';
}

/** 页面出口（entry 接 Router、网络、取图、剪贴板与系统分享）。 */
export class ProductShareConfig {
  readonly controller: ProductShareController;
  readonly texts: ProductTexts;
  /** 从详情带来的商品卡（进程内一次性交接，只用于商品摘要）；没有为 null（不显示摘要里的价格与图）。 */
  summary: ProductCardData | null = null;
  /** 内容到达时为这批素材建取图器（entry 注入取图与落盘）。 */
  makeLoader: (urls: string[]) => ShareImageLoader | null = (_u: string[]): ShareImageLoader | null => null;
  /** 本地文件路径 → Image 能显示的 uri。 */
  uriOf: (path: string) => string = (path: string): string => path;
  /** 【知道了】【取消】：离开本页。 */
  onLeave: () => void = () => {
  };
  onOrders: () => void = () => {
  };
  /** 30101 / 30111【去授权】。 */
  onAuthorize: () => void = () => {
  };
  /** 复制（文字由页面给）：只复制口令 / 链接、复制文案、口令卡【复制】。 */
  onCopy: (text: string, tokenOnly: boolean) => void = (_t: string, _token: boolean) => {
  };
  /** 【保存图片】【保存这张】（single）：已存过的不重复存，由 entry 判断并提示。 */
  onSave: ((loader: ShareImageLoader, selection: number[], single: boolean) => Promise<void>) | null = null;
  cancelSave: () => void = (): void => {};
  /** 【分享】：交给系统分享（载荷只读，取消面板后页面不变）。 */
  onShare: (payload: ShareHandoffPayload, loader: ShareImageLoader | null) => void =
    (_p: ShareHandoffPayload, _l: ShareImageLoader | null) => {
    };

  constructor(controller: ProductShareController, texts: ProductTexts) {
    this.controller = controller;
    this.texts = texts;
  }
}

/** 页面显示的状态（每次控制器或取图变化后整体重算）。 */
@ObservedV2
export class ProductShareModel {
  @Trace phase: string = SharePhase.LOADING;
  @Trace errorText: string = '';
  @Trace errorKind: string = '';
  @Trace estText: string = '';
  @Trace hasSummary: boolean = false;
  @Trace summary: ProductCardData = new ProductCardData();
  @Trace title: string = '';
  @Trace platform: string = '';
  @Trace platformLabel: string = '';
  @Trace materials: ShareMaterial[] = [];
  @Trace orderHints: string[] = [];
  @Trace countText: string = '';
  @Trace selectionCount: number = 0;
  @Trace allSelected: boolean = false;
  @Trace imagesReady: boolean = true;
  @Trace anyReady: boolean = false;
  @Trace fullText: string = '';
  @Trace tailText: string = '';
  @Trace edited: boolean = false;
  @Trace editing: boolean = false;
  /** 进入编辑时输入框的初值（输入过程中不回写，免得光标跳）。 */
  @Trace draft: string = '';
  @Trace copyItems: ShareCopyItem[] = [];
  @Trace copyParts: string[] = [];
  @Trace copyRevision: number = 0;
  @Trace tokenLabel: string = '';
  @Trace tokenValue: string = '';
  @Trace tokenIsTpwd: boolean = false;
  @Trace review: ShareHandoffPayload | null = null;
  @Trace reviewReady: boolean = false;
  @Trace actionsEnabled: boolean = false;
  @Trace previewOpen: boolean = false;
  @Trace previewIndex: number = 0;
  @Trace viewerItems: ShareViewerItem[] = [];
  @Trace positionText: string = '';
  @Trace positionA11y: string = '';
  @Trace viewerOrderHint: string = '';
}

/**
 * 分享商品页（ProductShare，画板 ProductShare-v2 / ProductShareConverting-v2 / ProductShareUnavailable-v2 / ProductShareEdit*-v2）。
 * 顺序：预估推广收益提示（只在本页）→ 商品摘要 → 商品图网格（已选 n / N、【全选】，点格子看大图）→ 分享文案（勾选、编辑，末尾口令 / 链接
 * 与口径句固定）→ 口令 / 链接卡【复制】→ 规则说明；底栏【只复制淘口令 / 只复制链接】【复制文案】与主按钮【分享】。
 * 生成中按本端整页加载（转圈 + 说明 +【取消】）；失败【知道了】【重试】，30101 / 30111【去授权】。
 * 保存图片使用系统批量确认。未接微信 SDK 前不显示直接发微信好友 / 朋友圈。
 */
@ComponentV2
export struct ProductShareView {
  @Param @Require config: ProductShareConfig;
  @Local model: ProductShareModel = new ProductShareModel();
  @Local saving: boolean = false;
  private saveRevision: number = 0;
  private loader: ShareImageLoader | null = null;
  private loadedFor: ShareMaterials | null = null;

  aboutToAppear(): void {
    this.config.controller.onChange = (): void => {
      this.sync();
    };
    this.config.controller.imageReady = (index: number): boolean => this.imageReady(index);
    this.sync();
    this.config.controller.start();
  }

  aboutToDisappear(): void {
    this.saveRevision++;
    this.config.cancelSave();
    this.loader?.dispose();
  }

  private t(key: string): string {
    return this.config.texts.text(key);
  }

  private platformName(platform: string): string {
    return this.t(ProductShareKeys.PLATFORM_NAME_PREFIX + platform);
  }

  // ---------------------------------------------------------------- 状态 → 显示

  private sync(): void {
    const c: ProductShareController = this.config.controller;
    const s: ShareSnapshot = c.snapshot;
    const m: ProductShareModel = this.model;
    m.phase = s.phase;
    m.errorKind = s.errorKind;
    if (s.phase === SharePhase.ERROR) {
      m.errorText = this.errorText(s);
    }
    if (s.phase === SharePhase.CONTENT && s.materials !== null) {
      this.ensureLoader(s.materials);
      this.syncContent(c, s.materials);
    }
  }

  private errorText(s: ShareSnapshot): string {
    const vars: Map<string, string> = new Map<string, string>();
    vars.set('trace6', trace6Of(s.traceId));
    vars.set('platform_name', this.platformName(this.config.controller.params.platform));
    const key: string = s.errorTextKey ?? ProductShareKeys.GENERATE_FAILED;
    const text: string = this.config.texts.format(key, vars);
    const fallback: string = text.length > 0 ? text : this.t(ProductShareKeys.GENERATE_FAILED);
    return s.errorKind === ShareErrorKind.RETRY ? fallback : withTrace6(fallback, s.traceId);
  }

  private ensureLoader(materials: ShareMaterials): void {
    if (this.loadedFor === materials) {
      return;
    }
    this.loader?.dispose();
    this.loadedFor = materials;
    const loader: ShareImageLoader | null = this.config.makeLoader(materials.materialUrls());
    this.loader = loader;
    if (loader !== null) {
      loader.onChange = (): void => {
        this.sync();
      };
      loader.loadAll();
    }
  }

  private imageSrc(index: number): string {
    const loader: ShareImageLoader | null = this.loader;
    if (loader === null || loader.status(index) !== ShareImageStatus.READY) {
      return '';
    }
    return this.config.uriOf(loader.path(index));
  }

  private imageReady(index: number): boolean {
    return this.loader?.status(index) === ShareImageStatus.READY;
  }

  private imageFailed(index: number): boolean {
    const loader: ShareImageLoader | null = this.loader;
    return loader === null || loader.status(index) === ShareImageStatus.FAILED;
  }

  private imageLabel(materials: ShareMaterials, index: number): string {
    if (materials.isPoster(index)) {
      return this.t(ProductShareKeys.POSTER_LABEL);
    }
    const vars: Map<string, string> = new Map<string, string>();
    vars.set('index', String(index + 1));
    return this.config.texts.format(ProductShareKeys.IMAGE_LABEL, vars);
  }

  private orderHint(order: number): string {
    if (order <= 0) {
      return '';
    }
    const vars: Map<string, string> = new Map<string, string>();
    vars.set('n', String(order));
    return this.config.texts.format(ProductShareKeys.ORDER_HINT, vars);
  }

  private syncContent(c: ProductShareController, materials: ShareMaterials): void {
    const m: ProductShareModel = this.model;
    const range: string | null = CouliFormat.rebateRange(materials.estMinFen, materials.estMaxFen);
    if (range === null) {
      m.estText = '';
    } else {
      const vars: Map<string, string> = new Map<string, string>();
      vars.set('amount', range);
      m.estText = this.config.texts.format(ProductShareKeys.EST_PROMO, vars);
    }
    this.syncSummary(c, materials);
    const total: number = c.selection.total;
    const items: ShareMaterial[] = [];
    const hints: string[] = [];
    const viewer: ShareViewerItem[] = [];
    let ready: number = 0;
    for (let i: number = 0; i < total; i++) {
      const label: string = this.imageLabel(materials, i);
      const order: number = c.selection.orderOf(i);
      const src: string = this.imageSrc(i);
      const failed: boolean = this.imageFailed(i);
      ready += this.imageReady(i) ? 1 : 0;
      items.push(new ShareMaterial(label, materials.isPoster(i), order > 0, src, order, failed));
      hints.push(this.orderHint(order));
      viewer.push(new ShareViewerItem(src, failed, order > 0, order, label));
    }
    m.materials = items;
    m.orderHints = hints;
    m.viewerItems = viewer;
    const review: ShareHandoffPayload | null = c.review;
    m.review = review;
    m.reviewReady = review !== null && (review.textOnly || this.loader?.allReady(review.images) === true);
    const countVars: Map<string, string> = new Map<string, string>();
    countVars.set('n', String(c.selection.count));
    countVars.set('total', String(total));
    m.countText = this.config.texts.format(ProductShareKeys.IMAGES_COUNT, countVars);
    m.imagesReady = ready === total;
    m.anyReady = ready > 0;
    m.allSelected = c.selection.allSelected((i: number): boolean => this.imageReady(i));
    m.selectionCount = c.selection.count;
    m.editing = c.editing;
    m.actionsEnabled = c.actionsEnabled();
    m.fullText = c.currentText();
    m.tailText = c.copy === null ? '' : c.copy.tail();
    m.edited = c.copy !== null && c.copy.edited;
    const copyItems: ShareCopyItem[] = [];
    const parts: string[] = [];
    if (c.copy !== null) {
      for (const option of c.copy.options) {
        copyItems.push(new ShareCopyItem(this.optionLabel(option), c.copy.isChecked(option.part), option.required));
        parts.push(option.part);
      }
    }
    m.copyItems = copyItems;
    m.copyParts = parts;
    m.tokenIsTpwd = materials.tpwd !== null;
    m.tokenLabel = this.t(m.tokenIsTpwd ? ProductShareKeys.TOKEN_TPWD : ProductShareKeys.TOKEN_LINK);
    m.tokenValue = materials.tokenText();
    m.previewOpen = c.previewOpen;
    m.previewIndex = c.previewIndex;
    const position: Map<string, string> = new Map<string, string>();
    position.set('index', String(c.previewIndex + 1));
    position.set('total', String(total));
    m.positionText = this.config.texts.format(ProductShareKeys.POSITION, position);
    m.positionA11y = this.config.texts.format(ProductShareKeys.POSITION_A11Y, position);
    m.viewerOrderHint = this.orderHint(c.selection.orderOf(c.previewIndex));
  }

  private syncSummary(c: ProductShareController, materials: ShareMaterials): void {
    const m: ProductShareModel = this.model;
    const seed: ProductCardData | null = this.config.summary;
    m.platform = c.params.platform;
    m.platformLabel = this.platformName(c.params.platform);
    if (seed !== null) {
      m.summary = seed;
      m.hasSummary = true;
      m.title = m.summary.title;
    } else {
      m.hasSummary = false;
      m.title = materials.parts.get('title') ?? '';
    }
  }

  private optionLabel(option: ShareCopyOption): string {
    const label: string = this.t(option.labelKey);
    return option.required ? label + this.t(ProductShareKeys.REQUIRED_SUFFIX) : label;
  }

  // ---------------------------------------------------------------- 动作

  private toggleCopy(index: number): void {
    const part: string | undefined = this.model.copyParts[index];
    if (part === undefined) {
      this.model.copyRevision++;
      return;
    }
    const result: string = this.config.controller.toggleCopyPart(part);
    if (result === ShareToggle.NEEDS_CONFIRM) {
      // ProductShareEditOverwriteConfirm-v2：取消保留原编辑与勾选（勾选框按原值重画），确定才按新勾选重新生成。
      const options: CouliAlertOptions = new CouliAlertOptions();
      options.message = this.t(ProductShareKeys.REGEN_CONFIRM);
      options.cancelText = this.t(ProductShareKeys.CANCEL);
      options.confirmText = this.t(ProductShareKeys.CONFIRM);
      options.onCancel = (): void => {
        this.model.copyRevision++;
      };
      options.onConfirm = (): void => {
        this.config.controller.confirmCopyPart(part);
        this.model.copyRevision++;
      };
      CouliAlertDialog.show(this.getUIContext(), options);
    } else if (result === ShareToggle.IGNORED) {
      this.model.copyRevision++;
    }
  }

  private beginEdit(): void {
    this.config.controller.beginEdit();
    this.model.draft = this.config.controller.draft;
  }

  private copyToken(): void {
    const materials: ShareMaterials | null = this.config.controller.snapshot.materials;
    if (materials !== null && this.config.controller.actionsEnabled()) {
      this.config.onCopy(materials.tokenText(), true);
    }
  }

  private copyText(): void {
    if (this.config.controller.actionsEnabled()) {
      this.config.onCopy(this.config.controller.currentText(), false);
    }
  }

  private confirmRecipient(ticket: ShareHandoffPayload): void {
    const ready: boolean = ticket.textOnly || this.loader?.allReady(ticket.images) === true;
    const payload: ShareHandoffPayload | null = this.config.controller.confirmReview(ticket, ready);
    if (payload !== null) {
      this.config.onShare(payload, this.loader);
    }
  }

  // ---------------------------------------------------------------- 生成中 / 失败

  @Builder
  loadingState() {
    Column({ space: CouliSpacing.space4 }) {
      LoadingProgress()
        .width(CouliSpacing.space8)
        .height(CouliSpacing.space8)
        .color(CouliColors.textSecondary)
        .accessibilityLevel('no')
      Text(this.t(ProductShareKeys.GENERATING))
        .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary, CouliFontWeight.semibold))
        .textAlign(TextAlign.Center)
        .id('share_generating')
      CouliButton({
        text: this.t(ProductShareKeys.CANCEL), variant: CouliButtonVariant.TEXT, buttonId: 'share_cancel',
        onTap: () => this.config.onLeave()
      })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .padding(CouliSpacing.space4)
  }

  @Builder
  errorState() {
    Column({ space: CouliSpacing.space4 }) {
      Text(this.model.errorText)
        .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary, CouliFontWeight.semibold))
        .textAlign(TextAlign.Center)
        .id('share_error_text')
      Row({ space: CouliSpacing.space3 }) {
        Column() {
          CouliButton({
            text: this.t(ProductShareKeys.GOT_IT), variant: CouliButtonVariant.SECONDARY, fullWidth: true,
            buttonId: 'share_error_dismiss', onTap: () => this.config.onLeave()
          })
        }
        .layoutWeight(1)
        if (this.model.errorKind === ShareErrorKind.AUTH) {
          Column() {
            CouliButton({
              text: this.t(ProductShareKeys.AUTHORIZE), fullWidth: true, buttonId: 'share_error_authorize',
              onTap: () => this.config.onAuthorize()
            })
          }
          .layoutWeight(1)
        } else if (this.model.errorKind === ShareErrorKind.RETRY) {
          Column() {
            CouliButton({
              text: this.t(ProductShareKeys.RETRY), fullWidth: true, buttonId: 'share_error_retry',
              onTap: () => {
                this.config.controller.retry();
              }
            })
          }
          .layoutWeight(1)
        }
      }
      .width('100%')
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .padding(CouliSpacing.space6)
  }

  // ---------------------------------------------------------------- 内容

  @Builder
  estBar() {
    Row({ space: CouliSpacing.space2 }) {
      CouliIcon({ name: 'clock', iconSize: 20, color: CouliColors.rebateText })
      Column({ space: CouliSpacing.space1 }) {
        Text(this.model.estText)
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.rebateText, CouliFontWeight.semibold))
          .id('share_est_promo')
        Text(this.t(ProductShareKeys.EST_NOTE))
          .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .alignItems(VerticalAlign.Top)
    .width('100%')
    .padding(CouliSpacing.space4)
    .backgroundColor(CouliColors.rebateBackground)
    .borderRadius(CouliRadius.card)
    .accessibilityGroup(true)
  }

  @Builder
  summaryCard() {
    Row({ space: CouliSpacing.space3 }) {
      if (this.model.hasSummary) {
        ImagePlaceholder({
          imageWidth: CouliSpacing.space16, imageHeight: CouliSpacing.space16,
          state: this.model.summary.imageUrl.length > 0 ? ImagePlaceholderState.SUCCESS : ImagePlaceholderState.ERROR,
          source: this.model.summary.imageUrl.length > 0 ? this.model.summary.imageUrl : undefined
        })
      }
      Column({ space: CouliSpacing.space2 }) {
        Row({ space: CouliSpacing.space1 }) {
          PlatformBadge({ label: this.model.platformLabel, platform: this.model.platform })
          Text(this.model.title)
            .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .alignItems(VerticalAlign.Top)
        .width('100%')
        if (this.model.hasSummary && !this.model.summary.priceUnavailable) {
          PriceTag({ content: this.model.summary.price, tagSize: PriceTagSize.LIST, showSub: true })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .alignItems(VerticalAlign.Top)
    .width('100%')
    .padding(CouliSpacing.space4)
    .backgroundColor(CouliColors.backgroundSurface)
    .borderRadius(CouliRadius.card)
    .accessibilityGroup(true)
    .id('share_summary')
  }

  /** 选择在点下的一刻固定；single 为大图里的【保存这张】。 */
  private async saveImages(selection: number[], single: boolean): Promise<void> {
    const action = this.config.onSave;
    const loader = this.loader;
    if (this.saving || action === null || loader === null || selection.length === 0 || !this.config.controller.actionsEnabled()) {
      return;
    }
    const revision = ++this.saveRevision;
    this.saving = true;
    try {
      await action(loader, selection, single);
    } finally {
      if (this.saveRevision === revision) {
        this.saving = false;
      }
    }
  }

  @Builder
  imagesCard() {
    Column({ space: CouliSpacing.space3 }) {
      Row({ space: CouliSpacing.space2 }) {
        Text(this.t(ProductShareKeys.IMAGES_TITLE))
          .attributeModifier(new CouliTextModifier(CouliTypography.title, CouliColors.textPrimary))
        Text(this.model.countText)
          .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
          .id('share_images_count')
        Blank()
        CouliButton({
          text: this.t(this.model.allSelected ? ProductShareKeys.DESELECT_ALL : ProductShareKeys.SELECT_ALL),
          variant: CouliButtonVariant.TEXT, buttonSize: CouliButtonSize.COMPACT,
          disabled: !this.model.anyReady || this.saving,
          buttonId: 'share_select_all',
          onTap: () => {
            if (this.model.allSelected) {
              this.config.controller.deselectAll();
            } else {
              this.config.controller.selectAll();
            }
          }
        })
      }
      .width('100%')
      if (this.model.materials.length > 0) {
        ShareMaterialPicker({
          materials: this.model.materials,
          showOrder: true,
          failedText: this.t(ProductShareKeys.IMAGE_FAILED),
          openHint: this.t(ProductShareKeys.IMAGE_OPEN_HINT),
          orderHints: this.model.orderHints,
          onToggle: (index: number, _selected: boolean) => {
            this.config.controller.toggleImage(index);
          },
          onOpen: (index: number) => {
            if (this.imageFailed(index) && this.loader !== null) {
              // 单张加载失败：点格子重取这一张。
              this.loader.retry(index);
            } else {
              this.config.controller.openPreview(index);
            }
          }
        })
        .enabled(!this.saving)
        if (this.config.onSave !== null) {
          CouliButton({
            text: this.t(this.saving ? ProductShareKeys.SAVING : ProductShareKeys.SAVE),
            variant: CouliButtonVariant.SECONDARY, fullWidth: true,
            disabled: this.saving || !this.model.actionsEnabled || this.model.selectionCount === 0,
            buttonId: 'share_save_images',
            onTap: () => {
              this.saveImages(this.config.controller.selection.ordered(), false);
            }
          })
        }
      }
      Text(this.t(this.model.imagesReady ? ProductShareKeys.IMAGES_HINT : ProductShareKeys.IMAGES_HINT_NOT_READY))
        .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(CouliSpacing.space4)
    .backgroundColor(CouliColors.backgroundSurface)
    .borderRadius(CouliRadius.card)
  }

  @Builder
  copyEditor() {
    Column({ space: CouliSpacing.space2 }) {
      CouliTextArea({
        text: this.model.draft,
        accessibilityName: this.t(ProductShareKeys.EDIT_INPUT),
        onChange: (text: string) => {
          this.config.controller.updateDraft(text);
        }
      })
      Row({ space: CouliSpacing.space2 }) {
        CouliIcon({ name: 'shield', iconSize: 16, color: CouliColors.textSecondary })
        Text(this.model.tailText)
          .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
          .layoutWeight(1)
          .id('share_copy_tail')
      }
      .alignItems(VerticalAlign.Top)
      .width('100%')
      .padding(CouliSpacing.space3)
      .backgroundColor(CouliColors.backgroundMuted)
      .borderRadius(CouliRadius.small)
      Text(this.t(ProductShareKeys.TAIL_NOTE))
        .attributeModifier(new CouliTextModifier(CouliTypography.caption, CouliColors.textSecondary))
    }
    .width('100%')
  }

  @Builder
  copyNotice() {
    if (this.model.editing) {
      Text(this.t(ProductShareKeys.LOCKED_NOTE))
        .attributeModifier(new CouliTextModifier(CouliTypography.caption, CouliColors.textSecondary))
    }
  }

  @Builder
  copyCard() {
    Column({ space: CouliSpacing.space3 }) {
      Row({ space: CouliSpacing.space2 }) {
        Text(this.t(ProductShareKeys.COPY_TITLE))
          .attributeModifier(new CouliTextModifier(CouliTypography.title, CouliColors.textPrimary))
        if (this.model.editing || this.model.edited) {
          Text(this.t(this.model.editing ? ProductShareKeys.EDITING : ProductShareKeys.EDITED))
            .attributeModifier(new CouliTextModifier(CouliTypography.caption, CouliColors.textSecondary))
            .padding({ left: CouliSpacing.space2, right: CouliSpacing.space2 })
            .backgroundColor(CouliColors.backgroundMuted)
            .borderRadius(CouliRadius.pill)
            .id('share_copy_state')
        }
        Blank()
        if (this.model.editing) {
          CouliButton({
            text: this.t(ProductShareKeys.CANCEL), variant: CouliButtonVariant.TEXT, buttonSize: CouliButtonSize.COMPACT,
            buttonId: 'share_edit_cancel', onTap: () => this.config.controller.cancelEdit()
          })
          CouliButton({
            text: this.t(ProductShareKeys.EDIT_DONE), buttonSize: CouliButtonSize.COMPACT, buttonId: 'share_edit_done',
            onTap: () => this.config.controller.finishEdit()
          })
        } else {
          CouliButton({
            text: this.t(ProductShareKeys.EDIT), variant: CouliButtonVariant.TEXT, buttonSize: CouliButtonSize.COMPACT,
            buttonId: 'share_edit', onTap: () => this.beginEdit()
          })
        }
      }
      .width('100%')
      ShareCopyEditor({
        copy: this.model.fullText,
        items: this.model.copyItems,
        editing: this.model.editing,
        locked: this.model.editing,
        revision: this.model.copyRevision,
        editor: (): void => {
          this.copyEditor()
        },
        notice: (): void => {
          this.copyNotice()
        },
        onToggle: (index: number, _checked: boolean) => {
          this.toggleCopy(index);
        }
      })
      Text(this.t(ProductShareKeys.COPY_NOTE))
        .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(CouliSpacing.space4)
    .backgroundColor(CouliColors.backgroundSurface)
    .borderRadius(CouliRadius.card)
    .id('share_copy_card')
  }

  @Builder
  tokenCard() {
    Row({ space: CouliSpacing.space3 }) {
      Column({ space: CouliSpacing.space1 }) {
        Text(this.model.tokenLabel)
          .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
        Text(this.model.tokenValue)
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary, CouliFontWeight.semibold))
          .wordBreak(WordBreak.BREAK_ALL)
          .id('share_token_value')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      CouliButton({
        text: this.t(ProductShareKeys.TOKEN_COPY), variant: CouliButtonVariant.SECONDARY,
        buttonSize: CouliButtonSize.COMPACT, disabled: !this.model.actionsEnabled, buttonId: 'share_token_copy',
        accessibilityName: this.t(ProductShareKeys.TOKEN_COPY) + this.model.tokenLabel,
        onTap: () => this.copyToken()
      })
    }
    .width('100%')
    .padding(CouliSpacing.space4)
    .backgroundColor(CouliColors.backgroundSurface)
    .borderRadius(CouliRadius.card)
  }

  @Builder
  ruleNote() {
    Row({ space: CouliSpacing.space2 }) {
      CouliIcon({ name: 'info', iconSize: 20, color: CouliColors.textSecondary })
      Text(this.t(ProductShareKeys.RULE_NOTE))
        .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
        .layoutWeight(1)
    }
    .alignItems(VerticalAlign.Top)
    .width('100%')
    .padding(CouliSpacing.space4)
    .backgroundColor(CouliColors.backgroundMuted)
    .borderRadius(CouliRadius.card)
  }

  @Builder
  bottomBar() {
    Column({ space: CouliSpacing.space2 }) {
      if (this.model.editing) {
        Text(this.t(ProductShareKeys.EDITING_BAR))
          .attributeModifier(new CouliTextModifier(CouliTypography.caption, CouliColors.textSecondary))
          .width('100%')
      }
      Row({ space: CouliSpacing.space2 }) {
        Column() {
          CouliButton({
            text: this.t(this.model.tokenIsTpwd ? ProductShareKeys.COPY_TPWD_ONLY : ProductShareKeys.COPY_LINK_ONLY),
            variant: CouliButtonVariant.SECONDARY, fullWidth: true, disabled: !this.model.actionsEnabled,
            buttonId: 'share_copy_token', onTap: () => this.copyToken()
          })
        }
        .layoutWeight(1)
        Column() {
          CouliButton({
            text: this.t(ProductShareKeys.COPY_TEXT), variant: CouliButtonVariant.SECONDARY, fullWidth: true,
            disabled: !this.model.actionsEnabled, buttonId: 'share_copy_text', onTap: () => this.copyText()
          })
        }
        .layoutWeight(1)
      }
      .width('100%')
      CouliButton({
        text: this.t('share.review.title'), fullWidth: true, disabled: this.saving || !this.model.actionsEnabled,
        buttonId: 'share_system', onTap: () => this.config.controller.openReview()
      })
    }
    .width('100%')
    .padding({ left: CouliSpacing.space4, right: CouliSpacing.space4, top: CouliSpacing.space2,
      bottom: CouliSpacing.space2 })
    .backgroundColor(CouliColors.backgroundSurface)
    .border({ width: { top: 1 }, color: CouliColors.borderSubtle })
  }

  @Builder
  reviewImage(item: ShareViewerItem, index: number, total: number) {
    Column({ space: CouliSpacing.space2 }) {
      if (item.failed) {
        CouliButton({ text: this.t(ProductShareKeys.RETRY), buttonId: 'review_retry_' + index,
          accessibilityName: item.label + this.t(ProductShareKeys.RETRY), variant: CouliButtonVariant.TEXT,
          onTap: () => { this.loader?.retry(index); } })
      } else if (item.src.length > 0) {
        Image(item.src)
          .width('100%')
          .height(CouliSpacing.space16 * 3)
          .objectFit(ImageFit.Contain)
          .accessibilityText(item.label)
      } else {
        LoadingProgress().width(CouliSpacing.space6).height(CouliSpacing.space6)
      }
      Row({ space: CouliSpacing.space1 }) {
        Text(item.order.toString() + ' / ' + total)
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.brandEmphasis, CouliFontWeight.bold))
          .layoutWeight(1)
        CouliButton({ text: this.t('share.review.previous'), variant: CouliButtonVariant.TEXT,
          buttonSize: CouliButtonSize.COMPACT, buttonId: 'review_prev_' + index, disabled: item.order <= 1,
          accessibilityName: item.label + this.t('share.review.previous'),
          onTap: () => this.config.controller.moveReviewImage(index, -1) })
        CouliButton({ text: this.t('share.review.next'), variant: CouliButtonVariant.TEXT,
          buttonSize: CouliButtonSize.COMPACT, buttonId: 'review_next_' + index, disabled: item.order >= total,
          accessibilityName: item.label + this.t('share.review.next'),
          onTap: () => this.config.controller.moveReviewImage(index, 1) })
      }
      .width('100%')
    }
    .padding(CouliSpacing.space3)
    .backgroundColor(CouliColors.backgroundSurface)
    .borderRadius(CouliRadius.card)
  }

  @Builder
  recipientPanel() {
    Row() {
      Text(this.t('share.review.title'))
        .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary, CouliFontWeight.bold))
        .layoutWeight(1)
      CouliButton({ text: this.t('share.review.close'), buttonId: 'review_close',
        variant: CouliButtonVariant.TEXT, buttonSize: CouliButtonSize.COMPACT,
        onTap: () => this.config.controller.cancelReview() })
    }
    .padding(CouliSpacing.space3)
    .width('100%')
    Scroll() {
      Column({ space: CouliSpacing.space3 }) {
        Text(this.model.review?.text ?? '')
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary))
          .padding(CouliSpacing.space4)
          .width('100%')
          .backgroundColor(CouliColors.backgroundSurface)
          .borderRadius(CouliRadius.card)
        ForEach(this.model.review?.images ?? [], (index: number) => {
          this.reviewImage(this.model.viewerItems[index], index, this.model.review?.images.length ?? 0)
        }, (index: number) => index.toString() + ':' + this.model.viewerItems[index].order + ':' +
          this.model.viewerItems[index].failed + ':' + this.model.viewerItems[index].src.length)
      }
      .width('100%')
      .padding(CouliSpacing.space4)
      .constraintSize({ maxWidth: CouliLayout.maxContentWidth })
    }
    .layoutWeight(1)
    .align(Alignment.Top)
    Column({ space: CouliSpacing.space1 }) {
      if (!this.model.reviewReady) {
        Text(this.t('share.review.wait'))
          .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
      }
      CouliButton({ text: this.t(this.model.review?.textOnly ? 'share.review.text' : 'share.review.confirm'),
        fullWidth: true, disabled: !this.model.reviewReady, buttonId: 'share_confirm',
        onTap: () => {
          if (this.model.review !== null) {
            this.confirmRecipient(this.model.review);
          }
        } })
    }
    .width('100%')
    .padding(CouliSpacing.space3)
    .backgroundColor(CouliColors.backgroundSurface)
  }

  @Builder
  viewer() {
    ShareImageViewer({
      items: this.model.viewerItems,
      index: this.model.previewIndex,
      positionText: this.model.positionText,
      positionA11y: this.model.positionA11y,
      closeText: this.t(ProductShareKeys.VIEWER_CLOSE),
      failedText: this.t(ProductShareKeys.IMAGE_FAILED),
      retryText: this.t(ProductShareKeys.RETRY),
      orderHint: this.model.viewerOrderHint,
      saveText: this.config.onSave === null ? '' :
        this.t(this.saving ? ProductShareKeys.SAVING : ProductShareKeys.SAVE_ONE),
      saveEnabled: !this.saving && this.model.actionsEnabled,
      onSave: (index: number) => {
        this.saveImages([index], true);
      },
      onClose: () => this.config.controller.closePreview(),
      onIndexChange: (index: number) => this.config.controller.previewMoved(index),
      onToggle: () => {
        this.config.controller.togglePreviewImage();
      },
      onRetry: (index: number) => {
        this.loader?.retry(index);
      }
    })
  }

  @Builder
  content() {
    Scroll() {
      Column({ space: CouliSpacing.space3 }) {
        if (this.model.estText.length > 0) {
          this.estBar()
        }
        this.summaryCard()
        this.imagesCard()
        this.copyCard()
        this.tokenCard()
        this.ruleNote()
        CouliButton({
          text: this.t('share.hub.orders'), variant: CouliButtonVariant.SECONDARY, fullWidth: true,
          buttonId: 'share_orders', disabled: !this.model.actionsEnabled, onTap: () => this.config.onOrders()
        })
      }
      .padding(CouliSpacing.space4)
      .width('100%')
      .constraintSize({ maxWidth: CouliLayout.maxContentWidth })
    }
    .layoutWeight(1)
    .align(Alignment.Top)
    .id('share_scroll')
    this.bottomBar()
  }

  build() {
    Column() {
      if (this.model.phase === SharePhase.LOADING) {
        this.loadingState()
      } else if (this.model.phase === SharePhase.ERROR) {
        this.errorState()
      } else if (this.model.review !== null) {
        this.recipientPanel()
      } else {
        this.content()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(CouliColors.backgroundCanvas)
    .bindContentCover(this.model.previewOpen, this.viewer(), {
      modalTransition: ModalTransition.DEFAULT,
      onWillDismiss: (action: DismissContentCoverAction) => {
        // 系统返回关闭预览：回到原页面原滚动位置，选择、序号、已编辑文案都不变。
        this.config.controller.closePreview();
        action.dismiss();
      }
    })
  }
}
