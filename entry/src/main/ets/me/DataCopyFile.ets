import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { fileIo, picker } from '@kit.CoreFileKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { DataCopies, DataCopySaver, PublicPhotoUrl } from 'core';

const MAX_FILE_BYTES: number = 256 * 1024 * 1024;
const TIMEOUT_MS: number = 120000;

/** 不向浏览器暴露临时 URL，不转发 Cookie 和业务身份。沙箱文件仅通过本次打开的描述符存活。 */
export class DataCopyFile implements DataCopySaver {
  private readonly context: common.UIAbilityContext;
  private session: rcp.Session | null = null;
  private closed: boolean = false;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  cancel(): void {
    this.closed = true;
    this.stop();
  }

  private stop(): void {
    const session = this.session;
    this.session = null;
    try {
      session?.close();
    } catch (error) {
      // 禁止记录可能包含临时链接的网络异常。
    }
  }

  async save(url: string, active: () => boolean): Promise<string> {
    const current = (): boolean => !this.closed && active();
    if (!current() || this.session !== null || !PublicPhotoUrl.allowed(url)) {
      return DataCopies.FAILED;
    }
    const path = this.context.cacheDir + '/.copy-' + util.generateRandomUUID();
    let tmp: fileIo.File | null = null;
    let unlinked = false;
    try {
      tmp = await fileIo.open(path, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.NOFOLLOW);
      await fileIo.unlink(path);
      unlinked = true;
      if (!current() || !await this.receive(tmp.fd, url, current) || !current()) {
        return DataCopies.FAILED;
      }
      const options = new picker.DocumentSaveOptions();
      options.newFileNames = ['couli-data.zip'];
      const uris = await new picker.DocumentViewPicker(this.context).save(options);
      if (!current() || uris.length !== 1 || !uris[0]) {
        return DataCopies.CANCELLED;
      }
      return await DataCopyFile.deliver(tmp.fd, uris[0], current);
    } catch (error) {
      return DataCopies.FAILED;
    } finally {
      this.stop();
      if (tmp !== null) {
        try {
          await fileIo.close(tmp);
        } catch (error) {
        }
        if (!unlinked) {
          try {
            await fileIo.unlink(path);
          } catch (error) {
          }
        }
      }
    }
  }

  private async receive(fd: number, url: string, current: () => boolean): Promise<boolean> {
    let invalid = false;
    const reject = (): void => {
      invalid = true;
      this.stop();
    };
    const events: rcp.HttpEventsHandler = {
      onDownloadProgress: (total: number, size: number): void => {
        if (total > MAX_FILE_BYTES || size > MAX_FILE_BYTES || !current()) {
          reject();
        }
      }
    };
    const config: rcp.SessionConfiguration = {
      requestConfiguration: {
        transfer: { autoRedirect: false, timeout: { connectMs: 10000, transferMs: TIMEOUT_MS } },
        tracing: { httpEventsHandler: events }
      }
    };
    const live = rcp.createSession(config);
    this.session = live;
    const timer = setTimeout(reject, TIMEOUT_MS);
    try {
      const target: rcp.DownloadToFile = { kind: 'file', file: fd };
      const response = await live.get(url, target);
      if (invalid || response.statusCode !== 200 || !current()) {
        return false;
      }
    } finally {
      clearTimeout(timer);
      this.stop();
    }
    const size = (await fileIo.stat(fd)).size;
    if (size < 98 || size > MAX_FILE_BYTES) {
      return false;
    }
    const head = new ArrayBuffer(10);
    const end = new ArrayBuffer(22);
    fileIo.lseek(fd, 0);
    if (await fileIo.read(fd, head) !== head.byteLength) {
      return false;
    }
    fileIo.lseek(fd, size - end.byteLength);
    if (await fileIo.read(fd, end) !== end.byteLength) {
      return false;
    }
    fileIo.lseek(fd, 0);
    return DataCopies.archive(new Uint8Array(head), new Uint8Array(end), size);
  }

  private static async deliver(fd: number, uri: string, current: () => boolean): Promise<string> {
    const target = await fileIo.open(uri, fileIo.OpenMode.WRITE_ONLY);
    let started = false;
    let completed = false;
    try {
      if (!current()) {
        return DataCopies.CANCELLED;
      }
      started = true;
      await fileIo.truncate(target.fd, 0);
      if (!current()) {
        return DataCopies.CANCELLED;
      }
      await fileIo.copyFile(fd, target.fd);
      await fileIo.fsync(target.fd);
      const received = (await fileIo.stat(target.fd)).size;
      const expected = (await fileIo.stat(fd)).size;
      completed = current() && received === expected;
      return completed ? DataCopies.SAVED : DataCopies.FAILED;
    } finally {
      if (started && !completed) {
        try {
          await fileIo.truncate(target.fd, 0);
        } catch (error) {
        }
      }
      await fileIo.close(target);
    }
  }
}
