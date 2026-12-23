/**
 * 判断「网络从不通变为可用」（BR-ID-11：恢复时提前补一次设备注册）。只记当前默认网络的编号，不读网络名称、地址等信息。
 * 换到另一个可用网络不算恢复；旧网络晚到的断开通知也不当成断网。
 */
export class NetworkRecovery {
  /** 系统约定：0 = 没有默认网络。 */
  static readonly NONE: number = 0;
  private readonly onRecovered: () => void;
  private current: number;

  constructor(initial: number, onRecovered: () => void) {
    this.current = initial;
    this.onRecovered = onRecovered;
  }

  available(netId: number): void {
    const recovered: boolean = this.current === NetworkRecovery.NONE;
    this.current = netId;
    if (recovered) {
      this.onRecovered();
    }
  }

  lost(netId: number): void {
    if (netId === this.current) {
      this.current = NetworkRecovery.NONE;
    }
  }
}
