import { ConfigSnapshot, ConfigStore, H5Route, LegalPage, RouteDestination } from 'core';
import { DefaultTexts } from 'generated';
import { CouliButton, CouliColors, CouliSpacing, CouliTypography } from 'designsystem';
import { AppClientCore } from '../clientcore/AppClientCore';
import { AppNetwork } from '../network/AppNetwork';
import { AppPrivacy } from '../privacy/AppPrivacy';
import { AppRouting } from '../routing/AppRouting';
import { BundledLegal } from '../privacy/BundledLegal';
import { LocalAgreementPage } from '../privacy/LocalAgreementPage';
import { AppBridge } from './AppBridge';
import { AppWebPage } from './WebPages';

/** 路由无法打开时只给用户可操作的提示，不显示路由名、参数或诊断信息。 */
@ComponentV2
export struct RouteStatusPage {
  @Param messageKey: string = 'web_page.maintenance';
  @Param retry: boolean = false;
  @Event onRetry: () => void = (): void => {};

  build() {
    NavDestination() {
      Column({ space: CouliSpacing.space4 }) {
        Text(DefaultTexts.text(this.messageKey) ?? '')
          .fontSize(CouliTypography.body.fontSize)
          .fontColor(CouliColors.textPrimary)
          .textAlign(TextAlign.Center)
          .id('route_status_message')
        CouliButton({
          text: DefaultTexts.text(this.retry ? 'external_page.retry' : 'web_page.back') ?? '',
          buttonId: 'route_status_action',
          onTap: (): void => {
            if (this.retry) {
              this.onRetry();
            } else if (!AppPrivacy.shared.blocksBack) {
              this.queryNavigationInfo()?.pathStack.pop();
            }
          }
        })
      }
      .width('100%')
      .height('100%')
      .padding(CouliSpacing.space5)
      .justifyContent(FlexAlign.Center)
    }
    .title('')
    .backgroundColor(CouliColors.backgroundCanvas)
    .onBackPressed((): boolean => AppPrivacy.shared.blocksBack)
  }
}

/** 仅挂接 Router 已放行的目标。签名配置可能晚于第一次点击到达。 */
@ComponentV2
export struct AppH5Destination {
  @Param name: string = '';
  @Param destination: RouteDestination | null = null;
  @Param fromForceUpdate: boolean = false;
  @Local offline: LegalPage | null = null;
  @Local target: H5Route | null = null;
  private unsubscribe: (() => void) | null = null;

  aboutToAppear(): void {
    this.offline = BundledLegal.offline(this.name, this.destination, AppRouting.shared.privacyState);
    if (this.offline !== null) {
      return;
    }
    const store: ConfigStore | null = AppClientCore.shared.config;
    if (store !== null) {
      this.unsubscribe = store.subscribe((_snapshot: ConfigSnapshot): void => this.refresh(store));
    }
  }

  aboutToDisappear(): void {
    this.unsubscribe?.();
    this.unsubscribe = null;
  }

  private refresh(store: ConfigStore): void {
    const trusted: string[] = AppBridge.trustedOrigins();
    const next: H5Route = H5Route.resolve(this.name, this.destination, AppNetwork.appVersion,
      (key: string): string | null => store.value(key), trusted);
    // 不在用户填写表单时切换版本。撤销白名单或维护开关生效时立即卸载旧页面。
    if (this.target !== null && this.target.url.length > 0 && next.url.length > 0) {
      if (!this.target.stillTrusted(trusted)) {
        this.target = null;
      }
      return;
    }
    this.target = next;
  }

  private retry(): void {
    const store: ConfigStore | null = AppClientCore.shared.config;
    if (store !== null) {
      this.refresh(store);
      store.requestFresh();
    }
  }

  build() {
    if (this.offline !== null) {
      LocalAgreementPage({ page: this.offline })
    } else if (this.target !== null && this.target.url.length > 0) {
      AppWebPage({ url: this.target.url, route: this.name, fromForceUpdate: this.fromForceUpdate })
    } else if (this.target !== null && this.target.maintenance) {
      RouteStatusPage()
    } else {
      RouteStatusPage({ messageKey: 'h5.load_failed', retry: true, onRetry: (): void => this.retry() })
    }
  }
}
