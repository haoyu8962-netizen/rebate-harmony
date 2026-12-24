// HM-13、HM-15。邀请只在明确点击后提交，输入和幂等键仅在本次页面存活期间保留。
import { InviteField } from '../login/LoginFlow';
import { MeDeps } from '../me/MeControllers';
import { MeJson, MeRecord } from '../me/MeJson';
import { MeLevel } from '../me/MePresentation';
import { MeFailure, MeSessionAware } from '../me/MeSession';
import { ApiRequest, ApiResult } from '../network/ApiClient';
import { SessionScope } from '../network/NetworkPolicy';
import { InviteLinkDecision, InviteLinkDispatcher, InviteLinkInput } from './InviteLinkDispatcher';

export class InviteOptions {
  readonly rewardFen: number | null;
  readonly backfillDays: number | null;

  constructor(rewardFen: number | null = null, days: number | null = null) {
    this.rewardFen = rewardFen;
    this.backfillDays = days;
  }

  static parse(json: string | null): InviteOptions {
    try {
      const value = json === null ? null : MeJson.objectOf(JSON.parse(json) as Object);
      if (value !== null) {
        const fen = value['reward_amount_fen'];
        const hours = value['backfill_hours'];
        const enabled = value['reward_enabled'] === true && typeof fen === 'number'
          && Number.isSafeInteger(fen) && fen > 0 && fen <= 2147483647;
        const wholeDays = typeof hours === 'number' && Number.isSafeInteger(hours) && hours > 0 && hours % 24 === 0;
        return new InviteOptions(enabled ? fen as number : null, wholeDays ? (hours as number) / 24 : null);
      }
    } catch (e) {
      // 无法确认活动有效时不展示金额。
    }
    return new InviteOptions();
  }
}

export class InviteBackfill implements MeSessionAware {
  private readonly d: MeDeps;
  private readonly now: () => number;
  private readonly account: string;
  private readonly scope: string;
  private readonly epoch: number;
  private readonly unsubscribe: () => void;
  private readOwner: (() => boolean) | null = null;
  private left: boolean = false;
  private revision: number = 0;
  private me: MeRecord | null = null;
  private key: string | null = null;
  private submitted: string = '';
  value: string = '';
  loading: boolean = false;
  sending: boolean = false;
  done: boolean = false;
  error: string = '';
  onChange: () => void = (): void => {};
  onBound: () => void = (): void => {};

  constructor(deps: MeDeps, now: () => number) {
    this.d = deps;
    this.account = deps.account() ?? '';
    this.scope = deps.scope();
    this.epoch = deps.session.epoch;
    this.now = now;
    this.unsubscribe = deps.session.inviteGate.subscribe((): void => this.onChange());
    deps.session.add(this);
  }

  static eligibility(me: MeRecord | null, now: number): string {
    if (me === null || me['need_reconsent'] !== false || me['invite_blocked_reason'] === 'self_minor') {
      return 'backfill.unavailable';
    }
    if (me['phone_bound'] !== true) {
      return 'error.10005';
    }
    if (me['inviter_bound'] !== false) {
      return 'error.30402';
    }
    const info = MeJson.objectOf(me['invite_backfill']);
    const until = info === null ? null : MeJson.text(info, 'deadline_at');
    if (info === null || info['eligible'] !== true || !until || !Number.isFinite(now)
      || !Number.isFinite(Date.parse(until))) {
      return 'backfill.unavailable';
    }
    return now >= Date.parse(until) ? 'error.30404' : '';
  }

  get active(): boolean {
    return !this.left && this.account !== '' && this.d.account() === this.account && this.d.scope() === this.scope
      && this.d.level() === MeLevel.MEMBER && this.d.session.epoch === this.epoch
      && this.d.sessionScope() === SessionScope.FULL;
  }

  get eligible(): boolean {
    return this.active && !this.done && this.me !== null && InviteBackfill.eligibility(this.me, this.now()) === '';
  }

  get canSubmit(): boolean {
    return this.eligible && !this.loading && !this.sending && !this.d.session.inviteGate.active
      && InviteField.normalize(this.value).length > 0;
  }

  /**
   * 邀请链接带来的码在本人资料读到之后去哪（BR-INV-04 细则「邀请链接拉起 App」，取值同 InviteLinkDecision）。
   * null = 还不能判定：资料没读到，或服务端说可补填、只差绑手机，留在本页给出原因。
   */
  linkDecision(code: string): string | null {
    if (!this.active || this.loading || this.me === null) {
      return null;
    }
    const decision: string = InviteLinkDispatcher.decide(new InviteLinkInput(code, true, false,
      MeJson.text(this.me, 'invite_code'), this.eligible)).kindRaw;
    const info = MeJson.objectOf(this.me['invite_backfill']);
    const needsPhone: boolean = this.me['phone_bound'] !== true && info !== null && info['eligible'] === true;
    return decision === InviteLinkDecision.HOME && needsPhone ? null : decision;
  }

  edit(raw: string): void {
    if (this.active && !this.sending && !this.done) {
      this.value = raw;
      this.error = '';
      this.onChange();
    }
  }

  async load(): Promise<boolean> {
    if (!this.active || this.sending || this.done) {
      return false;
    }
    const seq = ++this.revision;
    this.me = null;
    this.loading = true;
    this.error = '';
    this.onChange();
    const generation = this.d.session.meGeneration;
    const owner = (): boolean => this.active && seq === this.revision;
    const req = new ApiRequest('getMe');
    this.readOwner = owner;
    req.owner = owner;
    req.sendAllowed = this.d.session.readGate.sendAllowed;
    try {
      const result = await this.d.api.request(req);
      if (!owner()) {
        return false;
      }
      if (!result.ok) {
        this.d.readFailure(result);
        this.error = result.code === 42901 ? 'error.42901' : 'backfill.read_failed';
        return false;
      }
      const me = MeJson.parse(result.data);
      if (me === null || MeJson.text(me, 'user_id') !== this.account
        || !this.d.session.offerMe(this.account, me, generation)) {
        this.error = 'backfill.read_failed';
        return false;
      }
      this.me = me;
      this.error = InviteBackfill.eligibility(me, this.now());
      return this.error === '';
    } catch (e) {
      if (owner()) {
        this.error = 'backfill.read_failed';
      }
      return false;
    } finally {
      if (!this.active) {
        this.leave();
      } else if (owner()) {
        this.readOwner = null;
        this.loading = false;
        this.onChange();
      }
    }
  }

  private validate(): string {
    const eligibility = InviteBackfill.eligibility(this.me, this.now());
    if (eligibility !== '' || !this.me) {
      return eligibility;
    }
    if (this.d.session.inviteGate.active) {
      return 'error.42901';
    }
    const code = InviteField.normalize(this.value);
    const own = MeJson.text(this.me, 'invite_code');
    if (!InviteField.isValidCode(code)) {
      return 'error.30401';
    }
    return own !== null && InviteField.normalize(own) === code ? 'error.30403' : '';
  }

  async submit(shownValue: string): Promise<boolean> {
    if (!this.active || this.done || this.loading || this.sending || this.value !== shownValue) {
      return false;
    }
    this.error = this.validate();
    if (this.error) {
      this.onChange();
      return false;
    }
    const code = InviteField.normalize(shownValue);
    if (code !== this.submitted) {
      this.key = null;
      this.submitted = code;
    }
    const fields: Record<string, string> = {};
    fields['invite_code'] = code;
    const req = new ApiRequest('bindInviter', {}, '', JSON.stringify(fields));
    req.idempotencyKey = this.key;
    req.owner = (): boolean => this.active;
    req.sendAllowed = (): boolean => this.active && this.validate() === '';
    this.sending = true;
    this.onChange();
    let result: ApiResult;
    try {
      result = await this.d.api.request(req);
    } catch (e) {
      if (this.active) {
        this.sending = false;
        this.error = 'backfill.failed';
        this.onChange();
      } else {
        this.leave();
      }
      return false;
    }
    if (!this.active) {
      this.leave();
      return false;
    }
    this.sending = false;
    if (result.ok) {
      this.done = true;
      this.key = null;
      this.value = '';
      this.submitted = '';
      this.me = null;
      this.d.session.inviterBound(this.account);
      this.onChange();
      this.onBound();
      return true;
    }
    this.key = result.code < 0 || result.httpStatus >= 500 ? result.idempotencyKey ?? this.key : null;
    const failure = MeFailure.of(result);
    if (failure.kind === MeFailure.RATE && failure.disableMs > 0) {
      this.d.session.inviteGate.start(failure.disableMs);
    }
    if (failure.kind === MeFailure.FORCE_UPDATE) {
      this.d.forceUpdate();
    }
    const terminal: number[] = [10005, 30402, 30404, 30408, 30409];
    if (terminal.indexOf(result.code) >= 0) {
      this.me = null;
      this.d.session.advanceRead();
    }
    this.error = terminal.concat([10405, 30401, 30403, 42901]).indexOf(result.code) >= 0
      ? 'error.' + String(result.code) : 'backfill.failed';
    this.onChange();
    return false;
  }

  resetForSession(): void {
    this.leave();
  }

  leave(): void {
    if (this.left) {
      return;
    }
    this.left = true;
    this.revision++;
    this.unsubscribe();
    this.d.session.remove(this);
    if (this.readOwner !== null) {
      this.d.api.cancelOwned(this.readOwner);
    }
    this.me = null;
    this.value = '';
    this.submitted = '';
    this.key = null;
    this.sending = false;
    this.loading = false;
    this.error = 'backfill.unavailable';
    this.onChange();
    this.onChange = (): void => {};
    this.onBound = (): void => {};
  }
}
