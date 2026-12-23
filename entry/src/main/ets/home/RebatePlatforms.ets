import { ClipboardController, ClipboardRules, ConfigStore, PURCHASE_ON, SearchTabs } from 'core';
import {
  CouliButton, CouliButtonSize, CouliButtonVariant, CouliColors, CouliFocus, CouliFocusReturn, CouliFontWeight,
  CouliRadius, CouliSheetPanel, CouliSpacing, CouliTextModifier, CouliTypography, PlatformIcon, PlatformIconSize
} from 'designsystem';
import { RebateDeckPolicy } from './RebateDeck';
import { AppClientCore } from '../clientcore/AppClientCore';
import { AppClipboard } from '../clipboard/AppClipboard';
import { AppRouting } from '../routing/AppRouting';
import { SearchDraftTexts } from '../search/SearchDraftTexts';
import { AppTrade } from '../trade/AppTrade';

/** 卡片已有商品时「缺配置不拦购买」不代表首页可以主动推荐该平台。只展示明确开通、教程完备且有实际去向的平台。 */
export class RebatePlatform {
  readonly code: string;
  readonly search: boolean;
  readonly links: boolean;
  readonly token: boolean;

  constructor(code: string, search: boolean, links: boolean, token: boolean) {
    this.code = code;
    this.search = search;
    this.links = links;
    this.token = token;
  }

  static available(json: string | null, tabs: string[], rules: ClipboardRules | null,
    purchase: (code: string) => string): RebatePlatform[] {
    if (json === null) {
      return [];
    }
    try {
      const features: Record<string, Object> = JSON.parse(json) as Record<string, Object>;
      const statuses: Record<string, Object> = features['platform_status'] as Record<string, Object>;
      if (!statuses || typeof statuses !== 'object' || Array.isArray(statuses)) {
        return [];
      }
      const items: RebatePlatform[] = [];
      for (const code of ['taobao', 'jd', 'pdd']) {
        if (statuses[code] !== PURCHASE_ON || purchase(code) !== PURCHASE_ON) {
          continue;
        }
        const search: boolean = tabs.indexOf(code) >= 0;
        const links: boolean = rules !== null && rules.platforms.indexOf(code) >= 0
          && rules.hostRules.some(host => host.platform === code);
        const token: boolean = code === 'taobao' && rules !== null && rules.tpwdActive;
        if (search || links || token) {
          items.push(new RebatePlatform(code, search, links, token));
        }
      }
      return items;
    } catch (e) {
      return [];
    }
  }
}

@ComponentV2
export struct RebatePlatforms {
  @Local items: RebatePlatform[] = [];
  @Local current: RebatePlatform | null = null;
  @Local visible: boolean = false;
  @Local showHelp: boolean = false;
  @Local railWidth: number = 0;
  private landing: boolean = false;
  private alive: boolean = false;
  private returnFocus: number = 0;
  private unsubscribe: (() => void)[] = [];

  aboutToAppear(): void {
    this.alive = true;
    const store: ConfigStore | null = AppClientCore.shared.config;
    if (store !== null) {
      this.unsubscribe.push(store.subscribe((): void => this.refresh()));
    }
    this.unsubscribe.push(AppTrade.shared.overrides.subscribe((): void => this.refresh()));
    this.refresh();
  }

  aboutToDisappear(): void {
    this.alive = false;
    this.landing = false;
    CouliFocusReturn.cancel(this.returnFocus);
    for (const off of this.unsubscribe) {
      off();
    }
    this.unsubscribe = [];
  }

  private platforms(): RebatePlatform[] {
    const store: ConfigStore | null = AppClientCore.shared.config;
    if (store === null) {
      return [];
    }
    return RebatePlatform.available(store.value('features'), SearchTabs.resolve(store.searchStatusLayers()),
      AppClipboard.shared.controller?.rules() ?? null, (code: string): string => AppTrade.shared.platformStatus(code));
  }

  private refresh(): void {
    if (!this.alive) {
      return;
    }
    this.items = this.platforms();
    this.showHelp = RebateDeckPolicy.helpAvailable();
    if (this.current !== null) {
      const code: string = this.current.code;
      this.current = this.items.find((entry: RebatePlatform): boolean => entry.code === code) ?? null;
      if (this.current === null) {
        this.visible = false;
        this.landing = false;
      }
    }
  }

  private open(code: string): void {
    this.refresh();
    const active: RebatePlatform | undefined = this.items.find((entry: RebatePlatform): boolean => entry.code === code);
    if (active !== undefined) {
      CouliFocusReturn.cancel(this.returnFocus);
      this.current = active;
      this.landing = false;
      this.visible = true;
    }
  }

  /** 收起半屏再跳转，重新核对状态。只支持链接的平台不预选另一个平台，也不自动发搜索。 */
  private dismissed(): void {
    const target: RebatePlatform | null = this.current;
    this.current = null;
    this.visible = false;
    if (!this.alive || target === null) {
      return;
    }
    const available: RebatePlatform | undefined = this.platforms().find((item: RebatePlatform): boolean =>
      item.code === target.code);
    if (available === undefined) {
      return;
    }
    if (!this.landing) {
      this.returnFocus = CouliFocusReturn.to(this.getUIContext(), 'rebate_platform_' + target.code);
      return;
    }
    this.landing = false;
    const params: Record<string, Object> = {};
    if (available.search) {
      params['platform'] = target.code;
    }
    AppRouting.shared.openInApp(ClipboardController.SEARCH_ROUTE, params);
  }

  private t(key: string): string {
    return SearchDraftTexts.text('search.guide.' + key);
  }

  private name(code: string): string {
    return SearchDraftTexts.text('platform.' + code);
  }

  @Builder
  step(index: number, text: string) {
    Row({ space: CouliSpacing.space3 }) {
      Text(index.toString())
        .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.brandEmphasis,
          CouliFontWeight.semibold))
        .backgroundColor(CouliColors.brandSubtle)
        .borderRadius(CouliRadius.pill)
        .constraintSize({ minWidth: 28, minHeight: 28 })
        .textAlign(TextAlign.Center)
      Text(text)
        .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary))
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  lesson(item: RebatePlatform) {
    Column({ space: CouliSpacing.space4 }) {
      Row({ space: CouliSpacing.space3 }) {
        PlatformIcon({ platform: item.code, iconSize: PlatformIconSize.GRID })
        Text(this.t(item.code + '.title'))
          .attributeModifier(new CouliTextModifier(CouliTypography.title, CouliColors.textPrimary, CouliFontWeight.bold))
          .layoutWeight(1)
      }
      this.step(1, item.search ? this.t(item.code + '.search')
        : this.t(item.token && !item.links ? 'token' : (item.token ? 'link_token' : 'link')))
      this.step(2, this.t(item.code + '.check'))
      this.step(3, this.t(item.code + '.buy'))
      Column({ space: CouliSpacing.space2 }) {
        Text(this.t(item.code + '.question'))
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary, CouliFontWeight.semibold))
        Text(this.t(item.code + '.answer'))
          .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding(CouliSpacing.space3)
      .backgroundColor(CouliColors.backgroundMuted)
      .borderRadius(CouliRadius.card)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  sheet() {
    if (this.current !== null) {
      CouliSheetPanel({
        title: this.name(this.current.code),
        titleId: 'rebate_platform_title',
        closeId: 'rebate_platform_close',
        closeLabel: this.t('close'),
        maxPanelHeight: CouliSheetPanel.maxHeight(this.getUIContext()),
        content: () => {
          if (this.current !== null) {
            this.lesson(this.current)
          }
        },
        actions: () => {
          CouliButton({
            text: this.t(this.current?.search ? 'lookup' : 'paste'),
            buttonId: 'rebate_platform_lookup',
            fullWidth: true,
            onTap: () => {
              this.landing = true;
              this.visible = false;
            }
          })
        },
        onClose: () => {
          this.visible = false;
        }
      })
    }
  }

  build() {
    Column({ space: CouliSpacing.space2 }) {
      Row() {
        Text() {
          Span(this.t('shopping'))
          Span(this.t('first')).fontColor(CouliColors.brandEmphasis)
        }
        .attributeModifier(new CouliTextModifier(CouliTypography.heading, CouliColors.textPrimary, CouliFontWeight.bold))
        .layoutWeight(1)
        .accessibilityRole(AccessibilityRoleType.TITLE_BAR)
        if (this.showHelp) {
          CouliButton({
            text: this.t('help'), buttonSize: CouliButtonSize.COMPACT, variant: CouliButtonVariant.TEXT,
            buttonId: 'home_rebate_help',
            onTap: () => {
              if (this.alive && RebateDeckPolicy.helpAvailable()) {
                AppRouting.shared.openInApp('Help', {});
              }
            }
          })
        }
      }
      .width('100%')
      if (this.items.length > 0) {
        Scroll() {
          Row() {
            ForEach(this.items, (item: RebatePlatform) => {
              Column({ space: CouliSpacing.space1 }) {
                PlatformIcon({ platform: item.code, iconSize: PlatformIconSize.RAIL })
                  .margin({ bottom: CouliSpacing.space1 })
                Text(this.name(item.code))
                  .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary,
                    CouliFontWeight.semibold))
                Text(this.t('lookup'))
                  .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.brandEmphasis,
                    CouliFontWeight.semibold))
                  .textAlign(TextAlign.Center)
              }
              .id('rebate_platform_' + item.code)
              .width(Math.max(106, this.railWidth / this.items.length))
              .padding(CouliSpacing.space1)
              .accessibilityGroup(true)
              .accessibilityText(this.name(item.code) + ' ' + this.t('lookup'))
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .focusable(true)
              .focusBox(CouliFocus.box)
              .clickEffect({ level: ClickEffectLevel.LIGHT })
              .onClick(() => this.open(item.code))
            }, (item: RebatePlatform) => item.code)
          }
          .alignItems(VerticalAlign.Top)
        }
        .width('100%')
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .align(Alignment.Start)
      }
    }
    .width('100%')
    .onAreaChange((_old: Area, now: Area) => {
      this.railWidth = now.width as number;
    })
    .bindSheet(this.visible, this.sheet(), {
      height: SheetSize.LARGE, showClose: false, dragBar: false, backgroundColor: CouliColors.backgroundSurface,
      onDisappear: () => this.dismissed()
    })
  }
}
