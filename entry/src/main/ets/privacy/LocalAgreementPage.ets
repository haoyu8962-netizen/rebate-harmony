import { webview } from '@kit.ArkWeb';
import { util } from '@kit.ArkTS';
import { LegalPage, RequestSigner } from 'core';
import { DefaultTexts } from 'generated';
import { CouliColors, CouliSpacing } from 'designsystem';

/** 不接受远端 URL、不开 JS 桥。由已安装且摘要匹配的静态 HTML 生成内存文档。 */
@ComponentV2
export struct LocalAgreementPage {
  @Param @Require page: LegalPage;
  @Local failed: boolean = false;
  private controller: webview.WebviewController = new webview.WebviewController();

  private display(): void {
    try {
      const data = new util.Base64Helper().encodeToStringSync(RequestSigner.utf8(this.page.html));
      this.controller.loadData(data, 'text/html', 'base64');
    } catch (_) {
      this.failed = true;
    }
  }

  build() {
    NavDestination() {
      if (this.failed) {
        Text(DefaultTexts.text('state.load_failed.desc') ?? '')
          .fontColor(CouliColors.textPrimary)
          .padding(CouliSpacing.space4)
      } else {
        Web({ src: 'about:blank', controller: this.controller })
          .javaScriptAccess(false)
          .fileAccess(false)
          .domStorageAccess(false)
          .blockNetwork(true)
          .onControllerAttached((): void => this.display())
          .width('100%')
          .height('100%')
          .id('agreement_offline_text')
      }
    }
    .title(this.page.title)
    .backgroundColor(CouliColors.backgroundCanvas)
    .onBackPressed((): boolean => false)
  }
}
