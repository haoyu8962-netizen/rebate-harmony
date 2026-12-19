import { ShareImageKind } from './ShareModels';

/**
 * 分享页素材图的取图与本地落盘（F6「图片为本页当前显示的同一份图片字节」）：每张图只取一次字节、写进本页的图片缓存文件，网格、大图预览
 * 都显示这个本地文件，交给系统分享时复制同一个文件——显示的与交出去的是同一份字节。取图与写文件由 App 注入（生产经 RCP 与 fileIo，
 * Debug 假服务按图片地址给测试图）；这里只管状态与归属（页面出栈后迟到的结果丢弃）。
 */
/** 只取字节的一侧（生产经 RCP；Debug / Staging 由 BuildVariant 包一层，假服务打开时按测试图地址给包内测试图）。 */
export interface ShareImageFetcher {
  /** 取图片字节；失败为 null。 */
  fetch(url: string): Promise<ArrayBuffer | null>;
}

export interface ShareImagePort {
  /** 取图片字节；失败为 null。 */
  fetch(url: string): Promise<ArrayBuffer | null>;

  /** 写进本页的图片缓存，返回本地文件路径；失败为 null。ext 为 ShareImageKind 的扩展名。 */
  store(index: number, bytes: ArrayBuffer, ext: string): string | null;
}

export class ShareImageStatus {
  static readonly LOADING: string = 'loading';
  static readonly READY: string = 'ready';
  static readonly FAILED: string = 'failed';
}

export class ShareImageLoader {
  private readonly urls: string[];
  private readonly port: ShareImagePort;
  private readonly statuses: string[] = [];
  private readonly paths: string[] = [];
  private readonly exts: string[] = [];
  private readonly generations: number[] = [];
  private disposed: boolean = false;
  onChange: () => void = () => {
  };

  constructor(urls: string[], port: ShareImagePort) {
    this.urls = urls.slice();
    this.port = port;
    for (let i: number = 0; i < this.urls.length; i++) {
      this.statuses.push(ShareImageStatus.LOADING);
      this.paths.push('');
      this.exts.push('');
      this.generations.push(0);
    }
  }

  get count(): number {
    return this.urls.length;
  }

  status(index: number): string {
    return index >= 0 && index < this.statuses.length ? this.statuses[index] : ShareImageStatus.FAILED;
  }

  /** 已落盘的本地路径；没有为空串。 */
  path(index: number): string {
    return this.status(index) === ShareImageStatus.READY ? this.paths[index] : '';
  }

  ext(index: number): string {
    return this.status(index) === ShareImageStatus.READY ? this.exts[index] : '';
  }

  /** 这些下标的图都已就绪。 */
  allReady(indices: number[]): boolean {
    for (const i of indices) {
      if (this.status(i) !== ShareImageStatus.READY) {
        return false;
      }
    }
    return true;
  }

  loadAll(): void {
    for (let i: number = 0; i < this.urls.length; i++) {
      this.load(i);
    }
  }

  /** 单张失败后的【重试】：只重取这一张。 */
  retry(index: number): boolean {
    if (this.disposed || this.status(index) !== ShareImageStatus.FAILED) {
      return false;
    }
    this.load(index);
    return true;
  }

  /** 页面出栈：之后到达的字节不再落盘、不再通知。 */
  dispose(): void {
    this.disposed = true;
  }

  private load(index: number): void {
    if (this.disposed || index < 0 || index >= this.urls.length) {
      return;
    }
    const generation: number = ++this.generations[index];
    this.statuses[index] = ShareImageStatus.LOADING;
    this.emit();
    let pending: Promise<ArrayBuffer | null>;
    try {
      pending = this.port.fetch(this.urls[index]);
    } catch (e) {
      pending = Promise.resolve<ArrayBuffer | null>(null);
    }
    pending.catch((): ArrayBuffer | null => null).then((bytes: ArrayBuffer | null): void => {
      if (this.disposed || generation !== this.generations[index]) {
        return;
      }
      const ext: string = bytes === null ? '' : ShareImageKind.extOf(new Uint8Array(bytes));
      let path: string | null = null;
      if (bytes !== null && ext.length > 0) {
        try {
          path = this.port.store(index, bytes, ext);
        } catch (e) {
          path = null;
        }
      }
      if (path === null) {
        this.statuses[index] = ShareImageStatus.FAILED;
      } else {
        this.statuses[index] = ShareImageStatus.READY;
        this.paths[index] = path;
        this.exts[index] = ext;
      }
      this.emit();
    });
  }

  private emit(): void {
    if (this.disposed) {
      return;
    }
    try {
      this.onChange();
    } catch (e) {
      // 页面回调出错不影响取图状态。
    }
  }
}
