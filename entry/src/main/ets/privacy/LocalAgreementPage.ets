import { LegalPage } from 'core';
import { CouliColors, CouliSpacing, CouliTextModifier, CouliTypography } from 'designsystem';

/** 静态页只取已校验、已转义的正文。首启与基本模式下阅读不创建 Web，也不注入桥。 */
@ComponentV2
export struct LocalAgreementPage {
  @Param @Require page: LegalPage;

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: CouliSpacing.space4 }) {
          Text(this.page.title + ' · v' + this.page.version)
            .attributeModifier(new CouliTextModifier(CouliTypography.title, CouliColors.textPrimary))
            .width('100%')
          Text(this.page.text)
            .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary))
            .width('100%')
            .id('agreement_offline_text')
        }
        .width('100%')
        .padding(CouliSpacing.space5)
      }
      .align(Alignment.TopStart)
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Auto)
    }
    .title(this.page.title)
    .backgroundColor(CouliColors.backgroundCanvas)
    .onBackPressed((): boolean => false)
  }
}
