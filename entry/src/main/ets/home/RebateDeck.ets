import { ClipboardController, ConfigStore, HomeDraftTexts, MeLevel } from 'core';
import {
  CouliColors, CouliFocus, CouliFontScale, CouliFontWeight, CouliIcon, CouliInteraction, CouliRadius,
  CouliSpacing, CouliTextModifier, CouliTypography, PasteEntry, PasteEntryStyle
} from 'designsystem';
import { AppClientCore } from '../clientcore/AppClientCore';
import { AppClipboard, ClipboardUiModel } from '../clipboard/AppClipboard';
import { ClipboardDraftTexts } from '../clipboard/ClipboardDraftTexts';
import { AppMe } from '../me/AppMe';
import { AppRouting } from '../routing/AppRouting';
import { AppHome } from './AppHome';

/** 只允许现有受控目的地。原生入口不接收 URL，帮助页由已登记的 Help 进入。 */
export class RebateDeckPolicy {
  static helpEnabled(features: string | null): boolean {
    if (features === null) {
      return false;
    }
    try {
      const config: Record<string, Object> = JSON.parse(features) as Record<string, Object>;
      const flags: Record<string, Object> = config['flags'] as Record<string, Object>;
      return flags !== null && typeof flags === 'object' && !Array.isArray(flags)
        && (flags['h5.route.Help.enabled'] === undefined || flags['h5.route.Help.enabled'] === true)
        && (flags['h5.route.help.enabled'] === undefined || flags['h5.route.help.enabled'] === true);
    } catch (e) {
      return false;
    }
  }

  static helpAvailable(): boolean {
    return AppMe.routeAvailable('Help') &&
      RebateDeckPolicy.helpEnabled(AppClientCore.shared.config?.value('features') ?? null);
  }

  static targets(): string[] {
    const routes: string[] = [];
    if (AppMe.routeAvailable(ClipboardController.SEARCH_ROUTE)) {
      routes.push(ClipboardController.SEARCH_ROUTE);
    }
    if (AppMe.level() === MeLevel.MEMBER && AppMe.sessionFull() && AppMe.routeAvailable('OrderList')) {
      routes.push('OrderList');
    }
    if (RebateDeckPolicy.helpAvailable()) {
      routes.push('Help');
    }
    return routes;
  }
}

/** 每次换号或卡片增减创建一份快照，旧手势和旧按钮不得向新会话转发。 */
class DeckSnapshot {
  readonly owner: string;
  readonly generation: number;
  readonly routes: string[];

  constructor(owner: string, generation: number, routes: string[]) {
    this.owner = owner;
    this.generation = generation;
    this.routes = routes;
  }
}

@ComponentV2
export struct RebateDeck {
  @Local private current: DeckSnapshot = new DeckSnapshot('', 0, []);
  @Local private selected: number = 0;
  @Local private model: ClipboardUiModel = AppClipboard.shared.uiModel;
  @Local private fontScale: CouliFontScale = CouliFontScale.shared();
  @Local private availableWidth: number = 0;
  private active: boolean = false;
  private off: (() => void)[] = [];
  private swiper: SwiperController = new SwiperController();

  aboutToAppear(): void {
    this.active = true;
    CouliFontScale.attach(this.getUIContext());
    this.off.push(AppMe.shared.session.subscribe((): void => this.refresh()));
    this.off.push(AppHome.shared.onSync((): void => this.refresh()));
    const store: ConfigStore | null = AppClientCore.shared.config;
    if (store !== null) {
      this.off.push(store.subscribe((): void => this.refresh()));
    }
    this.refresh();
  }

  aboutToDisappear(): void {
    this.active = false;
    for (const release of this.off) {
      release();
    }
    this.off = [];
  }

  private refresh(): void {
    if (!this.active) {
      return;
    }
    const owner: string = AppMe.scopeKey();
    const next: string[] = RebateDeckPolicy.targets();
    const old: DeckSnapshot = this.current;
    if (old.owner === owner && old.routes.join('|') === next.join('|')) {
      return;
    }
    const keep: number = old.owner === owner ? next.indexOf(old.routes[this.selected]) : -1;
    this.selected = Math.max(0, keep);
    this.current = new DeckSnapshot(owner, old.generation + 1, next);
  }

  private valid(snapshot: DeckSnapshot, index: number): boolean {
    return this.active && snapshot === this.current && snapshot.owner === AppMe.scopeKey()
      && Number.isInteger(index) && index >= 0 && index < snapshot.routes.length;
  }

  private select(snapshot: DeckSnapshot, index: number, tapped: boolean): void {
    this.refresh();
    if (!this.valid(snapshot, index) || index === this.selected) {
      return;
    }
    this.selected = index;
    if (tapped) {
      this.swiper.changeIndex(index, false);
    }
  }

  private usable(snapshot: DeckSnapshot, index: number): boolean {
    this.refresh();
    if (!this.valid(snapshot, index) || index !== this.selected) {
      return false;
    }
    return snapshot.routes[index] !== ClipboardController.SEARCH_ROUTE || (!this.model.blocked && !this.model.busy);
  }

  private open(snapshot: DeckSnapshot, index: number): void {
    if (this.usable(snapshot, index)) {
      AppRouting.shared.openInApp(snapshot.routes[index], {});
    }
  }

  private pasted(snapshot: DeckSnapshot, index: number, success: boolean): void {
    if (this.usable(snapshot, index) && snapshot.routes[index] === ClipboardController.SEARCH_ROUTE) {
      AppClipboard.shared.pasteHome(success);
    }
  }

  private text(route: string, field: string): string {
    const prefix: string = route === 'Help' ? 'guide' : (route === 'OrderList' ? 'orders' : 'lookup');
    return ClipboardDraftTexts.text('clipboard.' + prefix + '.' + field);
  }

  private positionLabel(snapshot: DeckSnapshot, index: number): string {
    const vars: Map<string, string> = new Map<string, string>();
    vars.set('n', (index + 1).toString());
    vars.set('total', snapshot.routes.length.toString());
    return HomeDraftTexts.format('home.banner.position', vars) + ' ' + this.text(snapshot.routes[index], 'title');
  }

  @Builder
  destination(snapshot: DeckSnapshot, route: string, index: number) {
    Column() {
      Row({ space: CouliSpacing.space1 }) {
        Column({ space: CouliSpacing.space1 }) {
          Text(this.text(route, 'title'))
            .attributeModifier(new CouliTextModifier(CouliTypography.title, CouliColors.textInverse, CouliFontWeight.bold))
          Text(this.text(route, 'caption'))
            .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textInverse))
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        if (this.fontScale.scale <= 1.3 && this.availableWidth >= 312) {
          Image(route === 'Help' ? $r('app.media.rebate_guide') : $r('app.media.rebate_orders'))
            .width(104)
            .height(92)
            .objectFit(ImageFit.Contain)
            .draggable(false)
            .hitTestBehavior(HitTestMode.None)
            .accessibilityLevel('no')
        }
      }
      .width('100%')
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, alignItems: ItemAlign.Center }) {
        Row({ space: CouliSpacing.space1 }) {
          CouliIcon({ name: route === 'Help' ? 'help' : 'orders', color: CouliColors.textInverse, iconSize: 18 })
          Text(this.text(route, 'source'))
            .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textInverse))
        }
        Text(this.text(route, 'action'))
          .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.buttonInverseText,
            CouliFontWeight.semibold))
          .padding({ left: CouliSpacing.space4, right: CouliSpacing.space4, top: CouliSpacing.space2,
            bottom: CouliSpacing.space2 })
          .backgroundColor(CouliColors.buttonInverseBackground)
          .borderRadius(CouliRadius.pill)
      }
      .width('100%')
      .constraintSize({ minHeight: CouliInteraction.minTouchTarget })
    }
    .width('100%')
    .constraintSize({ minHeight: 186 })
    .justifyContent(FlexAlign.SpaceBetween)
    .padding({ left: '9%', right: '9%', top: CouliSpacing.space3, bottom: CouliSpacing.space8 })
    .backgroundImage(route === 'Help' ? $r('app.media.deck_guide') : $r('app.media.deck_orders'), ImageRepeat.NoRepeat)
    .backgroundImageSize({ width: '100%', height: '100%' })
    .id('home_deck_' + route)
    .accessibilityGroup(true)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.text(route, 'title') + ' ' + this.text(route, 'caption') + ' ' + this.text(route, 'action'))
    .focusable(this.selected === index)
    .focusBox(CouliFocus.box)
    .clickEffect({ level: ClickEffectLevel.LIGHT })
    .onClick(() => this.open(snapshot, index))
  }

  @Builder
  page(snapshot: DeckSnapshot, route: string, index: number) {
    Column() {
      if (route === ClipboardController.SEARCH_ROUTE) {
        PasteEntry({
          entryStyle: PasteEntryStyle.CARD,
          title: this.text(route, 'title'),
          subtitle: this.text(route, 'caption'),
          manualLabel: this.text(route, 'manual'),
          onManual: () => this.open(snapshot, index),
          disabled: this.model.blocked || this.model.busy || this.selected !== index,
          entryId: 'home_paste_card',
          onResult: (success: boolean) => this.pasted(snapshot, index, success)
        })
      } else {
        this.destination(snapshot, route, index)
      }
    }
    .width('100%')
    .accessibilityLevel(this.selected === index ? 'auto' : 'no-hide-descendants')
  }

  @Builder
  carousel(snapshot: DeckSnapshot) {
    Swiper(this.swiper) {
      ForEach(snapshot.routes, (route: string, index: number) => {
        this.page(snapshot, route, index)
      }, (route: string) => route)
    }
    .width('100%')
    .id('home_deck')
    // 与首页公告轮播一样由内容撑高。仅设默认字号的下限，禁止截短放大后的文案或粘贴控件。
    .constraintSize({ minHeight: 186 })
    .autoPlay(false)
    .loop(false)
    .indicator(false)
    .index(this.selected)
    .onChange((index: number) => this.select(snapshot, index, false))
    // 原生指示器位于卡面内，会盖住系统粘贴控件。外置按钮各自有独立的 48vp 触控区与读屏位置。
    Row() {
      ForEach(snapshot.routes, (route: string, index: number) => {
        Button({ type: ButtonType.Circle, stateEffect: true }) {
          Text('')
            .width(CouliSpacing.space2)
            .height(CouliSpacing.space2)
            .borderRadius(CouliRadius.pill)
            .backgroundColor(this.selected === index ? CouliColors.textPrimary : CouliColors.borderControl)
            .focusable(true)
            .accessibilityLevel('no')
        }
        .width(CouliInteraction.minTouchTarget)
        .height(CouliInteraction.minTouchTarget)
        .backgroundColor(Color.Transparent)
        .focusable(true)
        .focusBox(CouliFocus.box)
        .id('home_deck_dot_' + route)
        .accessibilityText(this.positionLabel(snapshot, index))
        .accessibilitySelected(this.selected === index)
        .onClick(() => this.select(snapshot, index, true))
      }, (route: string) => route)
    }
    .id('home_deck_pager')
  }

  build() {
    Column() {
      ForEach([this.current], (snapshot: DeckSnapshot) => {
        if (snapshot.routes.length > 1) {
          this.carousel(snapshot)
        } else if (snapshot.routes.length === 1) {
          this.page(snapshot, snapshot.routes[0], 0)
        }
      }, (snapshot: DeckSnapshot) => snapshot.generation.toString())
    }
    .width('100%')
    .visibility(this.current.routes.length > 0 ? Visibility.Visible : Visibility.None)
    .onAreaChange((_old: Area, now: Area) => {
      this.availableWidth = now.width as number;
      CouliFontScale.refresh();
    })
  }
}
