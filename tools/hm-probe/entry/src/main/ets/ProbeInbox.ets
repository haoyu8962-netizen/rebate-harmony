import { common, Want } from '@kit.AbilityKit';
import { systemShare } from '@kit.ShareKit';
import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { ProbeRules } from './ProbeRules';
import { ProbeText } from './ProbeText';

@ObservedV2
export class ProbeInbox {
  static readonly shared = new ProbeInbox();
  @Trace index: number = 0;
  @Trace incoming: string = '';
  @Trace sample: string = '';
  @Trace pasted: string = '';
  @Trace message: string = '';
  @Trace ready: boolean = false;
  @Trace busy: boolean = false;
  private share: Want | null = null;
  private request: number = 0;

  accept(want: Want, source: string): void {
    if (want.action === 'ohos.want.action.sendData') {
      this.request++;
      this.index = 0;
      this.share = want;
      this.ready = true;
      this.sample = '';
      this.message = ProbeText.waiting;
    } else if (want.action === 'ohos.want.action.viewData') {
      const kind = ProbeRules.callback(want.uri ?? '');
      if (kind !== '') {
        this.index = 2;
        const log: Record<string, Object> = {};
        log['type'] = kind;
        log['start'] = source;
        log['at'] = new Date().toISOString();
        this.incoming = JSON.stringify(log, null, 2);
      }
    }
  }

  private static async dimensions(uri: string, row: Record<string, Object>): Promise<void> {
    // 只看系统分享给本进程的授权文件，不按分享文字访问文件、读取网页或接收指向本应用的路径。
    if (!/^file:\/\/(media|docs|[a-z0-9_]+(?:\.[a-z0-9_]+)+)\//i.test(uri) || uri.length > 4096 ||
      /^file:\/\/com\.couli\.hm\.probe\//i.test(uri) || /(?:\.\.|%2e|\\|[\u0000-\u001f])/i.test(uri)) {
      return;
    }
    let file: fileIo.File | null = null;
    let source: image.ImageSource | null = null;
    try {
      file = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY);
      const stat = await fileIo.stat(file.fd);
      if (stat.size <= 0 || stat.size > 50 * 1024 * 1024) {
        return;
      }
      source = image.createImageSource(file.fd);
      const info = await source.getImageInfo();
      row['width'] = info.size.width;
      row['height'] = info.size.height;
      row['mime'] = info.mimeType;
    } catch (error) {
      row['image_status'] = 'unavailable';
    } finally {
      try {
        await source?.release();
      } catch (error) {
        row['image_status'] = 'unavailable';
      }
      if (file !== null) {
        try {
          await fileIo.close(file);
        } catch (error) {
          row['image_status'] = 'unavailable';
        }
      }
    }
  }

  async read(): Promise<void> {
    const want = this.share;
    if (want === null || this.busy) {
      return;
    }
    const seq = ++this.request;
    this.share = null;
    this.ready = false;
    this.busy = true;
    this.message = '';
    try {
      const data = await systemShare.getSharedData(want);
      const records = data.getRecords();
      if (records.length > ProbeRules.MAX_RECORDS) {
        this.message = ProbeText.tooLong;
        return;
      }
      const rows: Record<string, Object>[] = [];
      for (const record of records) {
        if (seq !== this.request) {
          return;
        }
        const row: Record<string, Object> = {};
        row['utd'] = record.utd;
        if ((record.content?.length ?? 0) + (record.title?.length ?? 0) > ProbeRules.MAX_TEXT) {
          this.message = ProbeText.tooLong;
          return;
        }
        row['title'] = record.title ?? '';
        row['text'] = record.content ?? '';
        if (record.uri && record.utd !== 'general.plain-text' && record.utd !== 'general.hyperlink') {
          await ProbeInbox.dimensions(record.uri, row);
        }
        rows.push(row);
      }
      if (seq === this.request) {
        this.sample = JSON.stringify(rows, null, 2);
      }
    } catch (error) {
      if (seq === this.request) {
        this.message = ProbeText.denied;
      }
    } finally {
      this.busy = false;
    }
  }

  async paste(authorized: boolean): Promise<void> {
    if (!authorized || this.busy) {
      this.message = ProbeText.denied;
      return;
    }
    const seq = ++this.request;
    this.busy = true;
    this.message = '';
    this.pasted = '';
    try {
      const board = pasteboard.getSystemPasteboard();
      const read = board.getData();
      let detectedOk = true;
      const patterns = board.detectPatterns([pasteboard.Pattern.URL, pasteboard.Pattern.NUMBER,
        pasteboard.Pattern.EMAIL_ADDRESS]).catch((): pasteboard.Pattern[] => {
          detectedOk = false;
          return [];
        });
      const sample = await read;
      const detected = await patterns;
      if (seq !== this.request) {
        return;
      }
      const value = sample.getPrimaryText();
      if (value.length > ProbeRules.MAX_TEXT) {
        this.message = ProbeText.tooLong;
        return;
      }
      const row: Record<string, Object> = {};
      row['text'] = value;
      row['records'] = sample.getRecordCount();
      row['detected'] = detectedOk;
      row['url'] = detected.includes(pasteboard.Pattern.URL);
      row['number'] = detected.includes(pasteboard.Pattern.NUMBER);
      row['email'] = detected.includes(pasteboard.Pattern.EMAIL_ADDRESS);
      this.pasted = JSON.stringify(row, null, 2);
    } catch (error) {
      if (seq === this.request) {
        this.message = ProbeText.denied;
      }
    } finally {
      this.busy = false;
    }
  }

  async local(context: common.Context, clear: boolean): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    const path = context.filesDir + '/hm09-last.json';
    let file: fileIo.File | null = null;
    const seq = ++this.request;
    try {
      if (clear) {
        this.share = null;
        this.ready = false;
        this.sample = '';
        this.pasted = '';
        this.incoming = '';
        if (await fileIo.access(path)) {
          await fileIo.unlink(path);
        }
      } else {
        const data = this.index === 1 ? this.pasted : this.sample;
        if (!data) {
          return;
        }
        const bytes = new util.TextEncoder().encodeInto(data);
        file = await fileIo.open(path, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC |
          fileIo.OpenMode.CREATE | fileIo.OpenMode.NOFOLLOW);
        let at = 0;
        while (at < bytes.length) {
          const amount = await fileIo.write(file.fd, bytes.slice(at).buffer);
          if (amount <= 0) {
            throw new Error('write');
          }
          at += amount;
        }
        await fileIo.fsync(file.fd);
      }
      if (seq === this.request) {
        this.message = clear ? ProbeText.cleared : ProbeText.saved;
      }
    } catch (error) {
      if (seq === this.request) {
        this.message = ProbeText.fileError;
      }
    } finally {
      if (file !== null) {
        try {
          await fileIo.close(file);
        } catch (error) {
          this.message = ProbeText.fileError;
        }
      }
      this.busy = false;
    }
  }
}
