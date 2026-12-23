import { ApiRequest, ApiResult, NetworkTimer, SystemNetworkTimer } from '../network/ApiClient';
import { SearchApiPort } from '../search/SearchController';
import { PayChannel, PayLaunch, PayOrder, PayProvider, PaySubject } from './PayOrder';

export class CashierPhase {
  static readonly CHOOSE: string = 'choose';
  static readonly CREATING: string = 'creating';
  static readonly REVIEW: string = 'review';
  static readonly LAUNCHED: string = 'launched';
  static readonly CONFIRMING: string = 'confirming';
  static readonly PENDING: string = 'pending';
  static readonly PAID: string = 'paid';
  static readonly CLOSED: string = 'closed';
  static readonly UNAVAILABLE: string = 'unavailable';
}

/** 入口的业务登记和开关由 App 装配，默认不开放。owner 必须涵盖环境、登录账号和本次会话。 */
export class CashierDeps {
  readonly api: SearchApiPort;
  readonly providers: PayProvider[];
  readonly owner: () => string;
  allowed: (type: string, channel: string) => boolean = (_type: string, _channel: string): boolean => false;
  now: () => number = Date.now;
  timer: NetworkTimer = new SystemNetworkTimer();
  forceUpdate: () => void = (): void => {};

  constructor(api: SearchApiPort, providers: PayProvider[], owner: () => string) {
    this.api = api;
    this.providers = providers;
    this.owner = owner;
  }
}

/** HM-11。用户主动选渠道并确认服务端报价后才调起；SDK 只通知已返回，结果只读本人支付单。 */
export class NativeCashier {
  private readonly deps: CashierDeps;
  private readonly subject: PaySubject;
  private readonly userScope: string;
  private phaseRaw: string = CashierPhase.CHOOSE;
  private orderRaw: PayOrder | null = null;
  private messageRaw: string = '';
  private channelRaw: string = '';
  private launchData: PayLaunch | null = null;
  private orderId: string = '';
  private key: string | null = null;
  private closing: boolean = false;
  private sequence: number = 0;
  private left: boolean = false;
  private visible: boolean = true;
  private needsReturn: boolean = false;
  private waiting: (() => boolean) | null = null;
  changed: () => void = (): void => {};

  constructor(subject: PaySubject, deps: CashierDeps) {
    this.subject = subject;
    this.deps = deps;
    this.userScope = deps.owner();
  }

  get phase(): string {
    return this.active() ? this.phaseRaw : CashierPhase.UNAVAILABLE;
  }

  get order(): PayOrder | null {
    return this.active() ? this.orderRaw : null;
  }

  get message(): string {
    return this.active() ? this.messageRaw : 'error.30901';
  }

  get channel(): string {
    return this.active() ? this.channelRaw : '';
  }

  private active(): boolean {
    return !this.left && this.userScope.length > 0 && this.deps.owner() === this.userScope && this.subject.valid;
  }

  private current(seq: number): boolean {
    return this.sequence === seq && this.active();
  }

  private provider(channel: string): PayProvider | null {
    if (!this.active() || !PayChannel.valid(channel) || !this.deps.allowed(this.subject.type, channel)) {
      return null;
    }
    for (const port of this.deps.providers) {
      if (port.channel === channel && port.available()) {
        return port;
      }
    }
    return null;
  }

  canChoose(channel: string): boolean {
    return this.visible && this.provider(channel) !== null && (this.phase === CashierPhase.CLOSED
      || (this.phase === CashierPhase.CHOOSE && (!this.channelRaw || this.channelRaw === channel)));
  }

  canRefreshLaunch(): boolean {
    return this.phase === CashierPhase.PENDING && this.visible && !this.closing && this.orderRaw !== null
      && this.orderRaw.status === PayOrder.PENDING && this.provider(this.channelRaw) !== null;
  }

  canCancel(): boolean {
    return this.visible && !this.closing && this.order?.status === PayOrder.PENDING
      && (this.phase === CashierPhase.PENDING || this.phase === CashierPhase.REVIEW);
  }

  private update(phase: string, message: string = ''): void {
    this.phaseRaw = phase;
    this.messageRaw = message;
    this.changed();
  }

  private async request(req: ApiRequest, seq: number): Promise<ApiResult | null> {
    const live = (): boolean => this.current(seq);
    if (!live()) {
      return null;
    }
    this.waiting = live;
    req.owner = live;
    req.sendAllowed = (): boolean => live() && (req.operationId !== 'createPayOrder'
      || (this.visible && this.provider(this.channelRaw) !== null));
    req.autoRetry = false;
    try {
      const result = await this.deps.api.request(req);
      if (result.code === 10405 && live()) {
        this.deps.forceUpdate();
      }
      return live() ? result : null;
    } catch (error) {
      return null;
    } finally {
      if (this.waiting === live) {
        this.waiting = null;
      }
    }
  }

  private static error(result: ApiResult | null): string {
    return result !== null && [10405, 20902, 30701, 30901, 30902, 42901, 50306].includes(result.code) ?
      'error.' + result.code : 'error.50001';
  }

  async choose(channel: string): Promise<void> {
    if (!this.canChoose(channel) && !(channel === this.channel && this.canRefreshLaunch())) {
      return;
    }
    if (this.phase === CashierPhase.CLOSED) {
      this.orderRaw = null;
      this.orderId = '';
      this.key = null;
      this.closing = false;
    }
    this.channelRaw = channel;
    this.launchData = null;
    const seq = ++this.sequence;
    this.update(CashierPhase.CREATING);
    const req = new ApiRequest('createPayOrder', {}, '', this.subject.body(channel));
    req.idempotencyKey = this.key;
    const result = await this.request(req, seq);
    if (!this.current(seq)) {
      return;
    }
    if (result === null || !result.ok) {
      // 不明确的提交只允许原渠道、原键重试。明确报错后由后端处理同一业务对象的未决单。
      const unknown = result === null || result.code < 0;
      this.key = unknown ? result?.idempotencyKey ?? req.idempotencyKey : null;
      if (result !== null && result.code === 30902) {
        this.orderId = PayOrder.orderId(result.data);
        this.orderRaw = null;
        this.closing = true;
        if (this.orderId) {
          await this.poll(seq);
        } else {
          this.update(CashierPhase.UNAVAILABLE, 'error.30902');
        }
        return;
      }
      if (result?.code === 20902 && this.orderId) {
        this.closing = true;
      }
      if (this.orderId) {
        this.update(CashierPhase.PENDING, NativeCashier.error(result));
      } else {
        if (!unknown && result?.code !== 50306 && result?.code !== 20902) {
          this.channelRaw = '';
        }
        this.update(CashierPhase.CHOOSE, NativeCashier.error(result));
      }
      return;
    }
    this.key = null;
    const order = PayOrder.read(result.data, this.subject);
    if (order === null || order.channel !== channel || order.status !== PayOrder.PENDING
      || (this.orderRaw !== null && !this.orderRaw.matches(order))) {
      this.update(this.orderId ? CashierPhase.PENDING : CashierPhase.CHOOSE, 'error.50001');
      return;
    }
    this.orderId = order.orderId;
    this.orderRaw = order;
    const launch = PayLaunch.read(channel, result.data['launch']);
    if (launch === null || this.provider(channel) === null || order.expires <= this.deps.now()) {
      this.update(CashierPhase.PENDING, 'cashier.reissue');
      return;
    }
    this.launchData = launch;
    this.update(CashierPhase.REVIEW);
  }

  /** 立即消费内存里的调起参数。点击后重新核对渠道、会话、价格对应的单号及有效期。 */
  async launch(): Promise<void> {
    const order = this.order;
    const data = this.launchData;
    if (!this.visible || this.phase !== CashierPhase.REVIEW || order === null || data === null) {
      return;
    }
    this.launchData = null;
    const port = this.provider(order.channel);
    if (port === null || order.expires <= this.deps.now() || data.channel !== order.channel) {
      this.update(CashierPhase.PENDING, 'cashier.reissue');
      return;
    }
    const seq = ++this.sequence;
    this.needsReturn = true;
    this.update(CashierPhase.LAUNCHED);
    try {
      if (this.current(seq) && this.visible && this.provider(order.channel) === port) {
        await port.launch(data);
      }
    } catch (error) {
      // 即使 SDK 报取消或异常，也不能据此声称没扣款。
    }
    if (this.current(seq) && this.visible) {
      await this.returned();
    }
  }

  private path(): Record<string, string> {
    const params: Record<string, string> = {};
    params['pay_order_id'] = this.orderId;
    return params;
  }

  async returned(): Promise<void> {
    if (!this.active() || !this.needsReturn || !this.visible || !this.orderId) {
      return;
    }
    this.needsReturn = false;
    const seq = ++this.sequence;
    this.update(CashierPhase.CONFIRMING);
    // 不上传 SDK 返回值。returned 的成功只代表服务端已接收查询信号。
    await this.request(new ApiRequest('payOrderReturned', this.path()), seq);
    if (this.current(seq)) {
      await this.poll(seq);
    }
  }

  async refresh(): Promise<void> {
    if (!this.visible || this.phase !== CashierPhase.PENDING || !this.orderId) {
      return;
    }
    await this.poll(++this.sequence);
  }

  async cancel(): Promise<void> {
    if (!this.canCancel()) {
      return;
    }
    this.launchData = null;
    this.closing = true;
    const seq = ++this.sequence;
    this.update(CashierPhase.CONFIRMING);
    const result = await this.request(new ApiRequest('cancelPayOrder', this.path()), seq);
    if (!this.current(seq)) {
      return;
    }
    if (result !== null && result.ok && this.settle(result.data)) {
      return;
    }
    if (result === null || (!result.ok && result.code !== 20902)) {
      this.closing = false;
    }
    await this.poll(seq);
  }

  private settle(data: Record<string, Object>): boolean {
    const latest = PayOrder.read(data, this.subject);
    if (latest === null || latest.orderId !== this.orderId || (this.orderRaw !== null && !latest.matches(this.orderRaw))) {
      return false;
    }
    this.orderRaw = latest;
    this.channelRaw = latest.channel;
    if (latest.status === PayOrder.PENDING) {
      return false;
    }
    this.launchData = null;
    this.update(latest.status === PayOrder.PAID ? CashierPhase.PAID : CashierPhase.CLOSED);
    return true;
  }

  private async poll(seq: number): Promise<void> {
    this.update(CashierPhase.CONFIRMING);
    for (const pause of [0, 1500, 3000, 6000]) {
      if (pause > 0) {
        await this.deps.timer.delay(pause);
      }
      if (!this.current(seq)) {
        return;
      }
      if (!this.visible) {
        break;
      }
      const result = await this.request(new ApiRequest('getPayOrder', this.path()), seq);
      if (!this.current(seq)) {
        return;
      }
      if (result === null || !result.ok) {
        this.update(CashierPhase.PENDING, NativeCashier.error(result));
        return;
      }
      if (this.settle(result.data)) {
        return;
      }
      if (this.orderRaw === null || PayOrder.read(result.data, this.subject)?.matches(this.orderRaw) !== true) {
        this.update(CashierPhase.PENDING, 'error.50001');
        return;
      }
    }
    this.update(CashierPhase.PENDING, 'cashier.confirming');
  }

  hide(): void {
    this.visible = false;
  }

  show(): void {
    const returning = !this.visible;
    this.visible = true;
    if (!this.active()) {
      this.leave();
    } else if (returning && this.needsReturn) {
      this.returned();
    } else if (returning && this.phase === CashierPhase.PENDING) {
      this.refresh();
    } else {
      this.changed();
    }
  }

  leave(): void {
    this.left = true;
    this.sequence++;
    this.needsReturn = false;
    this.launchData = null;
    this.key = null;
    this.orderId = '';
    this.orderRaw = null;
    if (this.waiting !== null) {
      this.deps.api.cancelOwned(this.waiting);
      this.waiting = null;
    }
    this.update(CashierPhase.UNAVAILABLE);
    this.changed = (): void => {};
  }
}
