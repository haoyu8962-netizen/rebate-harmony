import {
  ApiClientSearchPort, LinkLanding, MeSessionAware, PurchasePhase, PurchaseState, RouteDestination, TradeJson
} from 'core';
import { CouliColors, ProductCardData } from 'designsystem';
import { LinkLandingView } from 'product';
import { AppClipboard } from '../clipboard/AppClipboard';
import { ReadOnlyCardPresenter } from '../home/AppHome';
import { AppMe } from '../me/AppMe';
import { AppNetwork } from '../network/AppNetwork';
import { AppPrivacy } from '../privacy/AppPrivacy';
import { SearchDraftTexts } from '../search/SearchDraftTexts';
import { AppTrade } from '../trade/AppTrade';
import { PageTradeEnv, TradeBinder, TradeCardHost } from '../trade/TradeBinder';
import { TradeOverlay } from '../trade/TradeOverlay';

class LandingHost implements MeSessionAware, TradeCardHost {
  private readonly flow: LinkLanding;

  constructor(flow: LinkLanding) {
    this.flow = flow;
  }

  resetForSession(): void {
    this.flow.resetForSession();
  }

  updateCard(target: Record<string, Object>, transform: (card: Record<string, Object>) => Record<string, Object>): void {
    this.flow.updateCard(target, transform);
  }

  refetchCard(target: Record<string, Object>,
    merge: (current: Record<string, Object>, fresh: Record<string, Object>) => Record<string, Object>): void {
    this.flow.refetchCard(target, merge);
  }
}

@ComponentV2
export struct AppLinkLandingPage {
  @Param param: Object = new RouteDestination('LinkLanding');
  @Local private flow: LinkLanding | null = null;
  private host: LandingHost | null = null;
  private trade: TradeBinder | null = null;

  aboutToAppear(): void {
    const client = AppNetwork.client;
    if (client === null) {
      return;
    }
    const id = this.param instanceof RouteDestination ?
      TradeJson.text((this.param as RouteDestination).params, 'link_id') ?? '' : '';
    const flow = new LinkLanding(new ApiClientSearchPort(client), id, (): boolean =>
      client === AppNetwork.client && AppPrivacy.shared.credentialsReadable() && AppMe.routeAvailable('LinkLanding'),
      (platform: string): string => AppTrade.shared.platformStatus(platform));
    this.flow = flow;
    const host = new LandingHost(flow);
    this.host = host;
    AppMe.shared.session.add(host);
    const trade = new TradeBinder(AppTrade.shared.purchaseController(new PageTradeEnv(host)));
    this.trade = trade;
    trade.attachUi(this.getUIContext());
    trade.controller.onLandingInvalid = (): void => flow.invalidate();
    trade.onState = (state: PurchaseState, modal: boolean): void => {
      AppClipboard.shared.purchaseModal(trade.controller, 'LinkLanding', modal);
      flow.timedOut = state.phase === PurchasePhase.TIMEOUT;
      flow.blocked = state.rateLimited || modal;
      flow.refreshStatus();
      if (state.notInstalled) {
        const vars = new Map<string, string>();
        vars.set('platform_name', SearchDraftTexts.text('platform.' + state.platform));
        flow.hint = SearchDraftTexts.format(state.notInstalledCopied ? 'link_landing.copied' :
          'link_landing.install', vars);
      } else {
        flow.hint = '';
      }
    };
    flow.load();
  }

  private buy(): void {
    const trade = this.trade;
    if (trade !== null && !AppPrivacy.shared.blocksBack) {
      this.flow?.buy((card: Record<string, Object>): void => trade.controller.buy(card, 'LinkLanding.bottom.buy'));
    }
  }

  private leave(): void {
    if (this.host !== null) {
      AppMe.shared.session.remove(this.host);
      this.host = null;
    }
    this.flow?.leave();
    if (this.trade !== null) {
      AppTrade.shared.release(this.trade.controller);
      this.trade = null;
    }
  }

  build() {
    NavDestination() {
      Stack() {
        if (this.flow !== null) {
          LinkLandingView({
            flow: this.flow, text: (key: string): string => SearchDraftTexts.text(key),
            present: (card: Record<string, Object>): ProductCardData => ReadOnlyCardPresenter.shared.productCard(card),
            purchase: () => this.buy(), retry: () => this.trade?.controller.retryAfterTimeout(),
            cancel: () => this.trade?.controller.dismissTimeout()
          })
        }
        if (this.trade !== null) {
          TradeOverlay({ model: this.trade.overlay })
        }
      }
      .width('100%')
      .height('100%')
    }
    .title(SearchDraftTexts.text('product.title'))
    .backgroundColor(CouliColors.backgroundCanvas)
    .onBackPressed((): boolean => AppPrivacy.shared.blocksBack || (this.trade !== null && this.trade.overlay.back()))
    .onShown(() => {
      if (this.trade !== null) {
        AppTrade.shared.pageVisible(this.trade.controller, true);
        this.flow?.refreshStatus();
      } else {
        this.queryNavigationInfo()?.pathStack.pop();
      }
    })
    .onHidden(() => {
      if (this.trade !== null) {
        AppTrade.shared.pageVisible(this.trade.controller, false);
      }
    })
    .onWillDisappear(() => this.leave())
  }
}
