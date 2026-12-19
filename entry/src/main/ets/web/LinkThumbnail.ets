import { image } from '@kit.ImageKit';
import { PublicImage, RcpShareImageFetcher } from '../network/PublicImages';

const MAX_THUMB_BYTES: number = 32 * 1024;
const MAX_SIDE: number = 192;
const MAX_DECODE_EDGE: number = 768;
const OPTIONAL_TIMEOUT_MS: number = 1800;

/** 每次分享独立持有。链接不依赖图片成功，超时后不再等待解码，迟到的结果只释放资源。 */
export class LinkThumbnail {
  private readonly fetcher = new RcpShareImageFetcher();
  private complete: ((bytes: Uint8Array | null) => void) | null = null;
  private stopped: boolean = false;
  private timer: number = -1;

  cancel(): void {
    this.finish(null);
  }

  private finish(bytes: Uint8Array | null): void {
    if (this.stopped) {
      return;
    }
    this.stopped = true;
    if (this.timer !== -1) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
    this.fetcher.close();
    const done = this.complete;
    this.complete = null;
    if (done !== null) {
      done(bytes);
    }
  }

  async read(url: string, current: () => boolean): Promise<Uint8Array | null> {
    if (this.stopped || this.complete !== null || !current() || !PublicImage.urlAllowed(url)) {
      return null;
    }
    const deadline = Date.now() + OPTIONAL_TIMEOUT_MS;
    const active = (): boolean => !this.stopped && current() && Date.now() < deadline;
    return new Promise<Uint8Array | null>((resolve: (bytes: Uint8Array | null) => void): void => {
      this.complete = resolve;
      this.timer = setTimeout((): void => this.finish(null), OPTIONAL_TIMEOUT_MS);
      this.load(url, active).then((bytes: Uint8Array | null): void => {
        this.finish(active() ? bytes : null);
      }).catch((): void => this.finish(null));
    });
  }

  private async load(url: string, active: () => boolean): Promise<Uint8Array | null> {
    const file = await this.fetcher.read(url);
    if (!active() || file.body === null) {
      return null;
    }
    const source = image.createImageSource(file.body);
    let map: image.PixelMap | null = null;
    try {
      const info = await source.getImageInfo();
      const width = info.size.width;
      const height = info.size.height;
      if (!active() || !PublicImage.sizeAllowed(width, height)) {
        return null;
      }
      const scale = Math.min(1, MAX_SIDE / Math.min(width, height), MAX_DECODE_EDGE / Math.max(width, height));
      const options: image.DecodingOptions = {
        editable: true,
        desiredSize: { width: Math.max(1, Math.round(width * scale)), height: Math.max(1, Math.round(height * scale)) }
      };
      map = await source.createPixelMap(options);
      if (!active() || !await this.square(map, active) || !active()) {
        return null;
      }
      return await this.encode(map, active);
    } finally {
      if (map !== null) {
        await map.release().catch((): void => {});
      }
      await source.release().catch((): void => {});
    }
  }

  private async square(map: image.PixelMap, active: () => boolean): Promise<boolean> {
    const decoded = await map.getImageInfo();
    const w = decoded.size.width;
    const h = decoded.size.height;
    const side = Math.min(w, h, MAX_SIDE);
    if (!active() || !PublicImage.sizeAllowed(w, h) || w > MAX_DECODE_EDGE || h > MAX_DECODE_EDGE) {
      return false;
    }
    if (w === side && h === side) {
      return true;
    }
    const region: image.Region = {
      x: Math.floor((w - side) / 2), y: Math.floor((h - side) / 2), size: { width: side, height: side }
    };
    await map.crop(region);
    const result = await map.getImageInfo();
    return result.size.width === side && result.size.height === side;
  }

  private async encode(map: image.PixelMap, active: () => boolean): Promise<Uint8Array | null> {
    const packer = image.createImagePacker();
    try {
      for (const quality of [88, 72, 55, 36, 20]) {
        if (!active()) {
          return null;
        }
        const options: image.PackingOption = { format: 'image/jpeg', quality: quality, needsPackProperties: false };
        const bytes = new Uint8Array(await packer.packToData(map, options));
        const n = bytes.byteLength;
        if (n >= 4 && n <= MAX_THUMB_BYTES && bytes[0] === 0xff && bytes[1] === 0xd8 &&
          bytes[n - 2] === 0xff && bytes[n - 1] === 0xd9) {
          return bytes;
        }
      }
      return null;
    } catch (error) {
      return null;
    } finally {
      await packer.release().catch((): void => {});
    }
  }
}
