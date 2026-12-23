import { CouliLayout, CouliSpacing } from 'designsystem';

/** 标题与返回由 NavDestination 提供。账户核实和副本页共用正文滚动区。 */
@ComponentV2
export struct IdentityContent {
  @Param @Require scrollId: string;
  @BuilderParam content: () => void = emptyContent;

  build() {
    Scroll() {
      Column({ space: CouliSpacing.space3 }) {
        this.content()
      }
      .width('100%')
      .constraintSize({ maxWidth: CouliLayout.maxContentWidth })
      .padding(CouliSpacing.space4)
      .alignItems(HorizontalAlign.Start)
    }
    .id(this.scrollId)
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
  }
}

@Builder
function emptyContent() {
}
