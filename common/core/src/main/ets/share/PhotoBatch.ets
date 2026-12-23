/** RA-05。序号是用户选择的顺序，不是加载完成顺序，绝不把部分成功或零成功写成全成功。 */
export class PhotoAsset {
  readonly path: string;
  readonly ext: string;
  readonly reason: string;

  constructor(path: string, ext: string, reason: string = '') {
    this.path = path;
    this.ext = ext;
    this.reason = reason;
  }

  static failed(reason: string): PhotoAsset {
    return new PhotoAsset('', '', reason);
  }
}

export class PhotoResult {
  readonly index: number;
  readonly status: string;
  readonly reason?: string;

  constructor(index: number, status: string, reason: string = '') {
    this.index = index;
    this.status = status;
    if (status === 'failed') {
      this.reason = ['permission_denied', 'too_large', 'unsupported_type', 'decode_failed', 'timeout'].includes(reason) ?
        reason : 'download_failed';
    }
  }
}

export class PhotoSummary {
  readonly total: number;
  readonly succeeded: number;
  readonly failed: number;
  readonly cancelled: number;
  readonly items: PhotoResult[];

  constructor(items: PhotoResult[]) {
    this.items = items;
    this.total = items.length;
    this.succeeded = items.filter((item: PhotoResult): boolean => item.status === 'saved').length;
    this.cancelled = items.filter((item: PhotoResult): boolean => item.status === 'cancelled').length;
    this.failed = this.total - this.succeeded - this.cancelled;
  }

  get key(): string {
    return this.succeeded === 0 ? 'share.save_images.failed' :
      (this.succeeded === this.total ? 'share.saved' : 'share.save_images.partial');
  }

  vars(): Map<string, string> {
    const vars = new Map<string, string>();
    if (this.succeeded === this.total) {
      vars.set('n', this.succeeded.toString());
    } else {
      vars.set('succeeded', this.succeeded.toString());
      vars.set('total', this.total.toString());
    }
    return vars;
  }
}

/** 这一次进页已存进相册的图（BR-TEXT-14 分享面板·保存图片）：只记存成功的，离开分享页随页面一起丢弃。 */
export class SavedPhotos {
  private readonly urls: Set<string> = new Set<string>();

  /** 所选里还没存过的下标，顺序不变；同一张图在素材里出现两次时只留第一次。 */
  pending(all: string[], selection: number[]): number[] {
    const seen: Set<string> = new Set<string>(this.urls);
    return selection.filter((index: number): boolean => {
      const fresh: boolean = !seen.has(all[index]);
      seen.add(all[index]);
      return fresh;
    });
  }

  /** chosen 与 summary.items 的 index 一一对应。 */
  record(chosen: string[], summary: PhotoSummary): void {
    for (const item of summary.items) {
      if (item.status === 'saved' && item.index < chosen.length) {
        this.urls.add(chosen[item.index]);
      }
    }
  }
}

export interface PhotoBatchPort {
  prepare(index: number, valid: () => boolean): Promise<PhotoAsset>;
  confirm(assets: PhotoAsset[]): Promise<string[]>;
  write(asset: PhotoAsset, target: string, valid: () => boolean): Promise<boolean>;
  close(): void;
}

export class PhotoBatch {
  static readonly PER_FILE_MS: number = 20000;
  static readonly TOTAL_MS: number = 60000;
  private readonly port: PhotoBatchPort;
  private readonly valid: () => boolean;
  private readonly now: () => number;
  private stopped: boolean = false;
  private started: boolean = false;
  private wake: (() => void) | null = null;
  private until: number = 0;

  constructor(port: PhotoBatchPort, valid: () => boolean, now: () => number = Date.now) {
    this.port = port;
    this.valid = valid;
    this.now = now;
  }

  cancel(): void {
    if (!this.stopped) {
      this.stopped = true;
      this.wake?.();
      this.port.close();
    }
  }

  private alive(): boolean {
    return !this.stopped && this.valid();
  }

  /** 系统确认是人机交互，不把用户阅读时间计入下载超时。取消后不会再写。 */
  private async bounded<T>(work: (current: () => boolean) => Promise<T>, fallback: T, limit: number): Promise<T> {
    if (!this.alive() || limit <= 0) {
      return fallback;
    }
    let pending = true;
    let timer = -1;
    const stop = new Promise<T>((resolve: (value: T) => void): void => {
      this.wake = (): void => {
        pending = false;
        resolve(fallback);
      };
      if (limit < Number.MAX_SAFE_INTEGER) {
        timer = setTimeout(this.wake, limit);
      }
    });
    try {
      const current = (): boolean => pending && this.alive();
      return await Promise.race([work(current), stop]);
    } finally {
      pending = false;
      this.wake = null;
      if (timer !== -1) {
        clearTimeout(timer);
      }
    }
  }

  private remaining(): number {
    return Math.min(PhotoBatch.PER_FILE_MS, this.until - this.now());
  }

  async save(count: number): Promise<PhotoSummary> {
    if (this.started || !Number.isInteger(count) || count <= 0 || count > 10) {
      return new PhotoSummary([]);
    }
    this.started = true;
    const items: PhotoResult[] = [];
    const prepared: PhotoAsset[] = [];
    const positions: number[] = [];
    for (let index = 0; index < count; index++) {
      items.push(new PhotoResult(index, 'cancelled'));
    }
    this.until = this.now() + PhotoBatch.TOTAL_MS;
    try {
      for (let index = 0; index < count && this.alive(); index++) {
        let asset = PhotoAsset.failed('download_failed');
        try {
          asset = await this.bounded<PhotoAsset>((current: () => boolean): Promise<PhotoAsset> =>
            this.port.prepare(index, current), PhotoAsset.failed('timeout'), this.remaining());
        } catch (failure) {
        }
        if (!this.alive()) {
          break;
        }
        if (asset.reason || !asset.path || !asset.ext) {
          items[index] = new PhotoResult(index, 'failed', asset.reason);
        } else {
          prepared.push(asset);
          positions.push(index);
        }
      }
      if (!this.alive() || prepared.length === 0) {
        return new PhotoSummary(items);
      }
      if (this.remaining() <= 0) {
        for (const i of positions) {
          items[i] = new PhotoResult(i, 'failed', 'timeout');
        }
        return new PhotoSummary(items);
      }
      const start = this.now();
      let targets: string[] = [];
      try {
        targets = await this.bounded<string[]>((_current: () => boolean): Promise<string[]> =>
          this.port.confirm(prepared), [], Number.MAX_SAFE_INTEGER);
      } catch (failure) {
        if (this.alive()) {
          for (const i of positions) {
            items[i] = new PhotoResult(i, 'failed', 'permission_denied');
          }
        }
        return new PhotoSummary(items);
      }
      this.until += Math.max(0, this.now() - start);
      if (!this.alive() || targets.length === 0) {
        return new PhotoSummary(items);
      }
      // 目标数量不符或相同 URI 重复时无法确定顺序，整批不写。
      if (targets.length !== prepared.length || new Set<string>(targets).size !== targets.length) {
        for (const i of positions) {
          items[i] = new PhotoResult(i, 'failed', 'permission_denied');
        }
        return new PhotoSummary(items);
      }
      for (let n = 0; n < positions.length && this.alive(); n++) {
        const i = positions[n];
        let result: boolean | null = false;
        try {
          result = await this.bounded<boolean | null>(async (current: () => boolean): Promise<boolean | null> =>
            this.port.write(prepared[n], targets[n], current), null, this.remaining());
        } catch (failure) {
        }
        if (result === true) {
          items[i] = new PhotoResult(i, 'saved');
        } else if (this.alive()) {
          items[i] = new PhotoResult(i, 'failed', result === null ? 'timeout' : 'permission_denied');
        }
      }
      return new PhotoSummary(items);
    } finally {
      this.cancel();
    }
  }
}
