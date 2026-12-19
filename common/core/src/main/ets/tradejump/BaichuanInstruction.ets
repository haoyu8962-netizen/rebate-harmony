import { TradeJson } from '../trade/TradeJson';

/** 只接受 open 的 JumpStep.sdk。保留商品编号模式的完整参数，禁止把它转换成裸商品网址。 */
export class BaichuanInstruction {
  readonly mode: string;
  readonly value: string;
  readonly params: Record<string, Object>;

  private constructor(mode: string, value: string, params: Record<string, Object>) {
    this.mode = mode;
    this.value = value;
    this.params = params;
  }

  static promotion(url: string, shop: boolean): boolean {
    if (url.length > 2048 || /[\s\\\u0000-\u001f\u007f]/.test(url)) {
      return false;
    }
    // 对齐服务端 union/infra/taobao/{links,shop-convert} 的跳转主机。不能接受零散的站内商品链接或伪装域名。
    const match = /^https:\/\/(s\.click\.taobao\.com|uland\.taobao\.com)(?:\/[^?#]+|\?[^#]+|\/\?[^#]+)/.exec(url);
    return match !== null && (!shop || match[1] === 's.click.taobao.com');
  }

  static read(input: Record<string, Object> | null, shop: boolean): BaichuanInstruction | null {
    if (input === null || TradeJson.text(input, 'provider') !== 'baichuan') {
      return null;
    }
    const mode: string = TradeJson.text(input, 'open_by') ?? '';
    if (mode === 'url') {
      const url: string = TradeJson.text(input, 'url') ?? '';
      return Object.keys(input).length === 3 && BaichuanInstruction.promotion(url, shop) ?
        new BaichuanInstruction(mode, url, input) : null;
    }
    if (shop || mode !== 'code' || TradeJson.text(input, 'page') !== 'detail') {
      return null;
    }
    const id: string = TradeJson.text(input, 'item_id') ?? '';
    const sku: string | null = TradeJson.text(input, 'sku_id');
    const params: Record<string, Object> | null = TradeJson.object(input, 'taoke');
    if (params === null || id.length === 0 || id.length > 64 || (sku !== null && (sku.length === 0 || sku.length > 64))
      || Object.keys(input).length !== (sku === null ? 5 : 6)) {
      return null;
    }
    const pid: string = TradeJson.text(params, 'pid') ?? '';
    const relation: string | null = TradeJson.text(params, 'relation_id');
    if (!/^mm_\d+_\d+_\d+$/.test(pid) || pid.length > 64 || (relation !== null && (relation.length === 0 ||
      relation.length > 32)) || Object.keys(params).length !== (relation === null ? 1 : 2)) {
      return null;
    }
    return new BaichuanInstruction(mode, id, input);
  }
}

/** 与指令分开传递，埋点不持有推广地址、商品编号、渠道关系或 SDK 描述文本。 */
export class BaichuanStepReport {
  readonly mode: string;
  error: string | null = null;

  constructor(mode: string = '') {
    this.mode = mode;
  }

  failure(code: number | undefined): void {
    if (code !== undefined && Number.isSafeInteger(code)) {
      this.error = code.toString();
    }
  }
}
