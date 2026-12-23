import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { PhotoAsset, PhotoBatch, PhotoBatchPort, PhotoSummary, ShareImageLoader } from 'core';
import { AppClientCore } from '../clientcore/AppClientCore';
import { PublicImage, RcpShareImageFetcher } from '../network/PublicImages';
import { ShareFiles } from './AppShare';

/** 只有系统明确返回的照片目标可写。原生页面复用已校验的临时文件，网页只接受远程地址。 */
class PhotoLibraryPort implements PhotoBatchPort {
  private readonly context: common.UIAbilityContext;
  private readonly urls: string[];
  private readonly cache: ShareImageLoader | null;
  private readonly indices: number[];
  private readonly valid: () => boolean;
  private readonly dir: string;
  private readonly downloader = new RcpShareImageFetcher();
  private closed: boolean = false;

  constructor(context: common.UIAbilityContext, urls: string[], valid: () => boolean,
    cache: ShareImageLoader | null, indices: number[]) {
    this.context = context;
    this.valid = valid;
    this.urls = urls.slice();
    this.cache = cache;
    this.indices = indices.slice();
    this.dir = context.cacheDir + '/share_album/' + util.generateRandomUUID();
  }

  async prepare(index: number, current: () => boolean): Promise<PhotoAsset> {
    if (this.closed || !current()) {
      return PhotoAsset.failed('download_failed');
    }
    if (this.cache !== null && index < this.indices.length) {
      const i = this.indices[index];
      const path = this.cache.path(i);
      const ext = this.cache.ext(i);
      if (path && ext && path.startsWith(this.context.cacheDir + '/share_images/') && ShareFiles.exists(path)) {
        return new PhotoAsset(path, ext);
      }
    }
    const result: PublicImage = await this.downloader.read(this.urls[index]);
    if (this.closed || !current() || result.body === null) {
      return PhotoAsset.failed(result.error || 'download_failed');
    }
    ShareFiles.ensureDir(this.dir);
    const path = this.dir + '/' + index + '.' + result.ext;
    ShareFiles.write(path, result.body);
    return new PhotoAsset(path, result.ext);
  }

  async confirm(assets: PhotoAsset[]): Promise<string[]> {
    const active = (): boolean => !this.closed && this.valid();
    return AppClientCore.shared.photoTargets(active, async (): Promise<string[]> => {
      const files: string[] = [];
      const configs: photoAccessHelper.PhotoCreationConfig[] = [];
      for (const asset of assets) {
        files.push(fileUri.getUriFromPath(asset.path));
        const config: photoAccessHelper.PhotoCreationConfig = {
          fileNameExtension: asset.ext,
          photoType: photoAccessHelper.PhotoType.IMAGE
        };
        configs.push(config);
      }
      if (!active()) {
        return [];
      }
      const helper = photoAccessHelper.getPhotoAccessHelper(this.context);
      try {
        return await helper.showAssetsCreationDialog(files, configs);
      } finally {
        await helper.release().catch((): void => {});
      }
    });
  }

  async write(asset: PhotoAsset, target: string, current: () => boolean): Promise<boolean> {
    if (!current() || !target.startsWith('file://media/')) {
      return false;
    }
    const input = await fileIo.open(asset.path, fileIo.OpenMode.READ_ONLY);
    try {
      const bytes = (await fileIo.stat(input.fd)).size;
      if (!current() || bytes <= 0 || bytes > 10 * 1024 * 1024) {
        return false;
      }
      const output = await fileIo.open(target, fileIo.OpenMode.WRITE_ONLY);
      try {
        if (!current()) {
          return false;
        }
        await fileIo.copyFile(input.fd, output.fd);
        await fileIo.fsync(output.fd);
        return (await fileIo.stat(output.fd)).size === bytes;
      } finally {
        await fileIo.close(output);
      }
    } finally {
      await fileIo.close(input);
    }
  }

  close(): void {
    this.closed = true;
    this.downloader.close();
    ShareFiles.removeDir(this.dir);
  }
}

/** 页面持有，离页立即取消。选择顺序和数量固定到点击的一刻。 */
export class AlbumSaver {
  private active: PhotoBatch | null = null;

  async save(context: common.UIAbilityContext, urls: string[], valid: () => boolean,
    cache: ShareImageLoader | null = null, indices: number[] = []): Promise<PhotoSummary | null> {
    if (this.active !== null || !valid() || urls.length === 0 || urls.length > (cache === null ? 9 : 10)) {
      return null;
    }
    const batch = new PhotoBatch(new PhotoLibraryPort(context, urls, valid, cache, indices), valid);
    this.active = batch;
    try {
      return await batch.save(urls.length);
    } finally {
      batch.cancel();
      if (this.active === batch) {
        this.active = null;
      }
    }
  }

  cancel(): void {
    this.active?.cancel();
    this.active = null;
  }
}
