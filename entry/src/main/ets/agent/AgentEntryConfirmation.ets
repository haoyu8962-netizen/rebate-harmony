import { ClientScope, ConfigStore, SessionState } from 'core';

/** BR-AI-12：入口只采信当前身份发出的已确认配置，切换前的在途响应不能重新打开入口。 */
export class AgentEntryConfirmation {
  private identity: string | null = null;
  private source: ConfigStore | null = null;
  private after: number = 0;
  private checked: number = 0;
  private granted: boolean = false;

  // getMe 只查清已有的绑定状态。真正绑定成功才会推进 bindingGeneration。
  static owner(env: string, privacy: string, scope: ClientScope | null, state: SessionState,
    bindingGeneration: number): string {
    const session: string = state === SessionState.PHONE_BOUND ? SessionState.LOGGED_IN : state;
    const parts: string[] = [env, privacy, session, String(bindingGeneration)];
    if (scope !== null) {
      parts.push(String(scope.epoch), String(scope.loginSerial), String(scope.sessionGeneration), scope.account ?? '');
    }
    return JSON.stringify(parts);
  }

  sync(store: ConfigStore | null, identity: string): void {
    if (this.source === store && this.identity === identity) {
      return;
    }
    const changed: boolean = this.identity !== null && this.source === store;
    this.identity = identity;
    this.source = store;
    this.checked = 0;
    this.after = changed && store !== null ? store.issuedFetchId : 0;
    // 冷启动和切换环境的第一份配置由 AppClientCore 负责。其余拉取复用已有的在途合并机制。
    if (this.after > 0 && store !== null) {
      store.requestFresh();
    }
  }

  visible(store: ConfigStore | null, owner: string): boolean {
    if (store === null || store !== this.source || owner !== this.identity || store.appliedFetchId <= this.after) {
      return false;
    }
    if (this.checked !== store.appliedFetchId) {
      this.granted = AgentEntryConfirmation.read(store.snapshotJson);
      this.checked = store.appliedFetchId;
    }
    return this.granted;
  }

  private static read(snapshot: string): boolean {
    try {
      const data = JSON.parse(snapshot) as Record<string, Object>;
      const agent = data['agent'] as Record<string, Object>;
      const features = data['features'] as Record<string, Object>;
      const flags = features['flags'] as Record<string, Object>;
      return agent['enabled'] === true && flags['agent.entry.visible'] === true;
    } catch (e) {
      return false;
    }
  }
}
