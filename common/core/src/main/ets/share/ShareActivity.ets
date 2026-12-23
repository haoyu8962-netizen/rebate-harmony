import {
  ClientEvent, ClientEvents, EventShareCopyKind, EventShareHandoffHandoffChannel, EventShareHandoffResult
} from 'generated';
import { PhotoSummary } from './PhotoBatch';

const PAGE: string = 'ProductShare';

/** 输入限定为动作、分类与数量。永远不传入或记录口令、推广链接、会话标识、文案、相册路径。 */
export class ShareActivity {
  private readonly current: () => boolean;
  private readonly track: (event: ClientEvent) => void;

  constructor(current: () => boolean, track: (event: ClientEvent) => void) {
    this.current = current;
    this.track = track;
  }

  private send(event: ClientEvent): void {
    try {
      if (this.current()) {
        this.track(event);
      }
    } catch (_) {
      // 埋点不能改变复制、生成、交接的用户结果。
    }
  }

  generated(ok: boolean): void {
    this.send(ClientEvents.shareGenerate(PAGE, ok ? 'success' : 'failed'));
  }

  copied(tokenOnly: boolean, hasTpwd: boolean): void {
    const kind = tokenOnly ? (hasTpwd ? EventShareCopyKind.TPWD_ONLY : EventShareCopyKind.LINK_ONLY)
      : EventShareCopyKind.FULL_TEXT;
    this.send(ClientEvents.shareCopy(PAGE, kind));
  }

  saved(summary: PhotoSummary): void {
    if (summary.total < 1 || summary.total > 10) {
      return;
    }
    this.send(ClientEvents.shareSaveImages(PAGE, summary.total, summary.succeeded, summary.failed, summary.cancelled));
    if (summary.cancelled > 0) {
      this.send(ClientEvents.shareCancel(PAGE, 'save_images'));
    }
  }

  /** 面板 show 成功只代表交给系统，不推断发送或接收。dismiss 不是明确取消。 */
  handedOff(opened: boolean): void {
    this.send(ClientEvents.shareHandoff(PAGE, EventShareHandoffHandoffChannel.SYSTEM,
      opened ? EventShareHandoffResult.HANDED_OFF : EventShareHandoffResult.FAILED));
  }

  cancelGeneration(): void {
    this.send(ClientEvents.shareCancel(PAGE, 'generate'));
  }

  cancelReview(): void {
    this.send(ClientEvents.shareCancel(PAGE, 'handoff'));
  }
}
