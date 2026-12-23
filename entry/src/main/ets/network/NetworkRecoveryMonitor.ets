import { BusinessError } from '@kit.BasicServicesKit';
import { connection } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { NetworkRecovery } from 'core';

const DOMAIN: number = 0x0000;
const TAG: string = 'CouliNetwork';

/**
 * 监听默认网络，从不通变为可用时调一次 onRecovered（BR-ID-11；权限 GET_NETWORK_INFO，安装时授予、不弹窗）。
 * 监听不上时只是没有这个时机，设备注册照常按退避重试。
 */
export class NetworkRecoveryMonitor {
  private net: connection.NetConnection | null = null;

  /** 开始监听；已在监听时不重复。 */
  start(onRecovered: () => void): void {
    if (this.net !== null) {
      return;
    }
    try {
      const recovery: NetworkRecovery = new NetworkRecovery(connection.getDefaultNetSync().netId, onRecovered);
      const net: connection.NetConnection = connection.createNetConnection();
      this.net = net;
      net.on('netAvailable', (handle: connection.NetHandle): void => recovery.available(handle.netId));
      net.on('netLost', (handle: connection.NetHandle): void => recovery.lost(handle.netId));
      net.register((error: BusinessError): void => {
        if (error) {
          NetworkRecoveryMonitor.unavailable(error);
        }
      });
    } catch (e) {
      NetworkRecoveryMonitor.unavailable(e as BusinessError);
    }
  }

  private static unavailable(error: BusinessError): void {
    hilog.warn(DOMAIN, TAG, 'network recovery monitor unavailable code=%{public}d', error.code);
  }
}
