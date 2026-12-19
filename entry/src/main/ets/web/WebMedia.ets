import { common } from '@kit.AbilityKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { fileUri } from '@kit.CoreFileKit';
import { systemShare } from '@kit.ShareKit';
import { BridgeCall, BridgeCode, BridgeDevice, BridgeJson, BridgeResult, BridgeSchema } from 'core';
import { CouliToast } from 'designsystem';
import { ShareViewerItem } from 'designsystem/Share';
import { PublicImage, RcpShareImageFetcher } from '../network/PublicImages';
import { AppShare, ShareFiles } from '../share/AppShare';
import { ShareDraftTexts } from '../share/ShareDraftTexts';
import { WebDraftTexts } from './WebDraftTexts';
import { LinkThumbnail } from './LinkThumbnail';

/** 预览只读取当前一张，离开或切换页面即取消。网址不直接交给 Image，避免自动跟随重定向。 */
@ObservedV2
export class WebPreview {
  @Trace items: ShareViewerItem[] = [];
  @Trace index: number = 0;
  private urls: string[] = [];
  private valid: () => boolean = (): boolean => false;
  private dir: string = '';
  private request: RcpShareImageFetcher | null = null;

  start(context: common.UIAbilityContext, call: BridgeCall): BridgeResult {
    const urls = call.params['urls'] as string[];
    const index = BridgeDevice.previewIndex(call);
    if (index < 0 || urls.some((url: string): boolean => !PublicImage.urlAllowed(url))) {
      return BridgeResult.fail(BridgeCode.INVALID_PARAMS);
    }
    this.close();
    this.valid = call.valid;
    this.dir = context.cacheDir + '/share_images/view-' + util.generateRandomUUID(true);
    this.urls = urls;
    this.index = index;
    this.items = urls.map((_url: string, i: number): ShareViewerItem => this.item(i, '', false));
    this.move(index);
    return BridgeResult.ok();
  }

  private item(i: number, uri: string, failed: boolean): ShareViewerItem {
    return new ShareViewerItem(uri, failed, false, 0, WebDraftTexts.IMAGE_LABEL + ' ' + (i + 1));
  }

  position(key: string): string {
    const vars = new Map<string, string>();
    vars.set('index', String(this.index + 1));
    vars.set('total', String(this.items.length));
    return ShareDraftTexts.format(key, vars);
  }

  move(i: number): void {
    if (!this.valid()) {
      this.close();
      return;
    }
    if (i < 0 || i >= this.urls.length) {
      return;
    }
    this.request?.close();
    this.request = null;
    this.index = i;
    if (this.items[i].src.length === 0) {
      this.request = new RcpShareImageFetcher();
      this.read(this.request, i);
    }
  }

  private async read(fetcher: RcpShareImageFetcher, index: number): Promise<void> {
    let uri = '';
    try {
      const img = await fetcher.read(this.urls[index]);
      if (this.request === fetcher && this.valid() && img.body !== null) {
        ShareFiles.ensureDir(this.dir);
        const path = this.dir + '/' + index + '.' + img.ext;
        ShareFiles.write(path, img.body);
        uri = fileUri.getUriFromPath(path);
      }
    } catch (error) {
      uri = '';
    } finally {
      fetcher.close();
    }
    if (this.request !== fetcher) {
      return;
    }
    this.request = null;
    if (!this.valid()) {
      this.close();
      return;
    }
    const list = this.items.slice();
    list[index] = this.item(index, uri, !uri);
    this.items = list;
  }

  close(): void {
    this.request?.close();
    this.request = null;
    if (this.dir) {
      ShareFiles.removeDir(this.dir);
      this.dir = '';
    }
    this.items = [];
    this.urls = [];
    this.valid = (): boolean => false;
  }
}

/** 只有系统完成事件才确认交接。原生不向网页透露目标设备、目标应用、临时 URI 或底层异常。 */
export class WebShare {
  private thumb: LinkThumbnail | null = null;
  private readonly fetcher = new RcpShareImageFetcher();
  private stopped: boolean = false;
  private dismiss: (() => void) | null = null;
  private dir: string = '';

  cancel(): void {
    this.stopped = true;
    this.thumb?.cancel();
    this.thumb = null;
    this.fetcher.close();
    if (this.dismiss !== null) {
      this.dismiss();
    }
  }

  private current(call: BridgeCall): boolean {
    return !this.stopped && call.valid();
  }

  async run(context: common.UIAbilityContext, ui: UIContext, call: BridgeCall): Promise<BridgeResult> {
    const content = BridgeSchema.objectOf(call.params['content']);
    if (content === null) {
      return BridgeResult.fail(BridgeCode.INVALID_PARAMS);
    }
    let transferred: boolean = false;
    try {
      const records: systemShare.SharedRecord[] = [];
      if (content['type'] === 'link') {
        const record: systemShare.SharedRecord = {
          utd: uniformTypeDescriptor.UniformDataType.HYPERLINK,
          content: content['url'] as string,
          title: content['title'] as string,
          description: (content['desc'] as string | undefined) ?? ''
        };
        const url = content['thumb'];
        if (typeof url === 'string' && url.length > 0 && this.current(call)) {
          const thumb = new LinkThumbnail();
          this.thumb = thumb;
          const bytes = await thumb.read(url, (): boolean => this.current(call));
          if (bytes !== null && this.current(call)) {
            record.thumbnail = bytes;
          }
        }
        records.push(record);
      } else {
        const ok = await this.images(context, call, content, records);
        if (!ok) {
          return BridgeResult.fail(this.current(call) ? BridgeCode.NATIVE_ERROR : BridgeCode.CANCELLED);
        }
      }
      if (!this.current(call)) {
        return BridgeResult.fail(BridgeCode.CANCELLED);
      }
      const channel = (call.params['channel'] as string | undefined) ?? 'system';
      if (channel !== 'system') {
        CouliToast.show(ui, WebDraftTexts.SYSTEM_SHARE);
      }
      const result = await this.present(context, records);
      transferred = result.code === BridgeCode.OK;
      return result;
    } catch (error) {
      return BridgeResult.fail(BridgeCode.NATIVE_ERROR);
    } finally {
      this.cancel();
      if (this.dir.length > 0) {
        const path = this.dir;
        if (transferred) {
          // 跨应用读取授权需要覆盖目标端打开文件的窗口，用每次调用独立的目录。
          setTimeout((): void => ShareFiles.removeDir(path), 60000);
        } else {
          ShareFiles.removeDir(path);
        }
      }
    }
  }

  private async images(context: common.UIAbilityContext, call: BridgeCall, content: BridgeJson,
    records: systemShare.SharedRecord[]): Promise<boolean> {
    const urls = content['images'] as string[];
    if (!urls.length || urls.some((url: string): boolean => !PublicImage.urlAllowed(url))) {
      return false;
    }
    this.dir = context.cacheDir + '/share_handoff/web-' + util.generateRandomUUID(true);
    ShareFiles.ensureDir(this.dir);
    const deadline = Date.now() + 60000;
    const timer = setTimeout((): void => this.fetcher.close(), 60000);
    try {
      for (const url of urls) {
        if (!this.current(call) || Date.now() >= deadline) {
          return false;
        }
        const image = await this.fetcher.read(url);
        if (image.body === null || !this.current(call) || Date.now() >= deadline) {
          return false;
        }
        const path = this.dir + '/' + records.length + '.' + image.ext;
        ShareFiles.write(path, image.body);
        const record: systemShare.SharedRecord = {
          utd: AppShare.utdOf(image.ext), uri: fileUri.getUriFromPath(path)
        };
        records.push(record);
      }
      return true;
    } finally {
      clearTimeout(timer);
    }
  }

  private present(context: common.UIAbilityContext, records: systemShare.SharedRecord[]): Promise<BridgeResult> {
    const data = new systemShare.SharedData(records[0]);
    for (let i = 1; i < records.length; i++) {
      data.addRecord(records[i]);
    }
    const panel = new systemShare.ShareController(data);
    const multiple = records.length > 1;
    const options: systemShare.ShareControllerOptions = {
      previewMode: multiple ? systemShare.SharePreviewMode.DETAIL : systemShare.SharePreviewMode.DEFAULT,
      selectionMode: multiple ? systemShare.SelectionMode.BATCH : systemShare.SelectionMode.SINGLE
    };
    return new Promise<BridgeResult>((resolve: (result: BridgeResult) => void): void => {
      let done = false;
      let grace = -1;
      let dismissed: () => void = (): void => {};
      const limit = setTimeout((): void => finish(BridgeCode.TIMEOUT), 120000);
      const finish = (code: number): void => {
        if (done) {
          return;
        }
        done = true;
        clearTimeout(limit);
        clearTimeout(grace);
        this.dismiss = null;
        try {
          panel.off('shareCompleted');
          panel.off('dismiss', dismissed);
        } catch (error) {
        }
        resolve(code === BridgeCode.OK ? BridgeDevice.flag('shared', true) : BridgeResult.fail(code));
      };
      this.dismiss = (): void => finish(BridgeCode.CANCELLED);
      try {
        panel.on('shareCompleted', (): void => finish(BridgeCode.OK));
        dismissed = (): void => {
          // 两个事件可能在同一轮分发，先等这一轮的完成回调。
          grace = setTimeout((): void => finish(BridgeCode.CANCELLED), 300);
        };
        panel.on('dismiss', dismissed);
        panel.show(context, options).catch((): void => finish(BridgeCode.NATIVE_ERROR));
      } catch (error) {
        finish(BridgeCode.NATIVE_ERROR);
      }
    });
  }
}
