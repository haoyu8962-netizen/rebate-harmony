import { DefaultTexts } from 'generated';
import { ApiOutcome, ApiRequest, ApiResult } from '../network/ApiClient';
import { AgentCard, AgentCardType } from './AgentDecoder';
import { AgentJson, AgentJsonObject } from './AgentJson';

/** 上海纯日期只在界面选择后产生。系统选择器的 Date 表示用户眼中的日历日，不能把本地午夜当 UTC。 */
export class ClaimCalendar {
  static day(now: number): string {
    return new Date(now + 28800000).toISOString().substring(0, 10);
  }

  static nextDay(now: number): number {
    return 86400000 - ((now + 28800000) % 86400000);
  }

  static valid(value: string, today: string): boolean {
    if (!/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(value) || value > today || value < '1900-01-01') {
      return false;
    }
    const date: number = Date.parse(value + 'T00:00:00.000Z');
    return Number.isFinite(date) && new Date(date).toISOString().substring(0, 10) === value;
  }

  static picker(value: string): Date {
    return new Date(Number(value.slice(0, 4)), Number(value.slice(5, 7)) - 1, Number(value.slice(8, 10)), 12);
  }

  static selected(date: Date): string {
    return date.getFullYear().toString() + '-' + (date.getMonth() + 1).toString().padStart(2, '0') + '-'
      + date.getDate().toString().padStart(2, '0');
  }
}

/** 只记本账号当天被服务端置灰的提示键。不在客户端计算风控或剩余次数。 */
export class AgentClaimDay {
  private date: string = '';
  private key: string = '';

  block(now: number, key: string): void {
    this.date = ClaimCalendar.day(now);
    this.key = key;
  }

  message(now: number): string {
    return this.date === ClaimCalendar.day(now) ? this.key : '';
  }
}

export class AgentClaimTicket {
  readonly controller: number;
  readonly conversation: number;
  readonly run: string;
  readonly cardId: string;
  readonly epoch: number;
  readonly entry: number;

  constructor(controller: number, conversation: number, run: string, cardId: string, epoch: number, entry: number) {
    this.controller = controller;
    this.conversation = conversation;
    this.run = run;
    this.cardId = cardId;
    this.epoch = epoch;
    this.entry = entry;
  }
}

/** 快照不携带可由界面修改的订单号或平台。提交时从当前卡重新取值。 */
export class AgentClaimView {
  readonly ticket: AgentClaimTicket;
  readonly revision: number;
  readonly today: string;
  readonly date: string;
  readonly busy: boolean;
  readonly finished: boolean;
  readonly canPick: boolean;
  readonly canSend: boolean;
  readonly message: string;
  readonly record: string;
  readonly pending: boolean;
  readonly frozen: boolean;

  constructor(ticket: AgentClaimTicket, revision: number, today: string, date: string, busy: boolean, finished: boolean,
    allowed: boolean, message: string, recordKey: string, frozen: boolean) {
    this.ticket = ticket;
    this.revision = revision;
    this.today = today;
    this.date = date;
    this.busy = busy;
    this.finished = finished;
    this.frozen = frozen;
    this.canPick = allowed && !busy && !finished && !frozen;
    this.canSend = allowed && !busy && !finished && ClaimCalendar.valid(date, today);
    this.message = message;
    this.record = DefaultTexts.text(recordKey) ?? '';
    this.pending = recordKey === 'claim.records.status.pending';
  }
}

/** G21。先选日期，再由人工明确提交。仅在本轮内存中保留结果未知的幂等键，不写聊天记录或日志。 */
export class AgentOrderClaim {
  private static serial: number = 0;
  private revision: number = ++AgentOrderClaim.serial;
  private readonly platform: string;
  private readonly orderNo: string;
  private date: string = '';
  private key: string | null = null;
  private busy: boolean = false;
  private finished: boolean = false;
  private messageKey: string = '';
  private recordKey: string = '';

  private constructor(platform: string, orderNo: string) {
    this.platform = platform;
    this.orderNo = orderNo;
  }

  static from(card: AgentCard): AgentOrderClaim | null {
    if (!card.known || card.type !== AgentCardType.CLAIM_DRAFT) {
      return null;
    }
    const platform: string = AgentJson.stringOf(card.data['platform']) ?? '';
    const order: string = AgentJson.stringOf(card.data['order_no']) ?? '';
    const action = AgentJson.objectOf(card.data['submit_action']);
    if (action === null || action['action'] !== 'submit_claim' || action['text_key'] !== 'agent.card.claim_draft.submit'
      || !['taobao', 'jd', 'pdd'].includes(platform) || order.trim().length === 0 || AgentJson.codePoints(order) > 64
      || AgentJson.has(card.data, 'paid_date')) {
      return null;
    }
    return new AgentOrderClaim(platform, order);
  }

  snapshot(ticket: AgentClaimTicket, now: number, day: AgentClaimDay, allowed: boolean): AgentClaimView {
    const block: string = this.finished ? '' : day.message(now);
    return new AgentClaimView(ticket, this.revision, ClaimCalendar.day(now), this.date, this.busy, this.finished,
      allowed && !block, DefaultTexts.text(block || this.messageKey) ?? '', this.recordKey,
      this.key !== null);
  }

  matches(view: AgentClaimView): boolean {
    return view.revision === this.revision;
  }

  pick(view: AgentClaimView, day: AgentClaimDay, now: number, date: string): boolean {
    if (!this.matches(view) || !view.canPick || this.busy || this.finished || this.key !== null
      || day.message(now).length > 0 || !ClaimCalendar.valid(date, ClaimCalendar.day(now))) {
      return false;
    }
    this.date = date;
    this.messageKey = '';
    this.revision = ++AgentOrderClaim.serial;
    return true;
  }

  start(view: AgentClaimView, day: AgentClaimDay, now: number): ApiRequest | null {
    if (!this.matches(view) || !view.canSend || this.busy || this.finished || day.message(now).length > 0
      || !ClaimCalendar.valid(this.date, ClaimCalendar.day(now))) {
      return null;
    }
    const body: Record<string, Object> = {};
    body['platform'] = this.platform;
    body['order_no'] = this.orderNo;
    body['paid_date'] = this.date;
    const request = new ApiRequest('createOrderClaim', {}, '', JSON.stringify(body));
    request.idempotencyKey = this.key;
    this.busy = true;
    this.messageKey = '';
    this.revision = ++AgentOrderClaim.serial;
    return request;
  }

  private orderKey(value: string): string {
    const trimmed: string = value.replace(/ /g, '');
    return this.platform === 'pdd' ? trimmed.replace(/-/g, '') : trimmed;
  }

  /** 响应只取归属一致的记录标签。订单号、消息、拒绝原因等原始响应不会原样展示。 */
  private record(data: AgentJsonObject, submitted: boolean): string {
    const order: string = AgentJson.stringOf(data['order_no']) ?? '';
    const id: string = AgentJson.stringOf(data['claim_id']) ?? '';
    if (data['platform'] !== this.platform || !order || !id || this.orderKey(order) !== this.orderKey(this.orderNo)
      || (submitted && data['paid_date'] !== this.date)) {
      return '';
    }
    switch (data['status']) {
      case 'submitted':
      case 'manual_review':
      case 'auto_matched':
        return 'claim.records.status.pending';
      case 'approved':
        return 'claim.records.status.approved';
      case 'rejected':
        return 'claim.records.status.rejected';
      case 'cancelled':
        return 'claim.records.status.auto_tracked';
      default:
        return '';
    }
  }

  /** 只有 30205 会请求一次只读回查。找不到时仍保留已申请提示，不猜审核结果。 */
  resolve(result: ApiResult, day: AgentClaimDay, now: number): boolean {
    if (!this.busy || this.finished) {
      return false;
    }
    this.revision = ++AgentOrderClaim.serial;
    this.busy = false;
    if (result.ok) {
      this.recordKey = this.record(result.data, true);
      if (this.recordKey.length > 0) {
        this.finished = true;
        this.key = null;
        return false;
      }
    }
    const code: number = result.code;
    if (result.ok || result.outcome !== ApiOutcome.BUSINESS_ERROR || code >= 50000 || code === 20902) {
      this.key = result.idempotencyKey ?? this.key;
      this.messageKey = 'agent.action_failed';
      return false;
    }
    this.key = null;
    let key: string = 'error.' + code.toString();
    const reason: string = AgentJson.stringOf(result.data['reason']) ?? '';
    if ((code === 30202 && ['ALREADY_YOURS', 'CLAIM_EXPIRED', 'FACTOR_MISMATCH', 'ORDER_INVALID'].includes(reason))
      || (code === 30203 && reason === 'RISK_BLOCKED')) {
      key += '.' + reason;
    }
    if (code === 30203 || code === 30206) {
      day.block(now, key);
      this.messageKey = '';
    } else {
      this.messageKey = code >= 30201 && code <= 30206 ? key : 'agent.action_failed';
    }
    if (code === 30205) {
      this.finished = true;
      this.busy = true;
      return true;
    }
    return false;
  }

  records(result: ApiResult): void {
    if (!this.busy || !this.finished) {
      return;
    }
    this.revision = ++AgentOrderClaim.serial;
    this.busy = false;
    if (result.ok) {
      for (const row of AgentJson.arrayOf(result.data['items']) ?? []) {
        const item = AgentJson.objectOf(row);
        if (item !== null) {
          this.recordKey = this.record(item, false);
          if (this.recordKey.length > 0) {
            return;
          }
        }
      }
    }
  }
}
