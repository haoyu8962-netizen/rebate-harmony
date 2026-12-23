import { DebugMockGate } from 'core';
import {
  CouliButton, CouliButtonSize, CouliButtonVariant, CouliCheckboxRow, CouliColors, CouliFontWeight, CouliIcon,
  CouliInteraction, CouliLayout, CouliRadius, CouliSpacing, CouliTextField, CouliTextModifier, CouliTypography
} from 'designsystem';
import { DirectoryGroup, DiscoveryTheme } from './PreviewCatalog';
import { PreviewFixture, PreviewFlow, PreviewRow, PreviewSnapshot, PreviewTile } from './PreviewFlow';
import { PreviewGoodsRow, PreviewProductImage } from './PreviewComponents';
import { PreviewSamples } from './PreviewSamples';
import { PreviewTexts } from './PreviewTexts';

/** 展示层没有路由、网络或存储依赖。关闭面板与离开页面均销毁样例账号。 */
@ComponentV2
export struct DiscoveryPreview {
  @Event onExit: () => void = () => {};
  @Local private state: PreviewSnapshot = new PreviewSnapshot();
  @Local private query: string = '';
  private readonly flow: PreviewFlow = PreviewFixture.make();
  private scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.state = this.flow.snapshot();
  }

  aboutToDisappear(): void {
    this.flow.dispose();
    this.query = '';
  }

  private t(key: string): string {
    return PreviewTexts.get(key);
  }

  private tap(action: string, value: string = ''): void {
    if (action === 'exit' || !DebugMockGate.allowedNow(true)) {
      this.flow.dispose();
      this.onExit();
      return;
    }
    if (action === 'account') {
      PreviewFixture.select(this.flow, this.state.account === 'A' ? 'B' : 'A');
      this.state = this.flow.snapshot();
    } else if (action === 'prices') {
      this.flow.update(PreviewSamples.make(!this.state.changed), !this.state.changed);
      this.state = this.flow.snapshot();
    } else {
      this.state = this.flow.perform(this.state, action, value);
    }
    if (action !== 'toggle' && action !== 'save') {
      this.query = '';
      this.scroller.scrollEdge(Edge.Top);
    }
  }

  private visibleTiles(): PreviewTile[] {
    const term: string = this.query.trim();
    if (!term) {
      return this.state.tiles;
    }
    const out: PreviewTile[] = [];
    for (const group of this.state.groups) {
      for (const word of group.words) {
        if (word.includes(term) && !out.some(t => t.word === word)) {
          const tile: PreviewTile | null = this.flow.findWord(group, word);
          if (tile) {
            out.push(tile);
          }
        }
      }
    }
    return out;
  }

  private chooseWord(word: string): void {
    if (!DebugMockGate.allowedNow(true)) {
      this.tap('exit');
      return;
    }
    if (this.query.trim()) {
      const group: DirectoryGroup | undefined = this.state.groups.find(g => !!this.flow.findWord(g, word));
      if (!group) {
        return;
      }
      this.state = this.flow.perform(this.state, 'section', group.title);
    }
    this.tap('word', word);
  }

  @Builder
  heading(title: string) {
    Text(title)
      .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary, CouliFontWeight.bold))
      .accessibilityRole(AccessibilityRoleType.TITLE_BAR)
  }

  @Builder
  note(value: string) {
    Text(value)
      .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
  }

  @Builder
  action(label: string, op: string, active: boolean = false, value: string = '') {
    CouliButton({ text: label, buttonSize: CouliButtonSize.COMPACT,
      variant: active ? CouliButtonVariant.PRIMARY : CouliButtonVariant.TEXT,
      onTap: () => this.tap(op, value) })
  }

  @Builder
  tools() {
    Row() {
      this.note(this.t('sample'))
      Blank()
      this.action(this.t('member') + this.state.account, 'account')
      this.action(this.t('close'), 'exit')
    }
    .width('100%')
    if (!this.state.pending) {
      Scroll() {
        Row({ space: CouliSpacing.space1 }) {
          ForEach(['categories', 'themes', 'history', 'favorites'], (key: string) => {
            CouliButton({ text: this.t(key), buttonSize: CouliButtonSize.COMPACT, buttonId: 'preview_tab_' + key,
              variant: this.state.pane === key ? CouliButtonVariant.PRIMARY : CouliButtonVariant.TEXT,
              onTap: () => this.tap('tab', key) })
          }, (key: string) => key)
        }
      }
      .width('100%')
      .align(Alignment.Start)
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
    }
  }

  @Builder
  directory() {
    CouliTextField({ text: this.query, clearable: true, placeholder: this.t('filter'), maxLength: 20,
      accessibilityName: this.t('filter'), fieldId: 'discovery_category_filter', onChange: (s: string) => {
        this.query = s;
      } })
    Row({ space: CouliSpacing.space2 }) {
      if (!this.query.trim()) {
        Column() {
          ForEach(this.state.groups, (group: DirectoryGroup) => {
            Column({ space: CouliSpacing.space1 }) {
              CouliIcon({ name: group.symbol, iconSize: 20,
                color: this.state.group === group ? CouliColors.brandEmphasis : CouliColors.textSecondary })
              Text(group.title)
                .attributeModifier(new CouliTextModifier(CouliTypography.footnote,
                  this.state.group === group ? CouliColors.brandEmphasis : CouliColors.textPrimary))
                .textAlign(TextAlign.Center)
            }
            .width('100%')
            .padding({ top: CouliSpacing.space3, bottom: CouliSpacing.space3 })
            .constraintSize({ minHeight: CouliInteraction.minTouchTarget })
            .backgroundColor(this.state.group === group ? CouliColors.brandSubtle : CouliColors.backgroundMuted)
            .borderRadius(CouliRadius.small)
            .accessibilityGroup(true)
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .accessibilityText(group.title)
            .focusable(true)
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .onClick(() => this.tap('section', group.title))
          }, (group: DirectoryGroup) => group.title)
        }
        .width(CouliSpacing.space16 + CouliSpacing.space4)
        .backgroundColor(CouliColors.backgroundMuted)
        .borderRadius(CouliRadius.small)
      }
      Column({ space: CouliSpacing.space3 }) {
        this.heading(this.query.trim() || (this.state.group?.title ?? this.t('categories')))
        if (this.visibleTiles().length === 0) {
          this.note(this.t('emptyCategory'))
        } else {
          GridRow({ columns: 2, gutter: CouliSpacing.space2 }) {
            ForEach(this.visibleTiles(), (tile: PreviewTile) => {
              GridCol() {
                Column({ space: CouliSpacing.space2 }) {
                  PreviewProductImage({ refId: tile.ref })
                  Text(tile.word)
                    .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textPrimary))
                    .textAlign(TextAlign.Center)
                }
                .width('100%')
                .padding({ top: CouliSpacing.space2, bottom: CouliSpacing.space2 })
                .backgroundColor(CouliColors.backgroundSurface)
                .borderRadius(CouliRadius.small)
                .accessibilityGroup(true)
                .accessibilityRole(AccessibilityRoleType.BUTTON)
                .accessibilityText(tile.word)
                .focusable(true)
                .clickEffect({ level: ClickEffectLevel.LIGHT })
                .onClick(() => this.chooseWord(tile.word))
              }
            }, (tile: PreviewTile) => tile.word + tile.ref)
          }
          if (!this.query.trim() && this.state.group) {
            CouliButton({ text: this.t('all') + this.state.group.title, buttonId: 'discovery_category_all',
              variant: CouliButtonVariant.SECONDARY, fullWidth: true, onTap: () => this.tap('word') })
          }
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .alignItems(VerticalAlign.Top)
    .width('100%')
  }

  @Builder
  themes() {
    Scroll() {
      Row({ space: CouliSpacing.space1 }) {
        ForEach(this.state.themes, (theme: DiscoveryTheme) => {
          this.action(theme.title, 'theme', this.state.theme === theme, theme.title)
        }, (theme: DiscoveryTheme) => theme.title + this.state.serial.toString())
      }
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
    .align(Alignment.Start)
    if (this.state.theme) {
      Column({ space: CouliSpacing.space1 }) {
        this.heading(this.state.theme.title + ' · ' + this.state.rows.length.toString() + this.t('pieces'))
        this.note(this.state.theme.intro)
        this.action(this.t(this.state.changed ? 'oldPrices' : 'newPrices'), 'prices')
        if (this.state.changed) {
          this.note(this.t('priceChanged'))
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .backgroundColor(CouliColors.brandSubtle)
      .padding(CouliSpacing.space3)
      .borderRadius(CouliRadius.card)
      Scroll() {
        Row({ space: CouliSpacing.space1 }) {
          this.action(this.t('default'), 'sort', !this.state.ascending)
          this.action(this.t('asc'), 'sort', this.state.ascending, 'asc')
          this.action(this.t('coupon'), 'coupon', this.state.coupons)
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .align(Alignment.Start)
      if (!this.state.rows.length) {
        if (this.state.themeCount) {
          this.note(this.t('emptyCoupon'))
          this.action(this.t('all') + ' ' + this.state.themeCount.toString() + this.t('pieces'), 'coupon')
        } else {
          this.note(this.t('emptyList'))
          this.action(this.t('moreThemes'), 'tab', false, 'categories')
        }
      }
    }
  }

  @Builder
  savedTools() {
    if (this.state.saved.length > 0) {
      Row() {
        this.heading(this.t('saved') + ' · ' + this.state.saved.length.toString())
        Blank()
        this.action(this.t(this.state.editing ? 'favorites.done' : 'favorites.manage'),
          this.state.editing ? 'done' : 'manage')
      }
      .width('100%')
      if (this.state.invalid.length > 0) {
        this.action(this.t('clearInvalid') + '（' + this.state.invalid.length.toString() + '）', 'invalid')
      }
      if (this.state.editing) {
        Row() {
          this.action(this.t(this.state.checked.length === this.state.saved.length ? 'unsel' : 'favorites.select_all'), 'all')
          Blank()
          CouliButton({ text: this.t('removeSelected') + '（' + this.state.checked.length.toString() + '）',
            disabled: this.state.checked.length === 0, buttonId: 'preview_remove_selected',
            buttonSize: CouliButtonSize.COMPACT, onTap: () => this.tap('remove') })
        }
        .width('100%')
      }
    } else {
      this.heading(this.t('favorites.empty'))
      this.action(this.t('go'), 'tab', true, 'categories')
    }
  }

  @Builder
  historyTools() {
    if (this.state.viewed.length) {
      Row() {
        this.heading(this.t('historyTitle') + ' · ' + this.state.viewed.length.toString())
        Blank()
        this.action(this.t('clear'), 'clear')
      }
      .width('100%')
    } else {
      this.heading(this.t('emptyHistory'))
      this.note(this.t('emptyHint'))
      this.action(this.t('go'), 'tab', true, 'categories')
    }
  }

  @Builder
  ask() {
    Column({ space: CouliSpacing.space3 }) {
      if (this.state.pending?.kind === 'clear') {
        this.heading(this.t('clearPrompt'))
        this.note(this.t('clearNote'))
      } else {
        this.heading(this.t('removePrompt') + ' ' + (this.state.pending?.targets.length ?? 0).toString() + this.t('pieces') + '？')
        this.note(this.t('removeNote'))
      }
      CouliButton({ text: this.t(this.state.pending?.kind === 'clear' ? 'erase' : 'removePrompt'),
        fullWidth: true, buttonId: 'preview_confirm', onTap: () => this.tap('yes') })
      CouliButton({ text: this.t('cancel'), variant: CouliButtonVariant.SECONDARY,
        fullWidth: true, buttonId: 'preview_cancel', onTap: () => this.tap('no') })
    }
    .padding(CouliSpacing.space4)
    .borderRadius(CouliRadius.card)
    .backgroundColor(CouliColors.backgroundSurface)
    .width('100%')
  }

  @Builder
  item(row: PreviewRow) {
    Column({ space: CouliSpacing.space2 }) {
      if (row.quote) {
        if (this.state.editing) {
          PreviewGoodsRow({ item: row.quote })
        } else {
          Row() {
            Column() {
              PreviewGoodsRow({ item: row.quote })
            }
            .layoutWeight(1)
            CouliIcon({ name: 'chevron', color: CouliColors.textSecondary, iconSize: 16 })
          }
          .width('100%')
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(this.t('show') + row.quote.title)
          .focusable(true)
          .clickEffect({ level: ClickEffectLevel.LIGHT })
          .onClick(() => this.tap('open', row.ref))
        }
      } else {
        Row({ space: CouliSpacing.space3 }) {
          PreviewProductImage({ refId: row.ref })
          Column({ space: CouliSpacing.space1 }) {
            this.heading(row.title)
            this.note(this.t(row.invalid ? 'unavailable' : 'expired'))
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')
        .accessibilityGroup(true)
        if (!this.state.editing && row.invalid) {
          this.action(this.t('removeInvalid'), 'invalid', false, row.ref)
        }
      }
      if (this.state.editing) {
        CouliCheckboxRow({ label: this.t('choose') + row.title,
          checked: this.state.checked.includes(row.ref), controlId: 'preview_choose_' + row.ref,
          onChange: (_checked: boolean) => this.tap('toggle', row.ref) })
      }
    }
    .width('100%')
    .padding(CouliSpacing.space3)
    .borderRadius(CouliRadius.card)
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(this.state.checked.includes(row.ref) ? CouliColors.brandSubtle : CouliColors.backgroundSurface)
  }

  @Builder
  detail() {
    this.action(this.t('itemBack'), 'close')
    Column({ space: CouliSpacing.space4 }) {
      PreviewGoodsRow({ item: this.state.focus })
      this.note(this.t('detailNote'))
      CouliButton({ text: this.t(this.state.saved.includes(this.state.focus?.ref ?? '') ? 'done' : 'save'),
        fullWidth: true, buttonId: 'preview_save',
        disabled: this.state.saved.includes(this.state.focus?.ref ?? ''), onTap: () => this.tap('save') })
    }
    .backgroundColor(CouliColors.backgroundSurface)
    .borderRadius(CouliRadius.card)
    .padding(CouliSpacing.space4)
    .width('100%')
  }

  build() {
    Column({ space: CouliSpacing.space2 }) {
      this.tools()
      Scroll(this.scroller) {
        Column({ space: CouliSpacing.space3 }) {
          if (this.state.pending) {
            this.ask()
          } else if (this.state.focus) {
            this.detail()
          } else {
            if (this.state.pane === 'categories') {
              if (this.state.searching) {
                this.action(this.t('tabBack'), 'directory')
                this.heading(this.state.keyword || (this.state.group?.title ?? ''))
                if (!this.state.rows.length) {
                  this.note(this.t('emptyCategory'))
                }
              } else {
                this.directory()
              }
            } else if (this.state.pane === 'themes') {
              this.themes()
            } else if (this.state.pane === 'history') {
              this.historyTools()
            } else {
              this.savedTools()
            }
            ForEach(this.state.rows, (row: PreviewRow) => {
              this.item(row)
            }, (row: PreviewRow) => this.state.serial.toString() + ':' + row.ref)
          }
          this.note(this.t('rule'))
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
      .align(Alignment.Top)
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .constraintSize({ maxWidth: CouliLayout.maxContentWidth })
    .backgroundColor(CouliColors.backgroundCanvas)
    .padding(CouliSpacing.space4)
    .id(PreviewSamples.marker)
  }
}
