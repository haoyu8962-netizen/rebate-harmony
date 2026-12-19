import { rcp } from '@kit.RemoteCommunicationKit';
import { image } from '@kit.ImageKit';
import { PublicPhotoUrl, ShareImageFetcher, ShareImageKind } from 'core';

const IMAGE_MAX_BYTES: number = 10 * 1024 * 1024;
const IMAGE_CONNECT_MS: number = 10000;
const IMAGE_TRANSFER_MS: number = 20000;
const MAX_PIXELS: number = 40000000;

export class PublicImage {
  readonly body: ArrayBuffer | null;
  readonly ext: string;
  readonly error: string;

  constructor(body: ArrayBuffer | null, ext: string, error: string = '') {
    this.body = body;
    this.ext = ext;
    this.error = error;
  }

  static fail(reason: string): PublicImage {
    return new PublicImage(null, '', reason);
  }

  /** 公开图片不接收含用户凭据、IP 地址或非 HTTPS 的来源；不跟随跨域重定向。 */
  static urlAllowed(value: string): boolean {
    return PublicPhotoUrl.allowed(value);
  }

  static sizeAllowed(width: number, height: number): boolean {
    return Number.isInteger(width) && Number.isInteger(height) && width > 0 && height > 0 &&
      width <= 16384 && height <= 16384 && width * height <= MAX_PIXELS;
  }

  static async inspect(data: ArrayBuffer, mime: string): Promise<PublicImage> {
    if (data.byteLength > IMAGE_MAX_BYTES) {
      return PublicImage.fail('too_large');
    }
    const ext = ShareImageKind.extOf(new Uint8Array(data));
    const type = mime.split(';')[0].trim().toLowerCase();
    if (!ext || (type !== 'image/' + ext && !(ext === 'jpg' && type === 'image/jpeg'))) {
      return PublicImage.fail('unsupported_type');
    }
    let source: image.ImageSource | null = null;
    let decoded: image.PixelMap | null = null;
    try {
      source = image.createImageSource(data);
      const info = await source.getImageInfo();
      const width = info.size.width;
      const height = info.size.height;
      if (!PublicImage.sizeAllowed(width, height)) {
        return PublicImage.fail('too_large');
      }
      const scale = Math.min(1, 128 / Math.max(width, height));
      const options: image.DecodingOptions = {
        desiredSize: { width: Math.max(1, Math.round(width * scale)), height: Math.max(1, Math.round(height * scale)) }
      };
      decoded = await source.createPixelMap(options);
      return new PublicImage(data, ext);
    } catch (error) {
      return PublicImage.fail('decode_failed');
    } finally {
      if (decoded !== null) {
        await decoded.release().catch((): void => {});
      }
      if (source !== null) {
        await source.release().catch((): void => {});
      }
    }
  }
}

/** 图片网络隔离于业务 ApiClient。分块限量，不携带业务头，也不把 URL、响应内容写到日志。 */
export class RcpShareImageFetcher implements ShareImageFetcher {
  private readonly active: Set<rcp.Session> = new Set<rcp.Session>();
  private closed: boolean = false;

  async fetch(url: string): Promise<ArrayBuffer | null> {
    return (await this.read(url)).body;
  }

  async read(url: string, icon: boolean = false): Promise<PublicImage> {
    if (this.closed || !PublicImage.urlAllowed(url)) {
      return PublicImage.fail('download_failed');
    }
    let session: rcp.Session | null = null;
    let large = false;
    let timeout = false;
    let timer = -1;
    try {
      const transfer: rcp.TransferConfiguration = {
        autoRedirect: false,
        timeout: { connectMs: IMAGE_CONNECT_MS, transferMs: IMAGE_TRANSFER_MS }
      };
      const config: rcp.SessionConfiguration = { requestConfiguration: { transfer: transfer } };
      const live = rcp.createSession(config);
      session = live;
      this.active.add(live);
      timer = setTimeout((): void => {
        timeout = true;
        this.stop(live);
      }, IMAGE_TRANSFER_MS);
      const chunks: Uint8Array[] = [];
      let size = 0;
      const response = await live.get(url, (data: ArrayBuffer): void => {
        if (large || timeout || this.closed) {
          return;
        }
        size += data.byteLength;
        if (size > (icon ? 512 * 1024 : IMAGE_MAX_BYTES)) {
          large = true;
          this.stop(live);
        } else if (data.byteLength > 0) {
          chunks.push(new Uint8Array(data).slice());
        }
      });
      if (timeout || large || this.closed || response.statusCode !== 200 || size === 0) {
        return PublicImage.fail(large ? 'too_large' : timeout ? 'timeout' : 'download_failed');
      }
      const data = new ArrayBuffer(size);
      const body = new Uint8Array(data);
      let at = 0;
      for (const chunk of chunks) {
        body.set(chunk, at);
        at += chunk.byteLength;
      }
      const type = response.headers['content-type'] ?? response.headers['Content-Type'];
      // 运营位还接受由哈希锁定的 SVG，交 AppSlots 验摘要后才显示，不进入相册或分享。
      if (icon) {
        return new PublicImage(data, '');
      }
      const result = await PublicImage.inspect(data, typeof type === 'string' ? type as string : '');
      return timeout || this.closed ? PublicImage.fail(timeout ? 'timeout' : 'download_failed') : result;
    } catch (error) {
      return PublicImage.fail(large ? 'too_large' : timeout ? 'timeout' : 'download_failed');
    } finally {
      if (timer !== -1) {
        clearTimeout(timer);
      }
      if (session !== null) {
        this.stop(session);
      }
    }
  }

  private stop(session: rcp.Session): void {
    if (this.active.delete(session)) {
      try {
        session.close();
      } catch (failure) {
      }
    }
  }

  close(): void {
    this.closed = true;
    for (const session of Array.from(this.active.values())) {
      this.stop(session);
    }
  }
}
