/**
 * 卡片底图（SVG 装饰层），用法 `.background(couliCardArt($r(...)))`。
 * 不用 backgroundImage：它不画 SVG，卡面会只剩透明底，浅色模式下白字落在白底上（模拟器实拍）。
 * 随卡片尺寸拉伸，不参与卡片测量、触控、焦点与读屏。
 */
@Builder
export function couliCardArt(art: Resource, radius: number = 0) {
  Image(art)
    .width('100%')
    .height('100%')
    .objectFit(ImageFit.Fill)
    .borderRadius(radius)
    .draggable(false)
    .focusable(false)
    .hitTestBehavior(HitTestMode.None)
    .accessibilityLevel('no')
}
