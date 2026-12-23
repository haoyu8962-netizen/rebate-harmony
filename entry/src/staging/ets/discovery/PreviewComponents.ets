import {
  CouliColors, CouliFontWeight, CouliRadius, CouliSpacing, CouliTextModifier, CouliTypography,
  PlatformBadge, PriceTag, PriceTagModel, PriceTagSize, RebateTag, RebateTagModel, RebateTagSize
} from 'designsystem';
import { PreviewQuote } from './PreviewCatalog';
import { PreviewSamples } from './PreviewSamples';
import { PreviewTexts } from './PreviewTexts';
import { SearchDraftTexts } from '../../../main/ets/search/SearchDraftTexts';

/** 原设计稿的两个 3 × 3 图集。使用 ArkUI 的裁剪容器读取对应格子，不下载外链。 */
@ComponentV2
export struct PreviewProductImage {
  @Param refId: string = '';
  @Param tileSide: number = CouliSpacing.space16;

  private tileOffset(index: number): number {
    return -this.tileSide * (index * 1.01 + 0.005);
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Image(PreviewSamples.goods.includes(this.refId)
        ? $r('app.media.discovery_preview_goods') : $r('app.media.discovery_preview_catalog'))
        .objectFit(ImageFit.Fill)
        .width(this.tileSide * 3.03)
        .height(this.tileSide * 3.03)
        .position({
          x: this.tileOffset(PreviewSamples.imageIndex(this.refId) % 3),
          y: this.tileOffset(Math.floor(PreviewSamples.imageIndex(this.refId) / 3))
        })
        .accessibilityLevel('no')
    }
    .backgroundColor(CouliColors.backgroundPlaceholder)
    .borderRadius(CouliRadius.small)
    .height(this.tileSide)
    .width(this.tileSide)
    .clip(true)
  }
}

/** 组合通用平台、价格与返利标签，仅在本机演示清单中查看详情。 */
@ComponentV2
export struct PreviewGoodsRow {
  @Param item: PreviewQuote | null = null;

  @Builder
  body(q: PreviewQuote) {
    Row({ space: CouliSpacing.space3 }) {
      PreviewProductImage({ refId: q.ref, tileSide: CouliSpacing.space16 + CouliSpacing.space5 })
      Column({ space: CouliSpacing.space1 }) {
        PlatformBadge({ platform: q.platform, label: SearchDraftTexts.text('platform.' + q.platform) })
        Text(q.title)
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary, CouliFontWeight.semibold))
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (q.style === 'from') {
          Text(PreviewTexts.get('from'))
            .attributeModifier(new CouliTextModifier(CouliTypography.caption, CouliColors.textSecondary))
        }
        PriceTag({ content: PriceTagModel.make(q.platform, q.price + q.coupon, q.coupon, q.price, false),
          tagSize: PriceTagSize.LIST, showSub: true })
        if (q.rebate > 0) {
          RebateTag({ content: RebateTagModel.make('normal', q.rebate, q.rebate, false),
            tagSize: RebateTagSize.SMALL, inList: true })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .accessibilityGroup(true)
  }

  build() {
    if (this.item !== null) {
      this.body(this.item as PreviewQuote)
    }
  }
}
