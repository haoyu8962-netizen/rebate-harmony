import {
  ApiResult, BridgeCall, BridgeCode, BridgeJson, BridgeResult, BridgeTrade, GuardDecisionKind, JumpOutcome,
  OpenErrorAction, OpenPurchaseController, PURCHASE_ON, PurchaseDeps, PurchaseState, SearchApiPort, WebTradePort,
  withTrace6
} from 'core';
import { CouliToast } from 'designsystem';
import { AppClientCore } from '../clientcore/AppClientCore';
import { AppClipboard } from '../clipboard/AppClipboard';
import { AppRouting } from '../routing/AppRouting';
import { AppTrade } from '../trade/AppTrade';
import { PageTradeEnv, TradeBinder, TradeCardHost } from '../trade/TradeBinder';
import { TradeDraftTexts } from '../trade/TradeDraftTexts';
import { TradeOverlayModel } from '../trade/TradeOverlay';

/** 网页不是原生商品列表；用响应产生的本次报价供确认框使用，不向网页泄露报价或跳转计划。 */
class ConversionCard implements TradeCardHost {
  updateCard(_target: BridgeJson, _transform: (card: BridgeJson) => BridgeJson): void {}

  refetchCard(_target: BridgeJson, _merge: (current: BridgeJson, fresh: BridgeJson) => BridgeJson): void {}
}

@ObservedV2
export class WebTrade implements WebTradePort {
  readonly api: SearchApiPort = AppTrade.shared.api;
  @Trace busy: boolean = false;
  @Trace overlay: TradeOverlayModel = new TradeOverlayModel();
  private session: BridgeTrade | null = null;
  private current: BridgeCall | null = null;
  private ui: UIContext | null = null;
  private authReturn: ((ok: boolean) => void) | null = null;
  private wasHidden: boolean = false;
  private visible: boolean = true;
  private controller: OpenPurchaseController | null = null;
  private timer: number = -1;
  private readonly background = (): void => {
    if (this.authReturn === null && this.controller === null) {
      this.cancel();
    }
  };

  async start(call: BridgeCall, ui: UIContext, patterns: string | null, page: string): Promise<BridgeResult> {
    if (!this.visible || !call.valid() || this.busy || !AppTrade.shared.beginWeb(this.background)) {
      // 锁定契约未定义 90409，沿用其已有的原生拒绝码。
      return BridgeResult.fail(BridgeCode.NATIVE_ERROR);
    }
    this.busy = true;
    this.current = call;
    this.ui = ui;
    const session = new BridgeTrade(call, this);
    session.onConverted = (): void => {
      AppClientCore.shared.usage.converted(page);
    };
    this.session = session;
    // 长时间未返回也不能永久占用购买入口；失效后用户重新点击。
    this.timer = setTimeout((): void => this.cancel(), 600000);
    try {
      return call.method === 'trade.authorize' ? await session.authorize() : await session.convert(patterns);
    } finally {
      if (this.session === session) {
        this.cancel();
      }
    }
  }

  active(): boolean {
    return this.visible && this.busy && this.current !== null && this.current.valid() && AppTrade.loggedIn();
  }

  allowed(platform: string): boolean {
    return AppTrade.shared.platformStatus(platform) === PURCHASE_ON;
  }

  key(): string {
    return PurchaseDeps.uuid();
  }

  async authorize(platform: string): Promise<boolean> {
    if (!this.active() || this.authReturn !== null ||
      (this.current?.method === 'trade.convertAndOpen' && !AppTrade.shared.counter.tryAutoPop(platform))) {
      return false;
    }
    this.wasHidden = false;
    const result = new Promise<boolean>((resolve: (ok: boolean) => void): void => {
      this.authReturn = resolve;
    });
    const decision = AppRouting.shared.openInApp('AuthManage');
    if (decision.kind !== GuardDecisionKind.OPEN || decision.route !== 'AuthManage') {
      this.finishAuth(false);
    }
    return result;
  }

  private finishAuth(ok: boolean): void {
    const reply = this.authReturn;
    this.authReturn = null;
    this.wasHidden = false;
    if (reply !== null) {
      reply(ok);
    }
  }

  show(visible: boolean): void {
    this.visible = visible;
    if (this.authReturn !== null) {
      if (!visible) {
        this.wasHidden = true;
      } else if (this.wasHidden) {
        this.finishAuth(this.active());
      }
    } else if (!visible) {
      this.cancel();
    }
  }

  async purchase(card: BridgeJson, result: ApiResult): Promise<JumpOutcome | null> {
    if (!this.active() || this.ui === null || this.controller !== null) {
      return null;
    }
    const controller = AppTrade.shared.purchaseController(new PageTradeEnv(new ConversionCard()));
    this.controller = controller;
    const presenter = new TradeBinder(controller);
    this.overlay = presenter.overlay;
    presenter.attachUi(this.ui);
    presenter.onState = (_state: PurchaseState, modal: boolean): void => {
      AppClipboard.shared.purchaseModal(controller, 'WebPage', modal);
    };
    return controller.acceptConverted(card, result, (): boolean =>
      this.controller === controller && this.active());
  }

  explain(result: ApiResult): void {
    if (this.ui === null || !this.active()) {
      return;
    }
    const mapped = OpenErrorAction.map(result.code, result.data);
    const key = mapped.textKey ?? (result.code < 0 ? OpenPurchaseController.NETWORK_KEY :
      OpenPurchaseController.GENERIC_KEY);
    CouliToast.show(this.ui, withTrace6(TradeDraftTexts.text(key), mapped.showTrace6 ? result.traceId : ''));
  }

  back(): boolean {
    if (!this.busy) {
      return false;
    }
    if (!this.overlay.back()) {
      this.cancel();
    }
    return true;
  }

  cancel(): void {
    if (!this.busy) {
      return;
    }
    this.busy = false;
    if (this.timer !== -1) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
    this.finishAuth(false);
    this.session?.close();
    this.session = null;
    this.current = null;
    this.ui = null;
    if (this.controller !== null) {
      AppTrade.shared.release(this.controller);
      this.controller = null;
    }
    this.overlay = new TradeOverlayModel();
    AppTrade.shared.endWeb(this.background);
  }
}
