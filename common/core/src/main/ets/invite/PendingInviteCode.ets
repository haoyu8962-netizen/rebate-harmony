import { InviteField } from '../login/LoginFlow';

/** 登录请求取走的码，和取走那一刻容器的版本（PendingInviteCode.putBack 用）。 */
export class TakenInvite {
  readonly code: string | null;
  readonly revision: number;

  constructor(code: string | null, revision: number) {
    this.code = code;
    this.revision = revision;
  }
}

/**
 * 已确认的待绑定码（BR-INV-04）：只活在本次进程，不落盘。entry 创建并共享，Core 不持有静态实例。
 * 只有短信 / 一键登录真正提交时消费，确定没建号的失败再放回（putBack）；第三方登录与绑手机只保留，补填页用 peek 预填。
 */
export class PendingInviteCode {
  private code: string | null = null;
  /** 每次写入或清空加 1：取走之后有过任何变化（新码、移除、撤回、退出、切环境）就不能再放回。 */
  private revision: number = 0;

  /**
   * 写入前按注册页同一规则规范化并校验（BR-INV-01 / 02，D10-107）：合格存规范化值、返回 true；
   * 不合格静默不写、旧码保留、返回 false（调用方不据此出提示，与 iOS / Android 同）。
   */
  set(raw: string): boolean {
    const normalized: string = InviteField.normalize(raw);
    if (!InviteField.isValidCode(normalized)) {
      return false;
    }
    this.code = normalized;
    this.revision++;
    return true;
  }

  peek(): string | null {
    return this.code;
  }

  remove(): void {
    this.clear();
  }

  consumeForRequest(): string | null {
    const code: string | null = this.code;
    this.clear();
    return code;
  }

  /** 登录请求取走码；登录没成功、又确定没有建号时用 putBack 放回。 */
  takeForRequest(): TakenInvite {
    const code: string | null = this.consumeForRequest();
    return new TakenInvite(code, this.revision);
  }

  /** 把请求取走的码放回来，下次登录照常带上。取走之后容器有过变化就不放回。 */
  putBack(taken: TakenInvite): void {
    if (taken.code === null || taken.revision !== this.revision) {
      return;
    }
    this.code = taken.code;
    this.revision++;
  }

  clear(): void {
    this.code = null;
    this.revision++;
  }

  /**
   * 补做上次撤回同意的清理时用：清理会同步清空容器，但撤回前的码在撤回当时已经清掉，此刻的码是用户之后才确认的，原样留下；
   * 版本一起还原，正被登录请求取走的码之后仍能放回。
   */
  keepDuring(action: () => void): void {
    const code: string | null = this.code;
    const revision: number = this.revision;
    try {
      action();
    } finally {
      this.code = code;
      this.revision = revision;
    }
  }
}

/** 一键首屏与手机号页共用的小字行数据；只读快照，排版留给登录视觉闸后。 */
export class PendingInviteRow {
  readonly code: string;
  readonly textKey: string = 'login.pending_invite';
  readonly removeKey: string = 'login.pending_invite.remove';
  readonly noticeKey: string = 'invite.notice_inviter';

  constructor(code: string) {
    this.code = code;
  }

  static of(pending: PendingInviteCode, restricted: boolean): PendingInviteRow | null {
    if (restricted) {
      return null;
    }
    const code: string | null = pending.peek();
    return code === null ? null : new PendingInviteRow(code);
  }
}
