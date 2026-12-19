// BR-PAY-01/03/04。只处理商户收款单，原生入口不读钱包余额，也不允许客户端决定价格。
import { CodePoints } from '../text/CodePoints';

type Fields = Record<string, Object>;

export class PayChannel {
  static readonly WECHAT: string = 'wechat_pay';
  static readonly ALIPAY: string = 'alipay';

  static valid(value: string): boolean {
    return value === PayChannel.WECHAT || value === PayChannel.ALIPAY;
  }
}

function nonEmpty(value: Object | undefined): string {
  return typeof value === 'string' && (value as string).trim().length > 0 ? value as string : '';
}

function id(value: Object | undefined): string {
  const raw = nonEmpty(value);
  return raw.length <= 128 && CodePoints.split(raw).length <= 64 && raw.trim() === raw
    && !/[\u0000-\u001f\u007f]/.test(raw) ? raw : '';
}

function instant(value: Object | undefined): number {
  const raw = nonEmpty(value);
  if (!/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?(Z|[+-]\d\d:\d\d)$/.test(raw)) {
    return -1;
  }
  const time = Date.parse(raw);
  return Number.isFinite(time) ? time : -1;
}

/** App 组合层登记可售业务及开关，接口再按登录用户核定业务对象、定价与平台资格。 */
export class PaySubject {
  readonly type: string;
  readonly ref: string;

  constructor(type: string, ref: string) {
    this.type = type;
    this.ref = ref;
  }

  get valid(): boolean {
    return /^[a-z][a-z0-9_]{0,63}$/.test(this.type) && !!id(this.ref);
  }

  body(channel: string): string {
    if (!this.valid || !PayChannel.valid(channel)) {
      return '';
    }
    const fields: Fields = {};
    fields['biz_type'] = this.type;
    fields['biz_ref'] = this.ref;
    fields['pay_channel'] = channel;
    return JSON.stringify(fields);
  }
}

export class PayOrder {
  static readonly PENDING: string = 'PENDING';
  static readonly PAID: string = 'PAID';
  static readonly CLOSED: string = 'CLOSED';
  readonly orderId: string;
  readonly channel: string;
  readonly amountFen: number;
  readonly refundedFen: number;
  readonly status: string;
  readonly expires: number;

  private constructor(orderId: string, channel: string, amountFen: number, refundedFen: number, status: string,
    expires: number) {
    this.orderId = orderId;
    this.channel = channel;
    this.amountFen = amountFen;
    this.refundedFen = refundedFen;
    this.status = status;
    this.expires = expires;
  }

  static orderId(data: Fields): string {
    const value = id(data['pay_order_id']);
    return /[\/?#\\]/.test(value) || value === '.' || value === '..' ? '' : value;
  }

  static read(data: Fields, subject: PaySubject): PayOrder | null {
    const orderId = PayOrder.orderId(data);
    const channel = nonEmpty(data['pay_channel']);
    const amount = data['amount_fen'];
    const refund = data['refunded_fen'];
    const status = nonEmpty(data['status']);
    const expires = instant(data['expire_at']);
    const created = instant(data['created_at']);
    if (!orderId || !subject.valid || data['biz_type'] !== subject.type || data['biz_ref'] !== subject.ref
      || !PayChannel.valid(channel) || !Number.isSafeInteger(amount) || (amount as number) <= 0
      || !Number.isSafeInteger(refund) || (refund as number) < 0 || (refund as number) > (amount as number)
      || ![PayOrder.PENDING, PayOrder.PAID, PayOrder.CLOSED].includes(status)
      || created < 0 || expires <= created || (status !== PayOrder.PAID && refund !== 0)
      || (status === PayOrder.PAID ? instant(data['paid_at']) < 0 : data['paid_at'] !== null)
      || (status === PayOrder.CLOSED ? instant(data['closed_at']) < 0 : data['closed_at'] !== null)) {
      return null;
    }
    return new PayOrder(orderId, channel, amount as number, refund as number, status, expires);
  }

  matches(other: PayOrder): boolean {
    return this.orderId === other.orderId && this.channel === other.channel && this.amountFen === other.amountFen;
  }
}

/** 调起参数不进入页面、持久化、日志和 SDK 结果。一次调起后丢弃，重新调起必须重新向服务端取。 */
export class PayLaunch {
  readonly channel: string;
  private readonly data: Fields;

  private constructor(channel: string, data: Fields) {
    this.channel = channel;
    this.data = data;
  }

  static read(channel: string, raw: Object | undefined): PayLaunch | null {
    if (!PayChannel.valid(channel) || !raw || typeof raw !== 'object' || Array.isArray(raw)) {
      return null;
    }
    const data = raw as Fields;
    const keys: string[] = channel === PayChannel.WECHAT ?
      ['appid', 'partnerid', 'prepayid', 'package', 'noncestr', 'timestamp', 'sign'] : ['order_str'];
    const out: Fields = {};
    if (keys.length !== Object.keys(data).length) {
      return null;
    }
    for (const key of keys) {
      const value = nonEmpty(data[key]);
      if (!value) {
        return null;
      }
      out[key] = value;
    }
    return new PayLaunch(channel, out);
  }

  value(key: string): string {
    return nonEmpty(this.data[key]);
  }

  toString(): string {
    return 'PayLaunch(' + this.channel + ')';
  }
}

/** 厂商适配器只负责调起。Promise 在返回、取消或调起失败时结束，任何结果都不能声明已支付。 */
export interface PayProvider {
  readonly channel: string;
  available(): boolean;
  launch(params: PayLaunch): Promise<void>;
}
