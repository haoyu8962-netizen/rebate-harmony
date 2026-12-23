import { AlbumSaver } from './PhotoLibrary';
import { common } from '@kit.AbilityKit';
import { RouteDestination, SavedPhotos, ShareHandoffPayload, ShareImageLoader } from 'core';
import { CouliColors, CouliToast } from 'designsystem';
import { ProductShareKeys, ProductShareView } from 'product';
import { AppMe } from '../me/AppMe';
import { AppRouting } from '../routing/AppRouting';
import { AppTrade } from '../trade/AppTrade';
import { AppPrivacy } from '../privacy/AppPrivacy';
import { AppShare, PRODUCT_SHARE_ROUTE, SharePageBinding } from './AppShare';
import { ShareDraftTexts } from './ShareDraftTexts';

/**
 * 路由 ProductShare（APP-13s / HM-10s）：参数 platform、product_key（必填）、link_id（来源，可选；作 source_link_id 只记来源）。
 * 用系统标题栏（返回键与返回手势系统处理）。页面一确定出栈（onWillDisappear）就作废在途的生成请求与取图，之后再进是新页面、新幂等键。
 * 打开系统分享面板、去授权再回来时本页实例仍在：选择与编辑都保留；从授权管理回来按新键重新生成（30101 / 30111）。
 */
@ComponentV2
export struct AppProductSharePage {
  @Param param: Object = new RouteDestination(PRODUCT_SHARE_ROUTE);
  private readonly album = new AlbumSaver();
  private readonly savedPhotos = new SavedPhotos();
  private binding: SharePageBinding | null = null;
  private off: (() => void) | null = null;

  aboutToAppear(): void {
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    const binding: SharePageBinding = AppShare.shared.bind(this.param, context === undefined ? null : context);
    binding.config.onLeave = (): void => {
      if (binding.controller.loading) {
        binding.controller.activity?.cancelGeneration();
      }
      this.queryNavigationInfo()?.pathStack.pop();
    };
    binding.config.onAuthorize = (): void => {
      AppShare.shared.authorize(binding);
    };
    const canHandOff: () => boolean = (): boolean => binding.controller.actionsEnabled()
      && AppShare.shared.available() && !AppPrivacy.shared.blocksBack
      && AppTrade.shared.platformStatus(binding.controller.params.platform) === 'on';
    binding.config.onCopy = (text: string, tokenOnly: boolean): void => {
      if (canHandOff()) {
        const hasTpwd = (binding.controller.snapshot.materials?.tpwd ?? '').length > 0;
        AppShare.shared.copy(this.getUIContext(), text, canHandOff, (): void => {
          binding.controller.activity?.copied(tokenOnly, hasTpwd);
        });
      }
    };
    binding.config.cancelSave = (): void => this.album.cancel();
    binding.config.onSave = async (loader: ShareImageLoader, selected: number[], single: boolean): Promise<void> => {
      const ability = this.abilityContext();
      const source = binding.controller.snapshot.materials;
      if (ability === null || source === null || !canHandOff()) {
        return;
      }
      const urls = source.materialUrls();
      const selection = this.savedPhotos.pending(urls, selected);
      if (selection.length === 0) {
        CouliToast.show(this.getUIContext(),
          ShareDraftTexts.text(single ? 'share.save_images.dedup_one' : 'share.save_images.dedup_all'));
        return;
      }
      const chosen = selection.map((i: number): string => urls[i]);
      const valid = (): boolean => this.binding === binding && binding.controller.snapshot.materials === source
        && canHandOff();
      try {
        const summary = await this.album.save(ability, chosen, valid, loader, selection);
        if (summary !== null) {
          this.savedPhotos.record(chosen, summary);
        }
        if (valid() && summary !== null) {
          binding.controller.activity?.saved(summary);
        }
        if (valid() && summary !== null && summary.cancelled !== summary.total) {
          CouliToast.show(this.getUIContext(), ShareDraftTexts.format(summary.key, summary.vars()));
        }
      } catch (error) {
        if (valid()) {
          CouliToast.show(this.getUIContext(), ShareDraftTexts.text('share.save_images.failed'));
        }
      }
    };
    binding.config.onShare = (payload: ShareHandoffPayload, loader: ShareImageLoader | null): void => {
      if (canHandOff()) {
        AppShare.shared.share(this.abilityContext(), this.getUIContext(), payload, loader,
          canHandOff, binding.controller.activity);
      }
    };
    this.binding = binding;
    const owner: string = AppMe.scopeKey();
    this.off = AppMe.shared.session.subscribe((): void => {
      if (owner !== AppMe.scopeKey() || !AppShare.shared.available()) {
        this.album.cancel();
        binding.controller.leave();
        AppRouting.shared.navigator.remove(PRODUCT_SHARE_ROUTE);
      }
    });
  }

  private abilityContext(): common.UIAbilityContext | null {
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    return context === undefined ? null : context as common.UIAbilityContext;
  }

  build() {
    NavDestination() {
      if (this.binding !== null) {
        ProductShareView({ config: this.binding.config })
      }
    }
    .title(ShareDraftTexts.text(ProductShareKeys.TITLE))
    .backgroundColor(CouliColors.backgroundCanvas)
    .onBackPressed((): boolean => {
      if (AppPrivacy.shared.blocksBack) {
        return true;
      }
      if (this.binding !== null && this.binding.controller.review !== null) {
        this.binding.controller.cancelReview();
        return true;
      }
      if (this.binding?.controller.loading) {
        this.binding.controller.activity?.cancelGeneration();
      }
      return false;
    })
    .onShown((): void => {
      if (this.binding !== null) {
        AppShare.shared.shown(this.binding);
      }
    })
    .onWillDisappear((): void => {
      this.album.cancel();
      this.off?.();
      this.off = null;
      if (this.binding !== null) {
        AppShare.shared.unbind(this.binding);
      }
    })
  }
}
