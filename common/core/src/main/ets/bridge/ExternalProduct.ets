import { ParseResultAction } from '../clipboard/Clipboard';
import { ParseInputService } from '../clipboard/ClipboardController';
import { SearchApiPort } from '../search/SearchController';
import { TradeJson } from '../trade/TradeJson';
import { NormalizedHttpsUrl } from './LinkRules';

/** 只消费容器判定为商品页的主框架或新窗口地址。替换页面、切号或撤销同意即作废，不留下可稍后自动跳转的任务。 */
export class ExternalProduct {
  private readonly api: SearchApiPort;
  private readonly guard: () => boolean;
  private owner: (() => boolean) | null = null;
  private readonly force: () => void;

  constructor(api: SearchApiPort, guard: () => boolean, force: () => void) {
    this.api = api;
    this.guard = guard;
    this.force = force;
  }

  cancel(): void {
    const owner = this.owner;
    this.owner = null;
    if (owner !== null) {
      this.api.cancelOwned(owner);
    }
  }

  /** false 表示识别失败，null 表示本次结果已失效。原页面没有任何购买权限。 */
  async resolve(url: string, platform: string, open: (params: Record<string, Object>) => boolean):
    Promise<boolean | null> {
    this.cancel();
    const text = url.split('#')[0];
    if (!this.guard() || !platform || text.length > ParseInputService.MAX_TEXT || !NormalizedHttpsUrl.parse(text)) {
      return false;
    }
    const current = (): boolean => this.owner === current && this.guard();
    this.owner = current;
    try {
      const outcome = await new ParseInputService(this.api).parse(text, current, null, ParseInputService.SCENE_SEARCH);
      if (!current() || outcome.dropped) {
        return null;
      }
      if (outcome.forceUpdate) {
        this.force();
        return null;
      }
      const action = outcome.action;
      if (action === null || action.actionRaw !== ParseResultAction.OPEN_DETAIL || action.card === null) {
        return false;
      }
      const card = action.card;
      const key = TradeJson.text(card, 'product_key');
      const ref = TradeJson.text(card, 'item_ref');
      if (TradeJson.text(card, 'platform') !== platform || key === null || key.length < 3 || key.length > 128 ||
        card['availability'] === 'off_shelf' || (ref !== null && (!ref.length || ref.length > 1024))) {
        return false;
      }
      // 不传 parse 返回的 link_id。详情页照常拉自己的报价，只有用户点击购买才会 open。
      const params: Record<string, Object> = {};
      params['platform'] = platform;
      params['product_key'] = key;
      if (ref !== null) {
        params['item_ref'] = ref;
      }
      return current() ? open(params) : null;
    } catch (error) {
      return current() ? false : null;
    } finally {
      if (this.owner === current) {
        this.owner = null;
      }
    }
  }
}
