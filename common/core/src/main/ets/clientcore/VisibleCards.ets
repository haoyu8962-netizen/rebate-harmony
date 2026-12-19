import { ExposureTracker } from '../home/HomePolicies';

class VisibleSlot {
  readonly key: string;
  readonly spm: string;
  readonly tracker: ExposureTracker;
  timer: number = -1;
  started: number = 0;
  generation: number = 0;

  constructor(key: string, spm: string) {
    this.key = key;
    this.spm = spm;
    this.tracker = new ExposureTracker(key, 1);
  }
}

/** 03 §6.2。仅在可见面积过线时计时，离页、遮挡、移出可视区、身份变化都中断连续计时。 */
export class VisibleCards {
  private readonly clock: () => number;
  private readonly schedule: (ms: number, run: () => void) => number;
  private readonly cancel: (id: number) => void;
  private readonly send: (spm: string) => boolean;
  private readonly slots: Map<string, VisibleSlot> = new Map<string, VisibleSlot>();
  private readonly sent: Set<string> = new Set<string>();
  private shown: boolean = false;
  private blocked: boolean = false;

  constructor(clock: () => number, schedule: (ms: number, run: () => void) => number,
    cancel: (id: number) => void, send: (spm: string) => boolean) {
    this.clock = clock;
    this.schedule = schedule;
    this.cancel = cancel;
    this.send = send;
  }

  visibility(shown: boolean, blocked: boolean): void {
    if (this.shown === shown && this.blocked === blocked) {
      return;
    }
    if (!shown) {
      this.sent.clear();
    }
    this.shown = shown;
    this.blocked = blocked;
    this.slots.forEach((slot: VisibleSlot) => {
      this.stop(slot);
      this.begin(slot);
    });
  }

  area(key: string, spm: string, ratio: number): void {
    const slot = this.slots.get(key);
    if (!Number.isFinite(ratio) || ratio < ExposureTracker.MIN_RATIO || ratio > 1) {
      if (slot !== undefined) {
        this.stop(slot);
        this.slots.delete(key);
      }
      return;
    }
    if (slot !== undefined) {
      this.begin(slot);
      return;
    }
    const item = new VisibleSlot(key, spm);
    this.slots.set(key, item);
    this.begin(item);
  }

  /** 重渲染或历史回补只重算可见面积。同一次停留中，相同位置 / 卡片不重复发送。 */
  reset(newSession: boolean): void {
    this.slots.forEach((slot: VisibleSlot) => this.stop(slot));
    this.slots.clear();
    if (newSession) {
      this.sent.clear();
    }
  }

  private begin(slot: VisibleSlot): void {
    if (slot.timer >= 0 || !this.shown || this.blocked || this.sent.has(slot.key)) {
      return;
    }
    const generation: number = ++slot.generation;
    slot.started = this.clock();
    slot.tracker.onVisible(slot.started, 1, generation);
    slot.timer = this.schedule(ExposureTracker.MIN_MILLIS, (): void => this.elapsed(slot, generation));
  }

  private stop(slot: VisibleSlot): void {
    slot.generation++;
    if (slot.timer >= 0) {
      this.cancel(slot.timer);
      slot.timer = -1;
    }
  }

  private elapsed(slot: VisibleSlot, generation: number): void {
    if (generation !== slot.generation || this.slots.get(slot.key) !== slot || !this.shown || this.blocked) {
      return;
    }
    slot.timer = -1;
    const now = this.clock();
    if (now < slot.started) {
      this.begin(slot);
      return;
    }
    if (!slot.tracker.onVisible(now, 1, generation)) {
      const remaining = Math.max(1, ExposureTracker.MIN_MILLIS - (now - slot.started));
      slot.timer = this.schedule(remaining, (): void => this.elapsed(slot, generation));
      return;
    }
    try {
      if (this.send(slot.spm)) {
        this.sent.add(slot.key);
      }
    } catch (_) {
      // 不影响当前页面和业务操作。
    }
  }
}
