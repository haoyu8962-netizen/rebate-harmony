import { CodePoints } from 'core';
import {
  ApiClient, ApiOutcome, ApiRequest, ApiResult, ClipboardController, ClipboardPageMark, ClipboardRules, ConfigStore, disableMillisOf,
  ErrorActionMapper, SessionState
} from 'core';
import {
  CouliFocus, CouliFontScale, CouliIcon, CouliInteraction, CouliShadow,
  CouliButton, CouliButtonSize, CouliButtonVariant, CouliColors, CouliFontWeight, CouliLayout, CouliPasteButton,
  CouliRadius, CouliSpacing, CouliTextField, CouliTextModifier, CouliTypography, ImagePlaceholder, ImagePlaceholderState, PlatformBadge,
  PriceTag, PriceTagSize, ProductCardData
} from 'designsystem';
import { AppClientCore } from '../clientcore/AppClientCore';
import { AppClipboard, ClipboardCardRow, ClipboardUiModel } from '../clipboard/AppClipboard';
import { LookupEntry } from '../clipboard/ClipboardViews';
import { favoriteGate } from '../discovery/DiscoveryGates';
import { AppLogin } from '../login/AppLogin';
import { AppMe } from '../me/AppMe';
import { AppNetwork } from '../network/AppNetwork';
import { AppPrivacy } from '../privacy/AppPrivacy';
import { AppRouting } from '../routing/AppRouting';
import { AppTrade } from '../trade/AppTrade';
import { AppShare } from './AppShare';
import { ShareChoice, ShareFavorites } from './ShareChoices';
import { ReadOnlyCardPresenter } from '../home/AppHome';
import { ShareDraftTexts } from './ShareDraftTexts';

const HUB: string = ClipboardController.SHARE_HUB;
const MAX_INPUT: number = 800;


/** 可见时按登录归属拉取，离页作废结果；明确选择后点生成才打开 ProductShare。 */
@ComponentV2
export struct AppShareHubPage {
  @Local fontScale: CouliFontScale = CouliFontScale.shared();
  @Local cardWidth: number = 0;
  @Local clipboard: ClipboardUiModel = AppClipboard.shared.uiModel;
  @Local allowed: boolean = false;
  @Local draft: string = '';
  @Local message: string = '';
  @Local rulesOpen: boolean = false;
  @Local favorites: ShareFavorites = new ShareFavorites();
  @Local platforms: string[] = [];
  @Local selected: string = '';
  @Local filter: string = '';
  @Local picked: ShareChoice | null = null;
  @Local loading: boolean = false;
  @Local failed: boolean = false;
  @Local throttled: boolean = false;
  @Local reading: boolean = false;
  @Local earnings: boolean = false;
  @Local invite: boolean = false;
  @Local private openPlatforms: string[] = [];
  private owner: string = '';
  private visible: boolean = false;
  private page: number = 0;
  private mark: ClipboardPageMark | null = null;
  private pasteSequence: number = 0;
  private active: (() => boolean) | null = null;
  private client: ApiClient | null = null;
  private off: (() => void)[] = [];

  aboutToAppear(): void {
    CouliFontScale.attach(this.getUIContext());
    this.owner = AppMe.scopeKey();
    this.page = AppClipboard.shared.pageInstance();
    this.off.push(AppMe.shared.session.subscribe((): void => this.refresh()));
    this.off.push(favoriteGate.subscribe((): void => {
      this.throttled = favoriteGate.active;
    }));
    this.off.push(AppTrade.shared.overrides.subscribe((): void => this.refresh()));
    const store: ConfigStore | null = AppClientCore.shared.config;
    if (store !== null) {
      this.off.push(store.subscribe((): void => this.refresh()));
    }
  }

  private eligible(): boolean {
    return this.visible && this.owner.length > 0 && this.owner === AppMe.scopeKey()
      && AppLogin.shared.sessionState() === SessionState.PHONE_BOUND && AppMe.promoRoute(HUB)
      && AppShare.shared.available();
  }

  private refresh(): void {
    const previouslyAllowed: boolean = this.allowed;
    this.allowed = this.eligible();
    this.earnings = this.allowed && AppMe.promoRoute('Earnings');
    this.invite = this.allowed && AppMe.promoRoute('InviteShare');
    this.throttled = favoriteGate.active;
    if (!this.allowed) {
      this.filter = '';
      this.picked = null;
      if (previouslyAllowed) {
        this.clear();
      }
      this.stopLoading();
      this.favorites = new ShareFavorites();
      this.platforms = [];
      return;
    }
    this.openPlatforms = this.platformsNow();
    this.updatePlatforms();
    if (!previouslyAllowed) {
      this.loadFavorites();
    }
  }

  private shown(): void {
    this.visible = true;
    this.mark = AppClipboard.shared.pageShown(this.page);
    this.refresh();
    if (!this.allowed && this.owner === AppMe.scopeKey() && AppMe.account() !== null && AppMe.sessionFull()
      && AppMe.shared.session.snapshotFor(AppMe.account()) === null) {
      AppMe.shared.tab().load();
    }
  }

  private hidden(): void {
    this.visible = false;
    this.pasteSequence++;
    this.reading = false;
    this.stopLoading();
    AppClipboard.shared.pageLeft(this.mark);
    this.mark = null;
    this.filter = '';
    this.picked = null;
    this.draft = '';
    this.message = '';
    this.favorites = new ShareFavorites();
    this.platforms = [];
    this.selected = '';
    this.allowed = false;
  }

  private leave(): void {
    this.hidden();
    for (const off of this.off) {
      off();
    }
    this.off = [];
  }

  private stopLoading(): void {
    const owner: (() => boolean) | null = this.active;
    this.active = null;
    this.loading = false;
    if (owner !== null) {
      this.client?.cancelOwned(owner);
    }
    this.client = null;
  }

  private async loadFavorites(): Promise<void> {
    const client: ApiClient | null = AppNetwork.client;
    if (this.loading || favoriteGate.active || client === null || !this.eligible()) {
      return;
    }
    this.loading = true;
    this.failed = false;
    const cursor: string | null = this.favorites.cursor;
    const request: ApiRequest = new ApiRequest('listFavorites', {}, cursor === null ? '' : 'cursor=' + encodeURIComponent(cursor));
    const owner: () => boolean = (): boolean => this.active === owner && AppNetwork.client === client && this.eligible();
    this.active = owner;
    this.client = client;
    request.owner = owner;
    request.sendAllowed = favoriteGate.sendAllowed;
    try {
      const result: ApiResult = await client.request(request);
      if (!owner()) {
        return;
      }
      if (result.code === 42901) {
        const wait: number = disableMillisOf(result);
        favoriteGate.start(wait > 0 ? wait : ErrorActionMapper.DEFAULT_RETRY_AFTER_MILLIS);
      }
      if (result.code === 20001 && cursor !== null) {
        this.favorites = new ShareFavorites();
        this.updatePlatforms();
      }
      const next: ShareFavorites | null = result.outcome === ApiOutcome.SUCCESS && result.code === 0
        ? this.favorites.append(result.data) : null;
      this.failed = next === null;
      if (next !== null) {
        this.favorites = next;
        this.updatePlatforms();
      }
    } catch (e) {
      if (owner()) {
        this.failed = true;
      }
    } finally {
      if (this.active === owner) {
        this.active = null;
        this.client = null;
        this.loading = false;
      }
    }
  }

  private updatePlatforms(): void {
    const platforms: string[] = [];
    for (const item of this.favorites.choices) {
      if (this.platformOn(item) && platforms.indexOf(item.platform) < 0) {
        platforms.push(item.platform);
      }
    }
    this.platforms = platforms;
    if (this.picked !== null && !this.canChoose(this.picked)) {
      this.picked = null;
    }
    if (platforms.indexOf(this.selected) < 0) {
      this.selected = '';
    }
  }

  private platformsNow(): string[] {
    return ShareChoice.enabledPlatforms(AppClientCore.shared.config?.value('features') ?? null,
      (code: string): string => AppTrade.shared.platformStatus(code));
  }

  /** 识别行只列出实际允许粘贴的平台，收藏可用不等于链接或口令可用。 */
  private pastePlatforms(): string[] {
    const rules: ClipboardRules | null = AppClipboard.shared.controller?.rules() ?? null;
    if (rules === null) {
      return [];
    }
    return ClipboardRules.PLATFORMS.filter((code: string): boolean => this.openPlatforms.indexOf(code) >= 0 &&
      ((rules.platforms.indexOf(code) >= 0 && rules.hostRules.some(host => host.platform === code)) ||
        (code === ClipboardRules.PLATFORM_TAOBAO && rules.tpwdActive)));
  }

  private platformOn(choice: ShareChoice): boolean {
    return this.openPlatforms.indexOf(choice.platform) >= 0;
  }

  private filtered(): ShareChoice[] {
    return this.favorites.choices.filter((choice: ShareChoice): boolean =>
      this.platforms.indexOf(choice.platform) >= 0 && (!this.selected || this.selected === choice.platform)
      && choice.matchesTitle(this.filter));
  }

  private clear(): void {
    this.edit('');
  }

  private edit(text: string): void {
    this.picked = null;
    this.pasteSequence++;
    this.reading = false;
    AppClipboard.shared.controller?.editLookup(HUB);
    const long: boolean = CodePoints.split(text).length > MAX_INPUT;
    this.draft = long ? '' : text;
    this.message = long ? this.t('share.hub.long') : LookupEntry.lookupHint(text);
  }

  private async paste(success: boolean): Promise<void> {
    if (!success || !this.eligible() || this.clipboard.resultActionsDisabled() || this.reading
      || !AppClipboard.shared.controller?.pasteAllowed(false)) {
      return;
    }
    const seq: number = ++this.pasteSequence;
    this.picked = null;
    this.reading = true;
    try {
      const value: string | null = await AppClipboard.shared.readAfterPasteButton(success);
      if (this.eligible() && seq === this.pasteSequence && AppClipboard.shared.controller?.pasteAllowed(false)) {
        this.edit(value ?? '');
      }
    } catch (e) {
      if (this.eligible() && seq === this.pasteSequence) {
        this.message = this.t('error.30132');
      }
    } finally {
      if (seq === this.pasteSequence) {
        this.reading = false;
      }
    }
  }

  private parse(): void {
    if (this.eligible() && !this.reading && this.draft.trim().length > 0) {
      this.picked = null;
      AppClipboard.shared.controller?.submitLookup(this.draft, (_query: string): void => this.find(), HUB);
    }
  }

  private find(): void {
    if (this.eligible()) {
      AppRouting.shared.openInApp('Search', {});
    }
  }

  private canChoose(choice: ShareChoice): boolean {
    if (!this.eligible() || this.platformsNow().indexOf(choice.platform) < 0
      || ShareChoice.from(choice.card, choice.favorite) === null) {
      return false;
    }
    if (choice.favorite) {
      return this.filtered().indexOf(choice) >= 0;
    }
    return this.clipboard.sheetFor(HUB) && !this.clipboard.resultActionsDisabled()
      && this.clipboard.rows.some((row: ClipboardCardRow): boolean => row.row.card === choice.card);
  }

  private choose(choice: ShareChoice): void {
    this.picked = this.picked?.card !== choice.card && this.canChoose(choice) ? choice : null;
  }

  private generate(): void {
    const choice: ShareChoice | null = this.picked;
    this.picked = null;
    if (choice !== null && this.canChoose(choice)) {
      AppShare.shared.openChoice(choice);
    }
  }

  private t(key: string): string {
    return ShareDraftTexts.text(key);
  }

  private go(route: string): void {
    if (!this.eligible()) {
      return;
    }
    const params: Record<string, Object> = {};
    if (route === 'OrderList') {
      params['scope'] = 'share';
    } else if (!AppMe.promoRoute(route)) {
      return;
    }
    AppRouting.shared.openInApp(route, params);
  }

  @Builder
  heading(key: string) {
    Text(this.t(key))
      .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary, CouliFontWeight.semibold))
      .accessibilityRole(AccessibilityRoleType.TITLE_BAR)
  }

  @Builder
  note(text: string) {
    Text(text)
      .width('100%')
      .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
  }

  @Builder
  bannerLink(key: string, icon: string, id: string, route: string) {
    Row({ space: CouliSpacing.space1 }) {
      CouliIcon({ name: icon, iconSize: 16, color: CouliColors.brandEmphasis })
      Text(this.t(key))
        .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.brandEmphasis,
          CouliFontWeight.semibold))
    }
    .id(id)
    .constraintSize({ minHeight: CouliInteraction.minTouchTarget })
    .padding({ left: CouliSpacing.space1, right: CouliSpacing.space1 })
    .accessibilityGroup(true)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.t(key))
    .focusable(true)
    .focusBox(CouliFocus.box)
    .clickEffect({ level: ClickEffectLevel.LIGHT })
    .onClick(() => this.go(route))
  }

  @Builder
  banner() {
    Column({ space: CouliSpacing.space1 }) {
      Row({ space: CouliSpacing.space1 }) {
        Column({ space: CouliSpacing.space1 }) {
          Text(this.t('share.hub.heading'))
            .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.brandEmphasis,
              CouliFontWeight.bold))
            .accessibilityRole(AccessibilityRoleType.TITLE_BAR)
          this.note(this.t('share_hub.rule_note'))
          CouliButton({
            text: this.t(this.rulesOpen ? 'share.hub.collapse' : 'share.hub.rules'), buttonId: 'share_hub_rules',
            buttonSize: CouliButtonSize.COMPACT, variant: CouliButtonVariant.TEXT, onTap: () => {
              this.rulesOpen = !this.rulesOpen;
            }
          })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        if (this.cardWidth >= 310 && this.fontScale.scale <= 1.3) {
          Image($r('app.media.share_airplane'))
            .width('29%')
            .aspectRatio(128 / 112)
            .objectFit(ImageFit.Contain)
            .draggable(false)
            .hitTestBehavior(HitTestMode.None)
            .accessibilityLevel('no')
        }
      }
      .width('100%')
      if (this.rulesOpen) {
        this.note(this.t('share.hub.steps'))
        this.note(this.t('share.hub.progress'))
      }
      Divider().color(CouliColors.brandEmphasis).opacity(0.18).accessibilityLevel('no')
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceAround, alignItems: ItemAlign.Center }) {
        this.bannerLink('share.hub.orders', 'orders', 'hub_orders', 'OrderList')
        if (this.earnings) {
          this.bannerLink('earnings.title', 'ledger', 'hub_earnings', 'Earnings')
        }
        if (this.invite) {
          this.bannerLink('me.grid.invite', 'user-plus', 'hub_invite', 'InviteShare')
        }
      }
      .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: CouliSpacing.space4, right: CouliSpacing.space4,
      top: CouliSpacing.space4, bottom: CouliSpacing.space1 })
    .linearGradient({ direction: GradientDirection.RightBottom, colors: [
      [CouliColors.brandSubtle, 0], [CouliColors.statusWarningBackground, 1]
    ] })
    .borderRadius(CouliRadius.panel)
    .shadow(CouliShadow.card)
    .onAreaChange((_old: Area, now: Area) => {
      this.cardWidth = now.width as number;
      CouliFontScale.refresh();
    })
  }

  @Builder
  choiceRow(choice: ShareChoice, card: ProductCardData, id: string) {
    Row({ space: CouliSpacing.space2 }) {
      ImagePlaceholder({
        imageWidth: CouliSpacing.space16, imageHeight: CouliSpacing.space16,
        state: card.imageUrl.length > 0 ? ImagePlaceholderState.SUCCESS : ImagePlaceholderState.ERROR,
        source: card.imageUrl.length > 0 ? card.imageUrl : undefined
      })
      Column({ space: CouliSpacing.space1 }) {
        PlatformBadge({ label: card.platformLabel, platform: card.platformCode })
        Text(card.title)
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (!card.priceUnavailable) {
          PriceTag({ content: card.price, tagSize: PriceTagSize.LIST, showSub: true })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      CouliButton({ text: this.t(this.picked?.card === choice.card ? 'share.hub.chosen' : 'share.hub.choose'),
        buttonSize: CouliButtonSize.COMPACT, buttonId: id,
        variant: this.picked?.card === choice.card ? CouliButtonVariant.PRIMARY : CouliButtonVariant.SECONDARY,
        accessibilityName: this.t(this.picked?.card === choice.card ? 'share.hub.chosen' : 'share.hub.choose') + ' ' + card.title,
        disabled: !choice.favorite && this.clipboard.resultActionsDisabled(), onTap: () => this.choose(choice) })
    }
    .width('100%')
  }

  @Builder
  parsed(row: ClipboardCardRow, choice: ShareChoice | null) {
    if (choice !== null && row.data !== null && this.platformOn(choice)) {
      this.choiceRow(choice, row.data, 'share_match_' + row.key)
    } else {
      this.note(row.errorText.length > 0 ? row.errorText : this.t('share.hub.disabled'))
    }
  }

  @Builder
  inputCard() {
    Column({ space: CouliSpacing.space3 }) {
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, justifyContent: FlexAlign.SpaceBetween }) {
        this.heading('share.hub.input')
        if (this.draft.length > 0) {
          CouliButton({ text: this.t('share.hub.clear'), buttonId: 'hub_clear', variant: CouliButtonVariant.TEXT,
            buttonSize: CouliButtonSize.COMPACT, onTap: () => this.clear() })
        }
      }
      .width('100%')
      TextArea({ text: this.draft, placeholder: this.t('share_hub.paste_hint') })
        .id('share_hub_input')
        .width('100%')
        .height((CouliSpacing.space16 + CouliSpacing.space2) * Math.max(1, this.fontScale.scale))
        .accessibilityText(this.t('share.hub.input'))
        .fontSize(CouliTypography.footnote.fontSize)
        .backgroundColor(CouliColors.backgroundMuted)
        .borderRadius(CouliRadius.small)
        .onChange((value: string): void => this.edit(value))
      if (this.message.length > 0) {
        this.note(this.message)
      }
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, justifyContent: FlexAlign.SpaceBetween }) {
        ForEach(this.pastePlatforms(), (code: string) => {
          PlatformBadge({ platform: code, label: this.t('platform.' + code) })
        }, (code: string) => code)
        CouliPasteButton({ buttonId: 'hub_paste', disabled: this.clipboard.resultActionsDisabled() || this.reading,
          onResult: (ok: boolean) => this.paste(ok) })
      }
      .width('100%')
      CouliButton({ text: this.t('share.hub.submit'), buttonId: 'hub_parse', fullWidth: true,
        disabled: this.draft.trim().length === 0 || this.clipboard.resultActionsDisabled() || this.reading,
        loading: this.clipboard.busy, onTap: () => this.parse() })
      if (this.clipboard.sheetFor(HUB)) {
        this.heading('share.hub.pick')
        ForEach(this.clipboard.rows, (row: ClipboardCardRow) => {
          this.parsed(row, ShareChoice.from(row.row.card, false))
        }, (row: ClipboardCardRow) => row.key)
      }
      if (this.clipboard.noticeFor(HUB)) {
        this.note(this.clipboard.resultText)
        if (this.clipboard.resultRetryable) {
          CouliButton({ text: this.t('share.retry'), buttonId: 'hub_retry',
            disabled: this.clipboard.resultActionsDisabled(), onTap: this.clipboard.noticeRetryAction() })
        }
        if (this.clipboard.resultSearchable) {
          CouliButton({ text: this.t('share.hub.find'), buttonId: 'hub_search', onTap: () => this.find() })
        }
      }
    }
    .alignItems(HorizontalAlign.Start)
    .padding(CouliSpacing.space4)
    .width('100%')
    .backgroundColor(CouliColors.backgroundSurface)
    .borderRadius(CouliRadius.panel)
    .shadow(CouliShadow.card)
  }

  @Builder
  favoritesCard() {
    Column({ space: CouliSpacing.space3 }) {
      this.heading('share_hub.from_favorites')
      if (this.platforms.length > 0) {
        CouliTextField({ text: this.filter, placeholder: this.t('share.hub.filter'),
          accessibilityName: this.t('share.hub.filter'), fieldId: 'hub_title_filter', clearable: true,
          maxLength: 100, onChange: (value: string) => {
            this.picked = null;
            this.filter = value;
          } })
      }
      if (this.platforms.length > 1) {
        Scroll() {
          Row({ space: CouliSpacing.space1 }) {
            ForEach([''].concat(this.platforms), (code: string) => {
              CouliButton({
                text: this.t(code === '' ? 'share.hub.all' : 'platform.' + code), buttonId: 'hub_filter_' + code,
                variant: code === this.selected ? CouliButtonVariant.PRIMARY : CouliButtonVariant.TEXT,
                buttonSize: CouliButtonSize.COMPACT, onTap: () => {
                  this.picked = null;
                  this.selected = code;
                }
              })
            }, (code: string) => code)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
        .align(Alignment.Start)
      }
      ForEach(this.filtered(), (choice: ShareChoice, index: number) => {
        this.choiceRow(choice, ReadOnlyCardPresenter.shared.productCard(choice.card), 'share_favorite_' + index.toString())
      }, (choice: ShareChoice) => choice.platform + ':' + choice.key)
      if (this.platforms.length > 0 && this.filtered().length === 0) {
        this.note(this.t('share.hub.no_match'))
      }
      if (this.favorites.skipped > 0) {
        this.note(this.t('share.hub.invalid'))
      }
      if (this.loading) {
        this.note(this.t('search.loading'))
      } else if (this.failed || this.throttled) {
        this.note(this.t(this.throttled ? 'error.42901' : 'share.hub.failed'))
        CouliButton({ text: this.t('share.retry'), buttonId: 'hub_favorites_retry', disabled: this.throttled,
          onTap: () => this.loadFavorites() })
      } else if (this.favorites.cursor !== null) {
        CouliButton({ text: this.t('search.load_more'), buttonId: 'hub_more', variant: CouliButtonVariant.TEXT,
          onTap: () => this.loadFavorites() })
      } else if (this.platforms.length === 0) {
        this.note(this.t(this.favorites.choices.length + this.favorites.skipped === 0 ?
          'share_hub.favorites_empty' : 'share.hub.none'))
        CouliButton({ text: this.t('share.hub.find'), buttonId: 'hub_find', variant: CouliButtonVariant.SECONDARY,
          onTap: () => this.find() })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .padding(CouliSpacing.space4)
    .width('100%')
    .backgroundColor(CouliColors.backgroundSurface)
    .borderRadius(CouliRadius.panel)
    .shadow(CouliShadow.card)
  }

  build() {
    NavDestination() {
      Column() {
        Scroll() {
          Column({ space: CouliSpacing.space3 }) {
            if (this.allowed) {
              this.banner()
              this.inputCard()
              this.favoritesCard()
            } else {
              this.note(this.t('share.hub.unavailable'))
              CouliButton({ text: this.t('share.hub.reload'), buttonId: 'hub_reload', onTap: () => {
                this.refresh();
                if (this.allowed) {
                  this.loadFavorites();
                }
              } })
            }
          }
          .width('100%')
          .padding(CouliSpacing.space4)
          .constraintSize({ maxWidth: CouliLayout.maxContentWidth })
        }
        .layoutWeight(1)
        .align(Alignment.Top)
        if (this.allowed && this.picked !== null) {
          Column({ space: CouliSpacing.space2 }) {
            Text(this.t('share.hub.chosen') + ' · ' + this.picked.title)
              .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            CouliButton({ text: this.t('share.hub.generate'), buttonId: 'hub_generate',
              fullWidth: true, disabled: !this.picked.favorite && this.clipboard.resultActionsDisabled(),
              onTap: () => this.generate() })
          }
          .width('100%')
          .padding(CouliSpacing.space3)
          .backgroundColor(CouliColors.backgroundSurface)
        }
      }
      .height('100%')
      .width('100%')
    }
    .title(this.t('share_hub.title'))
    .backgroundColor(CouliColors.backgroundCanvas)
    .onBackPressed((): boolean => AppPrivacy.shared.blocksBack)
    .onShown((): void => this.shown())
    .onHidden((): void => this.hidden())
    .onWillDisappear((): void => this.leave())
  }
}
