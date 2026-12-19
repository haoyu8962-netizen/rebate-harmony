import { ClientEvent, ClientEvents, Routes } from 'generated';

/**
 * 只消费可见时的路由名。未同意 / 设备未就绪 / 后台时不读取导航栈，也不缓存等待补记的操作。
 * 同一导航可能同时触发 Tab 和 didShow。按路由 + 栈深度去重，不读取参数、URL 或标题。
 */
export class ClientUsage {
  private readonly emit: (event: ClientEvent) => boolean;
  private source: (() => string[]) | null = null;
  private active: boolean = false;
  private consent: boolean = false;
  private registered: boolean = false;
  private launched: boolean = false;
  private visible: string = '';

  constructor(emit: (event: ClientEvent) => boolean) {
    this.emit = emit;
  }

  attach(source: () => string[]): void {
    this.source = source;
    this.shown();
  }

  detach(source: () => string[]): void {
    if (source === this.source) {
      this.source = null;
    }
  }

  foreground(active: boolean): void {
    this.active = active;
    this.shown();
  }

  privacy(consent: boolean): void {
    this.consent = consent;
    if (!consent) {
      this.registered = false;
      this.launched = false;
      this.visible = '';
    }
  }

  deviceReady(): void {
    this.registered = this.consent;
    this.shown();
  }

  shown(): void {
    const read = this.source;
    if (!this.consent || !this.registered || !this.active || read === null) {
      return;
    }
    try {
      const names: string[] = read();
      const page: string = names[names.length - 1] ?? '';
      const spec = Routes.spec(page);
      if (spec === undefined || spec.debugOnly) {
        this.visible = '';
        return;
      }
      if (!this.launched) {
        this.launched = this.emit(ClientEvents.appLaunch(page));
        if (!this.launched) {
          return;
        }
      }
      const key = page + ':' + names.length.toString();
      if (key !== this.visible && this.emit(ClientEvents.pageView(page))) {
        this.visible = key;
      }
    } catch (_) {
      // 已卸载的导航栈和埋点存储故障均不影响登录、转场或设备注册。
    }
  }
}
