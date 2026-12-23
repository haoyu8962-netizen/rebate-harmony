import { common } from '@kit.AbilityKit';
import { ApiClientSearchPort, DataCopies, DataCopySaver, MeDraftTexts, MeLevel, PurchaseDeps, Reverify, ThirdPartyAuthAdapter } from 'core';
import { CouliColors } from 'designsystem';
import { DataCopyView, ReverifyView } from 'me';
import { BuildVariant } from 'entry/ets/variant/BuildVariant';
import { HuaweiAccountAuth } from '../login/HuaweiAccountKit';
import { AppNetwork } from '../network/AppNetwork';
import { AppPrivacy } from '../privacy/AppPrivacy';
import { AppRouting } from '../routing/AppRouting';
import { AppMe } from './AppMe';
import { DataCopyFile } from './DataCopyFile';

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
    .title(MeDraftTexts.text('reverify.title'))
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

/** 封禁说明页只需要列表，没有存储出口。本人副本不以 full 作为额外门槛，注销冷静期仍可按契约访问。 */
export function ownCopies(identity: string, saver: DataCopySaver | null = null): DataCopies | null {
  const client = AppNetwork.client;
  if (!client || !identity || !AppMe.routeAvailable('DataCopy')) {
    return null;
  }
  const scope = client.captureScope();
  const current = (): boolean => client === AppNetwork.client && client.scopeValid(scope) &&
    identity === AppMe.scopeKey() && AppMe.level() === MeLevel.MEMBER && AppMe.routeAvailable('DataCopy');
  return current() ? new DataCopies(new ApiClientSearchPort(client), current, saver,
    (): number => client.serverNow()) : null;
}

@ComponentV2
export struct AppDataCopyPage {
  @Local private flow: DataCopies | null = null;

  aboutToAppear(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.flow = ownCopies(AppMe.scopeKey(), new DataCopyFile(context));
    AppMe.shared.attachUi(this.getUIContext());
  }

  build() {
    NavDestination() {
      if (this.flow !== null) {
        DataCopyView({ flow: this.flow, contact: () => AppMe.shared.openCustomerService() })
      }
    }
    .title(MeDraftTexts.text('data_copy.title'))
    .backgroundColor(CouliColors.backgroundCanvas)
    .onShown(() => {
      if (this.flow === null) {
        this.queryNavigationInfo()?.pathStack.pop();
      } else if (this.flow.phase === 'loading') {
        this.flow.load();
      }
    })
    .onWillDisappear(() => this.flow?.leave())
    .onBackPressed((): boolean => AppPrivacy.shared.blocksBack)
  }
}
