import { LinkLanding, ProductDetailState, TradeJson } from 'core';
import {
  CouliButton, CouliColors, CouliFormat, CouliLayout, CouliRadius, CouliSpacing, CouliTextModifier, CouliTypography,
  ImagePlaceholder, ImagePlaceholderState, NavBar, PlatformBadge, PriceTag, PriceTagSize, ProductCardData
} from 'designsystem';

/** 公开卡片只展示商品、平台、取价、券与价格口径。没有转链、收藏、分享赚入口。 */
@ComponentV2
export struct LinkLandingView {
  @Param @Require flow: LinkLanding;
  @Param @Require text: (key: string) => string;
  @Param @Require present: (card: Record<string, Object>) => ProductCardData;
  @Event purchase: () => void = (): void => {};
  @Event retry: () => void = (): void => {};
  @Event cancel: () => void = (): void => {};

  @Computed
  get summary(): ProductCardData {
    return this.flow.card === null ? new ProductCardData() : this.present(this.flow.card);
  }

  private quote(): string {
    const at = Date.parse(TradeJson.text(this.flow.card, 'quoted_at') ?? '');
    return Number.isFinite(at) ? this.text('share_page.quote_time').replace('{time}', CouliFormat.timeMinute(at))
      : this.text('card.price_stale');
  }

  private purchaseProblem(): string {
    if (this.flow.card === null) {
      return '';
    }
    if (this.flow.card['availability'] === 'off_shelf') {
      return this.text('error.30141');
    }
    if (this.flow.platformStatus !== 'on') {
      return this.flow.platformStatus === 'maintenance' ?
        this.text('error.50301.maintenance').replace('{platform_name}', this.summary.platformLabel)
        : this.text('link_landing.unavailable');
    }
    return ProductDetailState.priceUnavailable(this.flow.card) ? this.text('card.price_unavailable') : '';
  }

  @Builder
  product() {
    Column({ space: CouliSpacing.space3 }) {
      if (this.flow.own) {
        Text(this.text('link_landing.owner_hint'))
          .id('link_owner_hint')
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary))
      }
      ImagePlaceholder({
        imageWidth: '100%', imageHeight: CouliSpacing.space16 * 4,
        state: this.summary.imageUrl ? ImagePlaceholderState.SUCCESS : ImagePlaceholderState.ERROR,
        source: this.summary.imageUrl || undefined, errorText: this.text('card.image_placeholder'), contain: true
      })
      Row({ space: CouliSpacing.space2 }) {
        PlatformBadge({ platform: this.summary.platformCode, label: this.summary.platformLabel })
        if (TradeJson.text(this.flow.card, 'ad_label')) {
          Text(TradeJson.text(this.flow.card, 'ad_label') ?? '')
            .attributeModifier(new CouliTextModifier(CouliTypography.caption, CouliColors.textSecondary))
        }
        if (TradeJson.flag(this.flow.card, 'is_presale')) {
          Text(this.text('tag.presale'))
            .attributeModifier(new CouliTextModifier(CouliTypography.caption, CouliColors.textSecondary))
        }
      }
      Text(this.summary.title || this.text('product.title'))
        .id('link_product_title')
        .attributeModifier(new CouliTextModifier(CouliTypography.title, CouliColors.textPrimary))
      if (this.summary.shopName) {
        Text(this.summary.shopName)
          .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
      }
      if (!this.summary.priceUnavailable) {
        PriceTag({ content: this.summary.price, tagSize: PriceTagSize.LIST, showSub: true })
        Text(this.quote())
          .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
        ForEach(this.summary.disclaimerLines, (line: string) => {
          Text(line)
            .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
        }, (line: string): string => line)
      }
      if (this.purchaseProblem() || this.flow.hint) {
        Text(this.purchaseProblem() || this.flow.hint)
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textSecondary))
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(CouliSpacing.space4)
    .backgroundColor(CouliColors.backgroundSurface)
    .borderRadius(CouliRadius.card)
  }

  @Builder
  actions() {
    Column({ space: CouliSpacing.space2 }) {
      if (this.flow.timedOut) {
        Text(this.text('buy.timeout'))
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textSecondary))
        Row({ space: CouliSpacing.space2 }) {
          CouliButton({
            text: this.text('buy.opening.cancel'), buttonId: 'link_timeout_cancel', onTap: this.cancel
          })
          CouliButton({
            text: this.text('external_page.retry'), buttonId: 'link_timeout_retry',
            disabled: this.flow.blocked || !!this.purchaseProblem(), onTap: this.retry
          })
        }
      } else if (!this.purchaseProblem()) {
        CouliButton({
          text: this.text('btn.buy'), fullWidth: true, buttonId: 'link_buy',
          disabled: this.flow.blocked, onTap: this.purchase
        })
      }
    }
    .width('100%')
    .constraintSize({ maxWidth: CouliLayout.maxContentWidth })
    .padding(CouliSpacing.space4)
  }

  build() {
    Column() {
      NavBar({ title: this.text('product.title'), backLabel: this.text('product.back') })
      Scroll() {
        Column({ space: CouliSpacing.space4 }) {
          if (this.flow.phase === 'ready' && this.flow.card !== null) {
            this.product()
          } else if (this.flow.phase === 'invalid') {
            Text(this.text('link_landing.invalid'))
              .id('link_invalid')
              .attributeModifier(new CouliTextModifier(CouliTypography.title, CouliColors.textPrimary))
          } else if (this.flow.phase === 'failed') {
            Text(this.text('link_landing.failed'))
              .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textSecondary))
            CouliButton({
              text: this.text('external_page.retry'), buttonId: 'link_retry', onTap: () => { this.flow.load(); }
            })
          } else {
            Text(this.text('search.loading'))
              .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textSecondary))
          }
        }
        .padding(CouliSpacing.space4)
        .width('100%')
        .constraintSize({ maxWidth: CouliLayout.maxContentWidth })
      }
      .align(Alignment.Top)
      .width('100%')
      .layoutWeight(1)
      if (this.flow.phase === 'ready') {
        this.actions()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(CouliColors.backgroundCanvas)
  }
}
