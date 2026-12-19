import { BusinessError } from '@kit.BasicServicesKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { ShareImageFetcher } from 'core';

const IMAGE_MAX_BYTES: number = 10 * 1024 * 1024;
const IMAGE_CONNECT_MS: number = 10000;
const IMAGE_TRANSFER_MS: number = 20000;

/**
 * 生产取图：RCP GET（只认 https，200 且有 body，不超过上限）。不带任何凭据与 Cookie（图片地址是联盟商品接口原样给的公开地址）。
 */
export class RcpShareImageFetcher implements ShareImageFetcher {
  private session: rcp.Session | null = null;

  fetch(url: string): Promise<ArrayBuffer | null> {
    if (!/^https:\/\//i.test(url)) {
      return Promise.resolve<ArrayBuffer | null>(null);
    }
    try {
      if (this.session === null) {
        const timeout: rcp.Timeout = {
          connectMs: IMAGE_CONNECT_MS,
          transferMs: IMAGE_TRANSFER_MS
        };
        const transfer: rcp.TransferConfiguration = {
          timeout: timeout
        };
        const configuration: rcp.Configuration = {
          transfer: transfer
        };
        const sessionConfig: rcp.SessionConfiguration = {
          requestConfiguration: configuration
        };
        this.session = rcp.createSession(sessionConfig);
      }
      return this.session.get(url).then((response: rcp.Response): ArrayBuffer | null => {
        const body: ArrayBuffer | undefined = response.body;
        if (response.statusCode !== 200 || body === undefined || body.byteLength === 0 || body.byteLength > IMAGE_MAX_BYTES) {
          return null;
        }
        return body;
      }, (_e: BusinessError): ArrayBuffer | null => null);
    } catch (e) {
      return Promise.resolve<ArrayBuffer | null>(null);
    }
  }

  close(): void {
    try {
      this.session?.close();
    } catch (e) {
      // 关闭失败不影响页面离开。
    }
    this.session = null;
  }
}
