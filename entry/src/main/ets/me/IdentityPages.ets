import { ApiClientSearchPort, MeLevel, PurchaseDeps, Reverify, ThirdPartyAuthAdapter } from 'core';
import { CouliColors } from 'designsystem';
import { ReverifyView } from 'me';
import { BuildVariant } from 'entry/ets/variant/BuildVariant';
import { HuaweiAccountAuth } from '../login/HuaweiAccountKit';
import { AppNetwork } from '../network/AppNetwork';
import { AppPrivacy } from '../privacy/AppPrivacy';
import { AppRouting } from '../routing/AppRouting';
import { AppMe } from './AppMe';

@ComponentV2
export struct AppReverifyPage {
  @Local private flow: Reverify | null = null;
  @Local private visible: boolean = false;

  aboutToAppear(): void {
    const client = AppNetwork.client;
    if (client === null) {
      return;
    }
    const scope = client.captureScope();
    const current = (): boolean => client === AppNetwork.client && client.scopeValid(scope) &&
      AppMe.level() === MeLevel.MEMBER && AppMe.sessionFull() && AppMe.routeAvailable('Reverify');
    const debugOrUnavailable = BuildVariant.huaweiAdapter();
    const huawei: ThirdPartyAuthAdapter = debugOrUnavailable.adapterAvailable() ? debugOrUnavailable :
      new HuaweiAccountAuth(current, true);
    const flow = new Reverify(new ApiClientSearchPort(client), current, [BuildVariant.wechatAdapter(), huawei],
      (): string => PurchaseDeps.uuid());
    flow.onPassed = (): void => {
      if (current() && this.visible && this.flow === flow) {
        this.back();
      }
    };
    this.flow = flow;
    AppMe.shared.attachUi(this.getUIContext());
  }

  private back(): void {
    const paths = AppRouting.shared.navigator.pathNames();
    if (paths[paths.length - 1] === 'Reverify' && !AppPrivacy.shared.blocksBack) {
      this.queryNavigationInfo()?.pathStack.pop();
    }
  }

  build() {
    NavDestination() {
      if (this.flow !== null && this.visible) {
        ReverifyView({
          flow: this.flow, goBack: () => this.back(), contact: () => AppMe.shared.openCustomerService()
        })
      }
    }
    .hideTitleBar(true)
    .backgroundColor(CouliColors.backgroundCanvas)
    .onShown(() => {
      this.visible = true;
      if (this.flow === null || !AppMe.sessionFull()) {
        this.back();
      } else if (this.flow.mode === 'loading') {
        this.flow.load();
      }
    })
    .onHidden(() => {
      this.visible = false;
    })
    .onWillDisappear(() => this.flow?.leave())
    .onBackPressed((): boolean => AppPrivacy.shared.blocksBack)
  }
}
