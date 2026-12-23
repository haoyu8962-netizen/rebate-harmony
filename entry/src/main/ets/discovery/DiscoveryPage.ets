import {
  ApiClient, ApiClientSearchPort, ConfigStore, FavoriteEditor, ProductRef, MeLevel, RetryAfterGate, RouteDestination
} from 'core';
import {
  CouliDialog, CouliDialogOptions, CouliButton, CouliButtonSize, CouliButtonVariant, CouliColors, CouliFontWeight, CouliLayout, CouliRadius,
  CouliSpacing, CouliTextModifier, CouliTypography, ImagePlaceholder, ImagePlaceholderState, PlatformBadge,
  ProductCard, ProductCardMapper, ProductCardVariant
} from 'designsystem';
import { AppClientCore } from '../clientcore/AppClientCore';
import { ReadOnlyCardPresenter } from '../home/AppHome';
import { AppMe } from '../me/AppMe';
import { AppNetwork } from '../network/AppNetwork';
import { AppPrivacy } from '../privacy/AppPrivacy';
import { AppRouting } from '../routing/AppRouting';
import { AppFavorites } from './AppFavorites';
import { AppShare } from '../share/AppShare';
import { ShareChoice } from '../share/ShareChoices';
import { AppTrade } from '../trade/AppTrade';
import { AppUpdate } from '../update/AppUpdate';
import { DiscoveryItem, DiscoveryPageData, DiscoveryPlatforms, RankOption } from './DiscoveryData';
import { favoriteGate, rankGate } from './DiscoveryGates';
import { DiscoveryResult, DiscoverySource } from './DiscoverySource';
import { DiscoveryTexts } from './DiscoveryTexts';

/** B4-09 的原生承载页。不改变 since、登录、版本和平台前置条件，收藏写入仅由明确的管理操作触发，购买仍从详情发起。 */
@ComponentV2
export struct DiscoveryPage {
  @Param ranking: boolean = false;
  @Param param: Object = new RouteDestination('Favorites');
  @Local private data: DiscoveryPageData = new DiscoveryPageData();
  @Local private platforms: string[] = [];
  @Local private filter: string = '';
  @Local private busy: boolean = false;
  @Local private blocked: boolean = false;
  @Local private limited: boolean = false;
  @Local private message: string = '';
  @Local private revision: number = 0;
  private scroller: Scroller = new Scroller();
  private off: (() => void)[] = [];
  private source: DiscoverySource | null = null;
  private client: ApiClient | null = null;
  private account: string = '';
  private cycle: number = 0;
  private visible: boolean = false;
  private request: number = 0;
  private loadedAt: number = 0;
  @Local private initialized: boolean = false;
  @Local private managing: boolean = false;
  @Local private selected: string[] = [];
  @Local private writing: boolean = false;
  @Local private writeBlocked: boolean = false;
  @Local private shareEnabled: boolean = false;
  private editor: FavoriteEditor | null = null;
  private editorVersion: number = 0;
  private dismiss: (() => void) | null = null;

  private gate(): RetryAfterGate {
    return this.ranking ? rankGate : favoriteGate;
  }

  private configured(): string[] {
    return DiscoveryPlatforms.ranks(AppClientCore.shared.config?.value('features') ?? null);
  }

  private eligible(): boolean {
    return this.visible && this.client !== null && AppNetwork.client === this.client
      && AppMe.scopeKey() === this.account && AppNetwork.sessionIdentity().known
      && AppMe.level() !== MeLevel.BASIC && this.client.sessionScope() === 'full'
      && this.cycle === AppPrivacy.shared.consentCycle() && !AppUpdate.shared.belowMin
      && AppMe.routeAvailable(this.ranking ? 'HotRankList' : 'Favorites')
      && (this.ranking || AppMe.level() === MeLevel.MEMBER);
  }

  private permitted(platform: string): boolean {
    return this.eligible() && (this.ranking ? this.configured().includes(platform) : platform === '');
  }

  aboutToAppear(): void {
    this.client = AppNetwork.client;
    this.account = AppMe.scopeKey();
    this.cycle = AppPrivacy.shared.consentCycle();
    if (this.client !== null) {
      this.source = new DiscoverySource(new ApiClientSearchPort(this.client), this.gate(), (code: string): boolean =>
        this.permitted(code));
    }
    if (!this.ranking) {
      this.editor = AppFavorites.editorForSession();
      if (this.editor !== null) {
        this.editorVersion = this.editor.version;
        this.writeBlocked = this.editor.blocked;
        this.off.push(this.editor.subscribe((): void => {
          this.writeBlocked = this.editor?.blocked ?? true;
          this.revision++;
        }));
      }
      this.off.push(AppTrade.shared.overrides.subscribe((): void => this.sync()));
    }
    this.off.push(this.gate().subscribe((): void => {
      this.limited = this.gate().active;
    }));
    this.off.push(AppMe.shared.session.subscribe((): void => this.sync()));
    const store: ConfigStore | null = AppClientCore.shared.config;
    if (store !== null) {
      this.off.push(store.subscribe((): void => this.sync()));
    }
  }

  private discard(): void {
    this.stopManagement();
    this.writing = false;
    this.request++;
    this.source?.cancel();
    this.data = new DiscoveryPageData();
    this.busy = false;
    this.platforms = [];
    this.filter = '';
    this.message = '';
    this.loadedAt = 0;
    this.initialized = false;
    this.revision++;
  }

  private sync(): void {
    if (!this.visible) {
      if (this.account !== AppMe.scopeKey() || this.cycle !== AppPrivacy.shared.consentCycle()) {
        this.discard();
      }
      return;
    }
    this.limited = this.gate().active;
    this.blocked = !this.eligible();
    this.shareEnabled = !this.ranking && !this.blocked && AppShare.shared.available() && AppMe.promoRoute('ShareHub');
    if (this.blocked) {
      this.discard();
      return;
    }
    this.platforms = this.ranking ? this.configured() : [];
    if (this.ranking && this.platforms.length === 0) {
      this.discard();
      return;
    }
    if (!this.initialized) {
      const requested: Object | undefined = this.param instanceof RouteDestination ?
        (this.param as RouteDestination).params['platform'] : undefined;
      if (this.ranking && typeof requested === 'string' && !this.platforms.includes(requested)) {
        this.message = this.t('discovery.unavailable');
        return;
      }
      this.reset(this.ranking ? (typeof requested === 'string' ? requested : this.platforms[0]) : '');
    } else if (this.ranking && !this.platforms.includes(this.data.platform)) {
      this.discard();
      this.platforms = this.configured();
      this.message = this.t('discovery.unavailable');
    }
  }

  private show(): void {
    this.visible = true;
    this.sync();
    if (this.editor !== null && this.editorVersion !== this.editor.version && !this.blocked && !this.writing) {
      this.editorVersion = this.editor.version;
      this.reset('');
      return;
    }
    // 只保留同一会话短暂进入详情再返回的已加载位置。重新核对过期报价，不持久化清单。
    if (this.initialized && !this.busy && this.loadedAt > 0 && Date.now() - this.loadedAt > 300000) {
      this.reset(this.data.platform, this.data.category);
    } else if (this.initialized && !this.busy && !this.message && !this.loadedAt) {
      this.fetch();
    }
  }

  private hide(): void {
    this.stopManagement();
    this.visible = false;
    this.request++;
    this.source?.cancel();
    this.busy = false;
  }

  private leave(): void {
    this.hide();
    this.discard();
    for (const off of this.off) {
      off();
    }
    this.off = [];
    this.source = null;
    this.client = null;
  }

  private reset(platform: string, category: string = ''): void {
    if (this.writing) {
      return;
    }
    this.stopManagement();
    if (!this.permitted(platform) || (category !== '' && (platform !== this.data.platform
      || !this.data.categories.some(c => c.id === category)))) {
      return;
    }
    this.request++;
    this.source?.cancel();
    this.initialized = true;
    this.data = new DiscoveryPageData(platform, category);
    this.revision++;
    this.message = '';
    this.busy = false;
    this.loadedAt = 0;
    this.filter = '';
    this.scroller.scrollEdge(Edge.Top);
    this.fetch();
  }

  private async fetch(): Promise<void> {
    if (!this.source || !this.initialized || !this.permitted(this.data.platform) || this.busy || this.writing
      || (this.loadedAt > 0 && this.data.next === null)) {
      return;
    }
    this.busy = true;
    this.message = '';
    const sequence: number = ++this.request;
    const result: DiscoveryResult | null = await this.source.load(this.data);
    if (sequence !== this.request) {
      return;
    }
    this.busy = false;
    if (!result || !this.permitted(this.data.platform)) {
      this.discard();
      this.blocked = true;
      return;
    }
    if (result.data) {
      this.data = result.data;
      if (this.loadedAt === 0) {
        this.loadedAt = Date.now();
      }
      return;
    }
    if (result.restart) {
      this.data = new DiscoveryPageData(this.data.platform);
      this.loadedAt = 0;
      this.filter = '';
      this.revision++;
    }
    const note: string = result.message === 'error.50304.rank_unavailable'
      ? DiscoveryTexts.format(result.message, 'platform_name', this.t('platform.' + this.data.platform)) : this.t(result.message);
    this.message = note + (result.trace ? ' · ' + result.trace : '');
  }

  private open(row: DiscoveryItem): void {
    if (this.managing) {
      this.toggleItem(row);
      return;
    }
    if (!this.permitted(this.data.platform) || !this.rows().includes(row)) {
      return;
    }
    const params: Record<string, Object> | null = row.detail();
    if (params !== null) {
      AppRouting.shared.openInApp('ProductDetail', params);
    }
  }

  private t(key: string): string {
    return DiscoveryTexts.text(key);
  }

  private rows(): DiscoveryItem[] {
    if (this.ranking) {
      return this.data.rows;
    }
    return this.data.rows.filter((r: DiscoveryItem): boolean => !r.noRebate
      && (!this.filter || (this.filter === 'invalid' ? r.invalid : r.platform === this.filter))
      && this.retained(r));
  }

  private retained(row: DiscoveryItem): boolean {
    return this.editor?.state(new ProductRef(row.platform, row.key), true) ?? true;
  }

  private noRebate(): DiscoveryItem[] {
    return this.data.rows.filter((row: DiscoveryItem): boolean => row.noRebate && this.retained(row));
  }

  private stopManagement(): void {
    const close = this.dismiss;
    this.dismiss = null;
    close?.();
    this.managing = false;
    this.selected = [];
  }

  private toggleItem(row: DiscoveryItem): void {
    if (!this.managing || this.writing || !this.eligible() || !this.rows().includes(row)) {
      return;
    }
    this.selected = this.selected.includes(row.id) ? this.selected.filter((key: string): boolean => key !== row.id)
      : this.selected.concat([row.id]);
  }

  private allSelected(): boolean {
    const current = this.rows();
    return current.length > 0 && current.every((row: DiscoveryItem): boolean => this.selected.includes(row.id));
  }

  private toggleAll(): void {
    if (!this.eligible() || this.writing || !this.managing) {
      return;
    }
    this.selected = this.allSelected() ? [] : this.rows().map((row: DiscoveryItem): string => row.id);
  }

  private confirmDelete(clear: boolean): void {
    if (!this.eligible() || this.busy || this.ranking || this.writing || this.editor === null || this.editor.blocked
      || this.dismiss !== null || (!clear && !this.managing)) {
      return;
    }
    const rows = clear ? this.noRebate() :
      this.rows().filter((row: DiscoveryItem): boolean => this.selected.includes(row.id));
    if (!rows.length) {
      return;
    }
    const snapshot = this.data;
    const editor = this.editor;
    const version = editor.version;
    const options = new CouliDialogOptions();
    options.title = DiscoveryTexts.format(clear ? 'favorites.clear_confirm' : 'favorites.delete_confirm',
      'n', String(rows.length));
    options.message = this.t('favorites.delete_note');
    options.primaryText = this.t(clear ? 'favorites.no_rebate.clear' : 'favorites.delete');
    options.secondaryText = this.t('favorites.cancel');
    options.dismissOnMask = false;
    options.backDismisses = true;
    options.returnFocusId = clear ? 'favorites_clear' : 'favorites_delete';
    options.onPrimary = (): void => {
      this.dismiss = null;
      if (this.eligible() && this.data === snapshot && editor === this.editor && editor.version === version
        && !editor.blocked && !this.writing && !this.busy && (clear || this.managing)) {
        this.remove(rows, editor, snapshot);
      }
    };
    options.onSecondary = (): void => {
      this.dismiss = null;
    };
    options.onDismissed = (): void => {
      this.dismiss = null;
    };
    this.dismiss = CouliDialog.open(this.getUIContext(), options);
  }

  private async remove(rows: DiscoveryItem[], editor: FavoriteEditor, snapshot: DiscoveryPageData): Promise<void> {
    const refs = rows.map((row: DiscoveryItem): ProductRef => new ProductRef(row.platform, row.key));
    const permit = (): boolean => this.eligible() && this.data === snapshot && editor === this.editor;
    const start = editor.version;
    this.writing = true;
    const error = refs.length === 1 ? await editor.set(refs[0], false, permit) : await editor.removeAll(refs, permit);
    this.writing = false;
    if (!permit()) {
      return;
    }
    this.editorVersion = editor.version;
    this.revision++;
    if (error) {
      this.selected = this.rows().filter((row: DiscoveryItem): boolean => this.selected.includes(row.id))
        .map((row: DiscoveryItem): string => row.id);
      AppMe.shared.toast(this.t(start === editor.version ? error : 'favorites.partial'));
      return;
    }
    this.stopManagement();
    AppMe.shared.toast(this.t('favorite.removed'));
    this.reset('');
  }

  private canShare(row: DiscoveryItem): boolean {
    return this.shareEnabled && !this.managing && !this.writing && !this.ranking && this.eligible()
      && this.rows().includes(row) && ShareChoice.from(row.card, true) !== null
      && AppTrade.shared.platformStatus(row.platform) === 'on' && AppMe.promoRoute('ShareHub');
  }

  private share(row: DiscoveryItem): void {
    const choice = ShareChoice.from(row.card, true);
    if (choice !== null && this.canShare(row)) {
      AppShare.shared.openChoice(choice);
    }
  }

  private choices(): RankOption[] {
    const out: RankOption[] = [new RankOption('', this.t('discovery.all'))];
    if (this.ranking) {
      return out.concat(this.data.categories);
    }
    for (const row of this.data.rows) {
      if (row.noRebate || !this.retained(row)) {
        continue;
      }
      if (!out.some(c => c.id === row.platform)) {
        out.push(new RankOption(row.platform, this.t('platform.' + row.platform)));
      }
    }
    if (this.data.rows.some(row => row.invalid)) {
      out.push(new RankOption('invalid', this.t('discovery.invalid')));
    }
    return out;
  }

  private sales(row: DiscoveryItem): string {
    return DiscoveryTexts.format(row.platform === 'taobao' ? 'rank.sales.tb' : 'rank.sales.neutral', 'sales', row.sales);
  }

  @Builder
  note(value: string) {
    Text(value)
      .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
  }

  @Builder
  selector(options: RankOption[], current: string, platform: boolean) {
    Scroll() {
      Row({ space: CouliSpacing.space2 }) {
        ForEach(options, (item: RankOption, index: number) => {
          CouliButton({ text: item.label, buttonId: (platform ? 'rank_platform_' : 'discovery_filter_') + index.toString(),
            buttonSize: CouliButtonSize.COMPACT, disabled: this.limited,
            variant: current === item.id ? CouliButtonVariant.PRIMARY : CouliButtonVariant.TEXT,
            onTap: () => {
              if (this.limited || this.writing || !this.eligible() || current === item.id) {
                return;
              }
              if (platform) {
                this.reset(item.id);
              } else if (this.ranking) {
                this.reset(this.data.platform, item.id);
              } else {
                this.selected = [];
                this.filter = item.id;
                this.scroller.scrollEdge(Edge.Top);
              }
            } })
        }, (item: RankOption) => JSON.stringify([item.id, item.label, current]))
      }
    }
    .width('100%')
    .align(Alignment.Start)
    .scrollBar(BarState.Off)
    .scrollable(ScrollDirection.Horizontal)
  }

  private rankChoices(): RankOption[] {
    return this.platforms.map((code: string) => new RankOption(code, this.t('platform.' + code)));
  }

  @Builder
  invalidCard(row: DiscoveryItem) {
    Row({ space: CouliSpacing.space3 }) {
      ImagePlaceholder({ imageHeight: CouliSpacing.space16, imageWidth: CouliSpacing.space16,
        state: row.image ? ImagePlaceholderState.SUCCESS : ImagePlaceholderState.ERROR, source: row.image || undefined })
      Column({ space: CouliSpacing.space1 }) {
        PlatformBadge({ platform: row.platform, label: this.t('platform.' + row.platform) })
        Text(row.title || this.t('discovery.fallback'))
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textSecondary))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        this.note(this.t('favorite.invalid_desc'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .accessibilityGroup(true)
    .backgroundColor(CouliColors.backgroundSurface)
    .padding(CouliSpacing.space4)
    .borderRadius(CouliRadius.card)
  }

  @Builder
  favoriteRow(row: DiscoveryItem) {
    Row({ space: CouliSpacing.space2 }) {
      if (this.managing) {
        Checkbox({ name: 'favorite_' + row.id })
          .select(this.selected.includes(row.id))
          .selectedColor(CouliColors.brandPrimary)
          .enabled(!this.writing)
          .accessibilityText(row.title || this.t('favorite.invalid'))
          .onChange((checked: boolean) => {
            if (checked !== this.selected.includes(row.id)) {
              this.toggleItem(row);
            }
          })
      }
      Column({ space: CouliSpacing.space1 }) {
        this.item(row)
        if (this.canShare(row)) {
          CouliButton({ text: this.t('favorites.share'), buttonId: 'favorite_share_' + row.id,
            variant: CouliButtonVariant.TEXT, buttonSize: CouliButtonSize.COMPACT,
            onTap: () => this.share(row) })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
  }

  @Builder
  managementBar() {
    Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, justifyContent: FlexAlign.SpaceBetween }) {
      CouliButton({ text: this.t(this.allSelected() ? 'favorites.unselect' : 'favorites.select_all'),
        buttonId: 'favorites_all', disabled: this.writing || !this.rows().length,
        variant: CouliButtonVariant.TEXT, onTap: () => this.toggleAll() })
      CouliButton({ text: DiscoveryTexts.format('favorites.delete_n', 'n', String(this.selected.length)),
        buttonId: 'favorites_delete', loading: this.writing, fullWidth: false,
        disabled: this.writeBlocked || this.busy || !this.selected.length || this.writing,
        onTap: () => this.confirmDelete(false) })
    }
    .padding({ left: CouliSpacing.space4, right: CouliSpacing.space4, bottom: CouliSpacing.space2 })
    .backgroundColor(CouliColors.backgroundSurface)
  }

  @Builder
  item(row: DiscoveryItem) {
    if (row.card === null) {
      this.invalidCard(row)
    } else {
      Column({ space: CouliSpacing.space2 }) {
        if (row.rank > 0) {
          Row({ space: CouliSpacing.space2 }) {
            Text('#' + row.rank.toString())
              .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.brandEmphasis, CouliFontWeight.bold))
            if (row.sales) {
              this.note(this.sales(row))
            }
          }
          .width('100%')
        }
        if (row.detail() !== null) {
          Row() {
            ProductCard({ data: ReadOnlyCardPresenter.shared.productCard(row.card as Record<string, Object>),
              variant: ProductCardVariant.LIST, readOnlyList: true })
          }
          .width('100%')
          .focusable(true)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(row.title || this.t('discovery.fallback'))
          .clickEffect({ level: ClickEffectLevel.LIGHT })
          .onClick(() => this.open(row))
        } else {
          ProductCard({ data: ReadOnlyCardPresenter.shared.productCard(row.card as Record<string, Object>),
            variant: ProductCardVariant.LIST, readOnlyList: true })
        }
        if (ProductCardMapper.stale(row.card as Record<string, Object>)) {
          this.note(this.t('card.price_stale'))
        }
        if (row.detail() === null) {
          this.note(this.t(row.card['availability'] === 'off_shelf' ? 'error.30141' : 'discovery.unavailable_item'))
        } else if (row.card['rebate_basis'] === 'no_rebate') {
          this.note(this.t('discovery.no_rebate'))
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  footer() {
    Column({ space: CouliSpacing.space2 }) {
      if (this.busy) {
        if (this.data.rows.length === 0) {
          LoadingProgress()
            .width(CouliSpacing.space6)
            .height(CouliSpacing.space6)
            .accessibilityLevel('no')
        }
        this.note(this.t('search.loading'))
      } else if (this.message || this.limited) {
        this.note(this.message || this.t('error.42901'))
        if (this.message) {
          CouliButton({ text: this.t('discovery.retry'), disabled: this.limited, buttonId: 'discovery_retry',
            onTap: () => this.fetch() })
        }
      } else {
        if (!this.ranking && !this.rows().length && !this.noRebate().length && !this.filter && this.data.next === null) {
          this.note(this.t('favorites.empty'))
          this.note(this.t('favorites.empty_hint'))
          CouliButton({ text: this.t('favorites.go_home'), buttonId: 'favorites_home',
            onTap: () => AppRouting.shared.openInApp('Home') })
        } else if (this.rows().length === 0 && (this.ranking || this.filter || !this.noRebate().length)) {
          this.note(this.t(this.ranking ? 'discovery.empty' : this.filter ? 'discovery.filtered' : 'favorites.empty'))
        }
        if (this.data.next !== null) {
          CouliButton({ text: this.t('search.load_more'), buttonId: 'discovery_more',
            variant: CouliButtonVariant.SECONDARY, onTap: () => this.fetch() })
        } else if (this.data.rows.length > 0 && this.rows().length > 0) {
          this.note(this.t('discovery.end'))
        }
      }
    }
    .width('100%')
    .padding(CouliSpacing.space4)
  }

  build() {
    NavDestination() {
      Column({ space: CouliSpacing.space2 }) {
        if (this.blocked) {
          this.note(this.t('discovery.blocked'))
        } else if (this.ranking && !this.platforms.length) {
          this.note(this.t('discovery.unavailable'))
        } else {
          if (this.ranking) {
            this.selector(this.rankChoices(), this.data.platform, true)
          }
          if (this.initialized) {
            if (this.choices().length > 1) {
              this.selector(this.choices(), this.ranking ? this.data.category : this.filter, false)
            }
            Row({ space: CouliSpacing.space2 }) {
              if (this.ranking) {
                Text(this.t('rank.notice'))
                  .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
                  .layoutWeight(1)
              } else {
                if (this.editor !== null && (this.rows().length > 0 || this.managing)) {
                  CouliButton({ text: this.t(this.managing ? 'favorites.done' : 'favorites.manage'),
                    buttonId: 'favorites_manage', disabled: this.writing || this.busy,
                    variant: CouliButtonVariant.TEXT, buttonSize: CouliButtonSize.COMPACT,
                    onTap: () => {
                      if (this.managing) {
                        this.stopManagement();
                      } else if (this.eligible() && !this.writing) {
                        this.managing = true;
                      }
                    } })
                }
                Blank()
              }
              CouliButton({ text: this.t('discovery.updated'), buttonId: 'discovery_refresh',
                disabled: this.limited || this.busy || this.writing || this.managing,
                variant: CouliButtonVariant.TEXT, buttonSize: CouliButtonSize.COMPACT,
                onTap: () => this.reset(this.data.platform, this.data.category) })
            }
            .width('100%')
            List({ scroller: this.scroller, space: CouliSpacing.space3 }) {
              if (!this.ranking && this.noRebate().length > 0) {
                ListItem() {
                  Column({ space: CouliSpacing.space1 }) {
                    this.note(DiscoveryTexts.format('favorites.no_rebate.notice', 'count', String(this.noRebate().length)))
                    CouliButton({ text: this.t('favorites.no_rebate.clear'), buttonId: 'favorites_clear',
                      variant: CouliButtonVariant.TEXT, disabled: this.busy || this.writing || this.writeBlocked
                        || this.managing || this.editor === null, onTap: () => this.confirmDelete(true) })
                  }
                  .width('100%')
                }
              }
              ForEach(this.rows(), (row: DiscoveryItem) => {
                ListItem() {
                  if (this.ranking) {
                    this.item(row)
                  } else {
                    this.favoriteRow(row)
                  }
                }
              }, (row: DiscoveryItem) => JSON.stringify([this.revision, row.rank, row.platform, row.key]))
              ListItem() {
                this.footer()
              }
            }
            .width('100%')
            .layoutWeight(1)
            if (this.managing) {
              this.managementBar()
            }
          } else if (this.message) {
            this.note(this.message)
          }
        }
      }
      .constraintSize({ maxWidth: CouliLayout.maxContentWidth })
      .padding(CouliSpacing.space4)
      .height('100%')
      .width('100%')
    }
    .title(this.t(this.ranking ? 'discovery.rank' : 'discovery.favorites'))
    .backgroundColor(CouliColors.backgroundCanvas)
    .onBackPressed((): boolean => AppPrivacy.shared.blocksBack)
    .onShown((): void => this.show())
    .onHidden((): void => this.hide())
    .onWillDisappear((): void => this.leave())
  }
}
