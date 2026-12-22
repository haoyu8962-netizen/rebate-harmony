import { ClientEvents, ExternalPageOptions, H5Route, RouteDestination } from 'core';
import {
  CouliButton, CouliColors, CouliShadowMask, CouliSpacing
} from 'designsystem';
import { ShareImageViewer } from 'designsystem/Share';
import { TradeKeys, TradeOverlay } from '../trade/TradeOverlay';
import { TradeDraftTexts } from '../trade/TradeDraftTexts';
import { ShareDraftTexts } from '../share/ShareDraftTexts';
import { NativeWebActions } from './NativeWebActions';
import { WebDraftTexts } from './WebDraftTexts';
import { ExternalWebConfig, ExternalWebView, TrustedWebConfig, TrustedWebView } from 'web';
import { AppClientCore } from '../clientcore/AppClientCore';
import { AppBridge } from './AppBridge';
import { exitOwnInstance, OwnNavInstance } from '../wallet/WalletPages';

/** RouteDestination 里的 url 参数（Router 已按 routes.json 与目标白名单校验）。 */
export function destinationUrl(param: Object): string {
  if (param instanceof RouteDestination) {
    const url: Object | undefined = (param as RouteDestination).params['url'];
    return typeof url === 'string' ? url as string : '';
  }
  return '';
}

/**
 * 路由 WebPage：可信容器（原生标题栏由容器自己画）。系统返回键或返回手势交给容器（R1-11）：网页有历史时后退，没有才关闭；
 * 两个页面都必须接 onBackPressed（tools/ci/lint.py HM-LINT-8）。
 */
@ComponentV2
export struct AppWebPage {
  @Param url: string = '';
  @Param route: string = 'WebPage';
  @Param fromForceUpdate: boolean = false;
  private config: TrustedWebConfig | null = null;
  /** 网页随时可能要求关闭（nav.close）：只关自己这一页，被盖住时不弹掉上面的页。 */
  private readonly own: OwnNavInstance = new OwnNavInstance();
  private readonly actions: NativeWebActions = new NativeWebActions();

  aboutToAppear(): void {
    this.config = AppBridge.trustedConfig(this.url, this.fromForceUpdate, (): void => {
      exitOwnInstance(this.own);
    });
    this.config.host.page = this.route;
    if (H5Route.matches(this.route)) {
      const page: string = this.route;
      this.config.onBlank = (): void => {
        AppClientCore.shared.track(ClientEvents.h5WhiteScreen(page));
      };
    }
    this.actions.bind(this.config.host, this.getUIContext());
  }

  aboutToDisappear(): void {
    this.dispose();
  }

  private dispose(): void {
    const current: TrustedWebConfig | null = this.config;
    if (current !== null) {
      this.config = null;
      this.actions.show(false);
      current.teardown();
      this.actions.clear();
      AppBridge.trustedClosed(current);
    }
  }

  build() {
    NavDestination() {
      Stack() {
        if (this.config !== null) {
          TrustedWebView({ config: this.config })
        }
        if (this.actions.preview.items.length > 0) {
          ShareImageViewer({
            items: this.actions.preview.items, index: this.actions.preview.index, selectable: false,
            positionText: this.actions.preview.position('product.gallery.position'),
            positionA11y: this.actions.preview.position('product.gallery.position.a11y'),
            closeText: ShareDraftTexts.text('share.viewer.close'),
            failedText: ShareDraftTexts.text('share.images.failed'), retryText: ShareDraftTexts.text('share.retry'),
            onClose: () => this.actions.preview.close(), onIndexChange: (index: number) => this.actions.preview.move(index),
            onRetry: (index: number) => this.actions.preview.move(index)
          })
        }
        if (this.actions.trade.overlay.visible) {
          TradeOverlay({ model: this.actions.trade.overlay })
        } else if (this.actions.busy.length > 0 || this.actions.trade.busy) {
          Column({ space: CouliSpacing.space3 }) {
            LoadingProgress().width(32).height(32).color(CouliColors.textInverse)
            CouliButton({
              text: this.actions.trade.busy ? TradeDraftTexts.text(TradeKeys.OPENING_CANCEL) :
                (this.actions.busy === 'save' ? WebDraftTexts.CANCEL_SAVE : WebDraftTexts.CANCEL_SHARE),
              buttonId: 'web_media_cancel', onTap: () => this.actions.clear()
            })
          }
          .justifyContent(FlexAlign.Center)
          .width('100%')
          .height('100%')
          .backgroundColor(CouliShadowMask.color)
          .hitTestBehavior(HitTestMode.Block)
        }
      }
      .width('100%')
      .height('100%')
    }
    .hideTitleBar(true)
    .backgroundColor(CouliColors.backgroundCanvas)
    .onReady((ctx: NavDestinationContext): void => this.own.ready(ctx))
    .onBackPressed((): boolean => this.actions.back() || (this.config !== null && this.config.systemBack()))
    // F-X-25：被别的页面压着时，切号清理的新 Web 可能等不到挂上——按延期处理，不判失败（D10-279 b）。
    .onShown((): void => {
      this.actions.show(true);
      this.config?.hostVisible(true);
    })
    .onHidden((): void => {
      this.actions.show(false);
      this.config?.hostVisible(false);
    })
    // 共性 47：路由一确定出栈就同步撤销调用、停止加载（onWillDisappear 早于退场动画；只被盖住时不触发）。
    .onWillDisappear((): void => this.dispose())
  }
}

/**
 * 路由 ExternalPage：第三方页容器（标题栏固定显示主机名）。路由参数整体交给容器（R3-03）：url、主机名下方的副标题 title、
 * 标题栏配色 nav_style（core ExternalPageOptions.fromDestination 取值）。
 */
@ComponentV2
export struct AppExternalPage {
  @Param options: ExternalPageOptions = new ExternalPageOptions('');
  private config: ExternalWebConfig | null = null;
  private readonly own: OwnNavInstance = new OwnNavInstance();

  aboutToAppear(): void {
    this.config = AppBridge.externalConfig(this.options, (): void => {
      exitOwnInstance(this.own);
    });
  }

  build() {
    NavDestination() {
      if (this.config !== null) {
        ExternalWebView({ config: this.config })
      }
    }
    .hideTitleBar(true)
    .backgroundColor(CouliColors.backgroundCanvas)
    .onReady((ctx: NavDestinationContext): void => this.own.ready(ctx))
    .onBackPressed((): boolean => this.config !== null && this.config.systemBack())
    // 共性 47：路由一确定出栈就同步撤销调用、停止加载（onWillDisappear 早于退场动画；只被盖住时不触发）。
    .onHidden((): void => this.config?.hooks.cancelProduct())
    .onWillDisappear((): void => {
      this.config?.teardown();
    })
  }
}
