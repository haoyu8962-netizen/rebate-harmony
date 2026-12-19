import { ConfigStore, MeLevel } from 'core';
import {
  CouliColors, CouliFocus, CouliFontScale, CouliInteraction, CouliFontWeight, CouliIcon,
  CouliRadius, CouliSpacing, CouliTextModifier, CouliTypography
} from 'designsystem';
import { AppClientCore } from '../clientcore/AppClientCore';
import { AppHome } from '../home/AppHome';
import { AppMe } from '../me/AppMe';
import { AppRouting } from '../routing/AppRouting';
import { ShareDraftTexts } from './ShareDraftTexts';

class PromotionItem {
  readonly route: string;
  readonly label: string;
  readonly icon: string;
  readonly owner: string;

  constructor(route: string, label: string, icon: string, owner: string) {
    this.route = route;
    this.label = label;
    this.icon = icon;
    this.owner = owner;
  }
}

/** 首页不预留未开放的推广入口。用户资格、开关变化时重排，点击时重新核验。 */
@ComponentV2
export struct PromotionEntries {
  @Local private items: PromotionItem[] = [];
  @Local private order: PromotionItem | null = null;
  private off: (() => void)[] = [];
  private active: boolean = false;
  private owner: string = '';
  @Local private generation: number = 0;

  aboutToAppear(): void {
    this.active = true;
    this.off.push(AppMe.shared.session.subscribe((): void => this.sync()));
    // 手机绑定状态可能晚于资料到达，此时账号和资料世代都不变。
    this.off.push(AppHome.shared.onSync((): void => this.sync()));
    const store: ConfigStore | null = AppClientCore.shared.config;
    if (store !== null) {
      this.off.push(store.subscribe((): void => this.sync()));
    }
    this.sync();
    if (AppMe.level() === MeLevel.MEMBER && AppMe.sessionFull()
      && AppMe.shared.session.snapshotFor(AppMe.account()) === null) {
      AppMe.shared.tab().load();
    }
  }

  aboutToDisappear(): void {
    this.active = false;
    for (const unsubscribe of this.off) {
      unsubscribe();
    }
    this.off = [];
  }

  private sync(): void {
    if (!this.active) {
      return;
    }
    const owner: string = AppMe.scopeKey();
    const changed: boolean = this.owner !== owner;
    if (changed) {
      this.owner = owner;
      this.generation++;
    }
    const orders: boolean = this.canOpenOrders();
    if (changed || orders !== (this.order !== null)) {
      this.order = orders ? new PromotionItem('OrderList', 'home.rebate.orders', 'orders', owner) : null;
    }
    const choices: PromotionItem[] = [
      new PromotionItem('ShareHub', 'share_hub.title', 'link', owner),
      new PromotionItem('InviteShare', 'me.grid.invite', 'user-plus', owner),
      new PromotionItem('Earnings', 'earnings.title', 'ledger', owner)
    ];
    const next: PromotionItem[] = choices.filter((item: PromotionItem): boolean => AppMe.promoRoute(item.route));
    if (changed || next.length !== this.items.length
      || next.some((item: PromotionItem, i: number): boolean => item.route !== this.items[i].route)) {
      this.items = next;
    }
  }

  private canOpenOrders(): boolean {
    return AppMe.level() === MeLevel.MEMBER && AppMe.sessionFull() && AppMe.routeAvailable('OrderList');
  }

  private open(item: PromotionItem): void {
    if (!this.active || item.owner !== AppMe.scopeKey()) {
      return;
    }
    if (item.route === 'OrderList' ? this.canOpenOrders() : AppMe.promoRoute(item.route)) {
      AppRouting.shared.openInApp(item.route, {});
    }
  }

  build() {
    if (this.items.length > 0 || this.order !== null) {
      PromotionTiles({
        entries: this.items, order: this.order, generation: this.generation,
        onOpen: (item: PromotionItem) => this.open(item)
      })
    }
  }
}

/** 只有订单入口时仍保留标题。没有已同步的本地订单摘要，不拼接示例金额和状态。 */
@ComponentV2
struct PromotionTiles {
  @Param entries: PromotionItem[] = [];
  @Param order: PromotionItem | null = null;
  @Param generation: number = 0;
  @Event onOpen: (item: PromotionItem) => void = (_item: PromotionItem) => {};
  @Local fontScale: CouliFontScale = CouliFontScale.shared();
  @Local availableWidth: number = 0;

  aboutToAppear(): void {
    CouliFontScale.attach(this.getUIContext());
  }

  private hints(item: PromotionItem): string {
    return ShareDraftTexts.text(item.route === 'ShareHub' ? 'home.rebate.share' : 'home.rebate.invite');
  }

  private actions(): PromotionItem[] {
    return this.entries.filter((item: PromotionItem): boolean => item.route !== 'Earnings');
  }

  private earnings(): PromotionItem[] {
    return this.entries.filter((item: PromotionItem): boolean => item.route === 'Earnings');
  }

  @Builder
  link(item: PromotionItem, primary: boolean) {
    Row({ space: CouliSpacing.space1 }) {
      if (primary) {
        CouliIcon({ name: item.icon, color: CouliColors.brandEmphasis, iconSize: 20 })
      }
      Text(ShareDraftTexts.text(item.label))
        .attributeModifier(new CouliTextModifier(CouliTypography.footnote,
          primary ? CouliColors.textPrimary : CouliColors.textSecondary, CouliFontWeight.medium))
      if (primary) {
        Blank()
      }
      CouliIcon({ name: 'chevron', color: CouliColors.textSecondary, iconSize: 14 })
    }
    .id('home_promo_' + item.route)
    .constraintSize({ minHeight: CouliInteraction.minTouchTarget })
    .padding({ left: primary ? CouliSpacing.space3 : 0, right: primary ? CouliSpacing.space3 : 0 })
    .border({ width: primary ? 1 : 0, color: CouliColors.borderSubtle, radius: CouliRadius.card })
    .accessibilityGroup(true)
    .accessibilityText(ShareDraftTexts.text(item.label))
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .focusable(true)
    .focusBox(CouliFocus.box)
    .clickEffect({ level: ClickEffectLevel.LIGHT })
    .onClick(() => this.onOpen(item))
  }

  @Builder
  tile(item: PromotionItem) {
    Row({ space: CouliSpacing.space2 }) {
      Row() {
        CouliIcon({ name: item.icon, color: item.route === 'ShareHub' ? CouliColors.brandSecondary :
          CouliColors.brandEmphasis, iconSize: 19 })
      }
      .width(CouliSpacing.space8)
      .height(CouliSpacing.space8)
      .justifyContent(FlexAlign.Center)
      .borderRadius(CouliRadius.pill)
      .backgroundColor(CouliColors.backgroundSurface)
      Column({ space: CouliSpacing.space1 }) {
        Text(ShareDraftTexts.text(item.label))
          .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textPrimary,
            CouliFontWeight.semibold))
        Text(this.hints(item))
          .attributeModifier(new CouliTextModifier(CouliTypography.caption, CouliColors.textSecondary))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      CouliIcon({ name: 'chevron', iconSize: 14, color: CouliColors.textSecondary })
    }
    .width('100%')
    .id('home_promo_' + item.route)
    .constraintSize({ minHeight: CouliSpacing.space16 })
    .padding(CouliSpacing.space2)
    .backgroundColor(item.route === 'ShareHub' ? CouliColors.statusSuccessBackground : CouliColors.brandSubtle)
    .borderRadius(CouliRadius.card)
    .accessibilityGroup(true)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(ShareDraftTexts.text(item.label) + ' ' + this.hints(item))
    .focusable(true)
    .focusBox(CouliFocus.box)
    .clickEffect({ level: ClickEffectLevel.LIGHT })
    .onClick(() => this.onOpen(item))
  }

  build() {
    Column({ space: CouliSpacing.space2 }) {
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, alignItems: ItemAlign.Center }) {
        Text(ShareDraftTexts.text('home.rebate.title'))
          .attributeModifier(new CouliTextModifier(CouliTypography.title, CouliColors.textPrimary, CouliFontWeight.bold))
          .accessibilityRole(AccessibilityRoleType.TITLE_BAR)
        ForEach(this.earnings(), (item: PromotionItem) => {
          this.link(item, false)
        }, (item: PromotionItem) => this.generation.toString() + ':' + item.route)
      }
      .width('100%')
      if (this.order !== null) {
        ForEach([this.order], (item: PromotionItem) => {
          this.link(item, true)
        }, (item: PromotionItem) => this.generation.toString() + ':' + item.route)
      }
      if (this.actions().length > 0) {
        if (this.availableWidth >= 320 && this.fontScale.scale <= 1.15) {
          Row({ space: CouliSpacing.space2 }) {
            ForEach(this.actions(), (item: PromotionItem) => {
              Column() {
                this.tile(item)
              }
              .layoutWeight(1)
            }, (item: PromotionItem) => this.generation.toString() + ':' + item.route)
          }
          .width('100%')
        } else {
          ForEach(this.actions(), (item: PromotionItem) => {
            this.tile(item)
          }, (item: PromotionItem) => this.generation.toString() + ':' + item.route)
        }
      }
    }
    .width('100%')
    .onAreaChange((_old: Area, now: Area) => {
      this.availableWidth = now.width as number;
      CouliFontScale.refresh();
    })
  }
}
