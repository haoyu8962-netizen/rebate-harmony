import { InviteField, MeRecord } from 'core';

/** 补填是一次性的关系变更。此状态机不依赖网络，只接受当前账号的 Me、服务端时间和本地演示回执。 */
export class BackfillForm {
  readonly account: string;
  value: string = '';
  reviewing: boolean = false;
  busy: boolean = false;
  done: boolean = false;
  message: string = '';
  retryAt: number = 0;
  private request: number = 0;
  private dismissed: boolean = false;

  constructor(account: string) {
    this.account = account;
  }

  static eligibility(me: MeRecord | null, now: number, full: boolean): string {
    if (!full || !me || me['need_reconsent'] === true || me['invite_blocked_reason'] === 'self_minor') {
      return 'backfill.unavailable';
    }
    if (me['phone_bound'] !== true) {
      return 'error.10005';
    }
    if (me['inviter_bound'] !== false) {
      return 'error.30402';
    }
    const info: MeRecord | null = me['invite_backfill'] as MeRecord | null;
    if (!info || info['eligible'] !== true) {
      return 'backfill.unavailable';
    }
    const until: Object | null = info['deadline_at'];
    if (typeof until !== 'string' || !Number.isFinite(now) || !Number.isFinite(Date.parse(until))) {
      return 'backfill.unavailable';
    }
    return now >= Date.parse(until) ? 'error.30404' : '';
  }

  edit(raw: string): void {
    if (!this.busy && !this.done && !this.dismissed) {
      this.value = raw;
      this.reviewing = false;
      this.message = '';
    }
  }

  review(me: MeRecord | null, now: number, full: boolean): boolean {
    if (this.dismissed || this.busy || this.done) {
      return false;
    }
    this.reviewing = false;
    if (!me || !this.account || this.account !== me['user_id']) {
      this.close();
      return false;
    }
    this.message = BackfillForm.eligibility(me, now, full);
    if (this.message) {
      return false;
    }
    if (now < this.retryAt) {
      this.message = 'error.42901';
      return false;
    }
    const code: string = InviteField.normalize(this.value);
    const own: Object | null = me['invite_code'];
    if (!InviteField.isValidCode(code)) {
      this.message = 'error.30401';
      return false;
    }
    if (typeof own === 'string' && code === InviteField.normalize(own)) {
      this.message = 'error.30403';
      return false;
    }
    this.value = code;
    this.reviewing = true;
    return true;
  }

  /** 二次确认时再验截止时间和身份。返回本地流水号，不生成真实请求。 */
  confirm(me: MeRecord | null, now: number, full: boolean): number {
    if (!this.reviewing || !this.review(me, now, full)) {
      return 0;
    }
    this.reviewing = false;
    this.busy = true;
    return ++this.request;
  }

  finish(ticket: number, account: string, code: number, retryAt: number = 0): void {
    if (this.dismissed || !this.busy || this.request !== ticket) {
      return;
    }
    if (this.account !== account) {
      this.close();
      return;
    }
    this.busy = false;
    if (code === 0) {
      this.done = true;
      this.value = '';
      this.message = 'invite.bound_toast';
      return;
    }
    if (code === 42901) {
      this.retryAt = retryAt;
    }
    this.message = [10005, 10405, 30401, 30402, 30403, 30404, 30408, 30409, 42901].indexOf(code) >= 0
      ? 'error.' + code.toString() : 'backfill.failed';
  }

  close(): void {
    this.dismissed = true;
    this.busy = false;
    this.reviewing = false;
    this.value = '';
    this.message = '';
    this.request++;
  }
}
