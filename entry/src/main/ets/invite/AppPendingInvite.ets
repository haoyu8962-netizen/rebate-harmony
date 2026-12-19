import { MeRecord, PendingInviteCode } from 'core';

/** 路由只接收来源。邀请码、失败提示和返回动作仅在当前会话内传递一次。 */
export class InvitePass {
  readonly generation: number;
  readonly code: string | null;
  readonly failed: number | null;
  private resume: (() => void) | null;

  constructor(generation: number, code: string | null, failed: number | null, resume: () => void) {
    this.generation = generation;
    this.code = code;
    this.failed = failed;
    this.resume = resume;
  }

  finish(): void {
    const callback = this.resume;
    this.resume = null;
    if (callback !== null) {
      callback();
    }
  }
}

export class AppPendingInvite {
  static readonly shared: PendingInviteCode = new PendingInviteCode();
  static eligibleProfile: () => MeRecord | null = (): MeRecord | null => null;
  private static next: InvitePass | null = null;

  static stage(generation: number, code: string | null, failed: number | null, resume: () => void): void {
    AppPendingInvite.next = new InvitePass(generation, code, failed, resume);
  }

  static take(generation: number): InvitePass | null {
    const next = AppPendingInvite.next;
    AppPendingInvite.next = null;
    return next !== null && next.generation === generation ? next : null;
  }

  static drop(generation: number): void {
    if (AppPendingInvite.next?.generation === generation) {
      AppPendingInvite.next = null;
    }
  }

  static clear(): void {
    AppPendingInvite.next = null;
    AppPendingInvite.shared.clear();
  }
}
