/**
 * 判断「网络从不通变为可用」（BR-ID-11：恢复时提前补一次设备注册）。两种情形：没有默认网络 → 有；有网络但上不了网（如需要认证的
 * Wi-Fi）→ 系统确认能上网。只记默认网络的编号与能否上网，不读网络名称、地址等信息。
 * 换到另一个可用网络不算恢复；旧网络晚到的通知不处理。
 */
export class NetworkRecovery {
  /** 系统约定：0 = 没有默认网络。 */
  static readonly NONE: number = 0;
  private readonly onRecovered: () => void;
  private current: number;
  private validated: boolean;

  constructor(initial: number, validated: boolean, onRecovered: () => void) {
    this.current = initial;
    this.validated = validated;
    this.onRecovered = onRecovered;
  }

  available(netId: number): void {
    const recovered: boolean = this.current === NetworkRecovery.NONE;
    this.current = netId;
    if (recovered) {
      this.onRecovered();
    }
  }

  capabilities(netId: number, validated: boolean): void {
    if (netId !== this.current) {
      return;
    }
    const recovered: boolean = validated && !this.validated;
    this.validated = validated;
    if (recovered) {
      this.onRecovered();
    }
  }

  lost(netId: number): void {
    if (netId === this.current) {
      this.offline();
    }
  }

  offline(): void {
    this.current = NetworkRecovery.NONE;
    this.validated = false;
  }
}
