import { common } from '@kit.AbilityKit';
import {
  BridgeCall, BridgeCode, BridgeDevice, BridgeHost, BridgeResult, CustomerServiceEntry, InstalledState, JumpTypes
} from 'core';
import { CouliToast } from 'designsystem';
import { AppQueries } from 'generated';
import { AppMe } from '../me/AppMe';
import { AlbumSaver } from '../share/PhotoLibrary';
import { ShareDraftTexts } from '../share/ShareDraftTexts';
import { HarmonyJumpPorts } from '../trade/HarmonyJumpPorts';
import { AppBridge } from './AppBridge';
import { WebTrade } from './WebTrade';
import { WebPreview, WebShare } from './WebMedia';

/** 每个可信容器各一份。所有入口都在 BridgeHost 完成协议和强更检查后运行。 */
@ObservedV2
export class NativeWebActions {
  readonly preview = new WebPreview();
  readonly trade = new WebTrade();
  @Trace busy: string = '';
  private readonly jumps = new HarmonyJumpPorts();
  private readonly album = new AlbumSaver();
  private sharing: WebShare | null = null;
  private service: (() => boolean) | null = null;
  private visible: boolean = true;
  private revision: number = 0;

  bind(host: BridgeHost, ui: UIContext): void {
    const context = ui.getHostContext() as common.UIAbilityContext;
    if (!context) {
      return;
    }
    this.jumps.attach(context);
    const expired = host.onCallExpired;
    host.onCallExpired = (valid: () => boolean): void => {
      expired(valid);
      if (this.service === valid) {
        this.cancelService();
      }
    };
    host.onPageChanged = (): void => this.clear();
    const purchase = (call: BridgeCall): Promise<BridgeResult> => this.free(call) ?
      this.trade.start(call, ui, AppBridge.linkPatterns(), host.page) : Promise.resolve(BridgeResult.fail(BridgeCode.NATIVE_ERROR));
    host.register('trade.authorize', purchase);
    host.register('trade.convertAndOpen', purchase);
    host.register('media.saveImage', (call: BridgeCall): Promise<BridgeResult> => this.save(context, ui, call));
    host.register('media.previewImage', (call: BridgeCall): Promise<BridgeResult> =>
      Promise.resolve(this.free(call) ? this.preview.start(context, call) : BridgeResult.fail(BridgeCode.CANCELLED)));
    host.register('share.open', (call: BridgeCall): Promise<BridgeResult> => this.share(context, ui, call));
    host.register('cs.open', (call: BridgeCall): Promise<BridgeResult> => this.support(call));
    host.register('ext.openApp', (call: BridgeCall): Promise<BridgeResult> => this.external(call));
    host.register('ext.openBrowser', async (call: BridgeCall): Promise<BridgeResult> => {
      if (!this.free(call)) {
        return BridgeResult.fail(BridgeCode.CANCELLED);
      }
      return await this.jumps.openBrowser(call.params['url'] as string) ? BridgeResult.ok() :
        BridgeResult.fail(BridgeCode.NATIVE_ERROR);
    });
  }

  private free(call: BridgeCall): boolean {
    return this.visible && call.valid() && !this.trade.busy && !this.busy && this.preview.items.length === 0 && this.service === null;
  }

  private async save(context: common.UIAbilityContext, ui: UIContext, call: BridgeCall): Promise<BridgeResult> {
    if (!this.free(call)) {
      return BridgeResult.fail(BridgeCode.CANCELLED);
    }
    const revision = ++this.revision;
    const active = (): boolean => revision === this.revision && call.valid() && this.visible;
    this.busy = 'save';
    try {
      const result = await this.album.save(context, call.params['urls'] as string[], active);
      if (active() && result !== null && result.cancelled !== result.total) {
        CouliToast.show(ui, ShareDraftTexts.format(result.key, result.vars()));
      }
      return BridgeDevice.images(result);
    } finally {
      if (this.revision === revision) {
        this.busy = '';
      }
    }
  }

  private async share(context: common.UIAbilityContext, ui: UIContext, call: BridgeCall): Promise<BridgeResult> {
    if (!this.free(call)) {
      return BridgeResult.fail(BridgeCode.CANCELLED);
    }
    const session = new WebShare();
    this.sharing = session;
    this.busy = 'share';
    try {
      return await session.run(context, ui, call);
    } finally {
      if (this.sharing === session) {
        this.sharing = null;
        this.busy = '';
      }
    }
  }

  private async support(call: BridgeCall): Promise<BridgeResult> {
    if (!this.free(call)) {
      return BridgeResult.fail(BridgeCode.CANCELLED);
    }
    const entry: CustomerServiceEntry | null = AppMe.shared.customerService;
    if (entry === null) {
      AppMe.shared.openCustomerService();
      return BridgeDevice.flag('opened', false);
    }
    this.service = call.valid;
    try {
      return BridgeDevice.flag('opened', await entry.openFromWeb(call.valid));
    } finally {
      if (this.service === call.valid) {
        this.service = null;
      }
    }
  }

  private async external(call: BridgeCall): Promise<BridgeResult> {
    const target = call.params['target'] as string;
    const url = call.params['url'] as string;
    const schemes = AppQueries.HARMONY_SCHEMES[target];
    if (!schemes || !schemes.length) {
      return BridgeDevice.app(false, InstalledState.UNKNOWN);
    }
    if (!BridgeDevice.declaredScheme(url, schemes)) {
      return BridgeResult.fail(BridgeCode.FORBIDDEN);
    }
    if (!this.free(call)) {
      return BridgeResult.fail(BridgeCode.CANCELLED);
    }
    const installed = this.jumps.installed(target);
    const opened = installed !== InstalledState.FALSE && await this.jumps.launchApp(JumpTypes.SCHEME, url);
    return BridgeDevice.app(opened, installed);
  }

  private cancelService(): void {
    if (this.service !== null) {
      AppMe.shared.customerService?.cancelWeb(this.service);
      this.service = null;
    }
  }

  back(): boolean {
    if (this.trade.back()) {
      return true;
    }
    if (!this.busy && this.preview.items.length === 0) {
      return false;
    }
    this.clear();
    return true;
  }

  show(visible: boolean): void {
    this.visible = visible;
    this.trade.show(visible);
    if (!visible) {
      this.clearMedia();
    }
  }

  clear(): void {
    this.trade.cancel();
    this.clearMedia();
  }

  private clearMedia(): void {
    this.revision++;
    this.album.cancel();
    this.sharing?.cancel();
    this.sharing = null;
    this.preview.close();
    this.cancelService();
    this.busy = '';
  }
}
