import { BusinessError } from '@kit.BasicServicesKit';
import { connection } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { NetworkRecovery } from 'core';

const DOMAIN: number = 0x0000;
const TAG: string = 'CouliNetwork';

/**
 * 监听默认网络，从不通变为可用时调一次 onRecovered（BR-ID-11；权限 GET_NETWORK_INFO，安装时授予、不弹窗）。
 * 监听不上时只是没有这个时机，设备注册照常按退避重试，下次 start 再试。
 */
export class NetworkRecoveryMonitor {
  private readonly onRecovered: () => void;
  private net: connection.NetConnection | null = null;

  constructor(onRecovered: () => void) {
    this.onRecovered = onRecovered;
  }

  /** 开始监听；已在监听时不重复。 */
  start(): void {
    if (this.net !== null) {
      return;
    }
    try {
      const initial: connection.NetHandle = connection.getDefaultNetSync();
      const recovery: NetworkRecovery = new NetworkRecovery(initial.netId, initial.netId !== NetworkRecovery.NONE &&
        NetworkRecoveryMonitor.canReachInternet(connection.getNetCapabilitiesSync(initial)), this.onRecovered);
      const net: connection.NetConnection = connection.createNetConnection();
      net.on('netAvailable', (handle: connection.NetHandle): void => recovery.available(handle.netId));
      net.on('netCapabilitiesChange', (info: connection.NetCapabilityInfo): void =>
        recovery.capabilities(info.netHandle.netId, NetworkRecoveryMonitor.canReachInternet(info.netCap)));
      net.on('netLost', (handle: connection.NetHandle): void => recovery.lost(handle.netId));
      this.net = net;
      net.register((error: BusinessError): void => {
        if (error) {
          this.failed(net, error);
          return;
        }
        if (this.net !== net) {
          // 注册完成之前已停止（那时还注销不掉）：现在补上。
          NetworkRecoveryMonitor.unregister(net);
          return;
        }
        this.recheck(recovery);
      });
    } catch (e) {
      this.failed(this.net, e as BusinessError);
    }
  }

  /** 停止监听（撤回同意）。 */
  stop(): void {
    const net: connection.NetConnection | null = this.net;
    this.net = null;
    if (net !== null) {
      NetworkRecoveryMonitor.unregister(net);
    }
  }

  private static unregister(net: connection.NetConnection): void {
    try {
      net.unregister((error: BusinessError): void => {
        if (error) {
          NetworkRecoveryMonitor.log(error);
        }
      });
    } catch (e) {
      NetworkRecoveryMonitor.log(e as BusinessError);
    }
  }

  /** 读初始状态与监听生效之间断网的，系统不会再通知断开：重读一次。 */
  private recheck(recovery: NetworkRecovery): void {
    try {
      if (connection.getDefaultNetSync().netId === NetworkRecovery.NONE) {
        recovery.offline();
      }
    } catch (e) {
      NetworkRecoveryMonitor.log(e as BusinessError);
    }
  }

  private failed(net: connection.NetConnection | null, error: BusinessError): void {
    if (this.net === net) {
      this.net = null;
    }
    NetworkRecoveryMonitor.log(error);
  }

  private static canReachInternet(capabilities: connection.NetCapabilities): boolean {
    return capabilities.networkCap?.includes(connection.NetCap.NET_CAPABILITY_VALIDATED) === true;
  }

  private static log(error: BusinessError): void {
    hilog.warn(DOMAIN, TAG, 'network recovery monitor code=%{public}d', error.code);
  }
}
