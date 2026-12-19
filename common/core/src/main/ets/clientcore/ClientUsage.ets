import { ClientEvent, ClientEvents, RouteKind, Routes } from 'generated';

/** SPM 只允许页面名、模块名和可选位置。不能用原始输入、定位参数、链接或大串数字作标签。 */
export class UsageLocation {
  static spm(value: Object | undefined): string | null {
    if (typeof value !== 'string') {
      return null;
    }
    const slot: string = value as string;
    return /^[A-Za-z][A-Za-z0-9_-]{0,38}\.[A-Za-z][A-Za-z0-9_-]{0,60}(\.[0-9]{1,5})?$/.test(slot)
      && !/[0-9]{7}/.test(slot) && !/^www\./i.test(slot) ? slot : null;
  }

  static page(value: Object | undefined, fallback: string): string {
    if (typeof value === 'string') {
      const spec = Routes.spec(value as string);
      if (spec !== undefined && !spec.debugOnly && spec.kind === RouteKind.H5) {
        return value as string;
      }
    }
    return fallback;
  }
}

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

  /** 发送前再确认当前显示页，不从失效回调补记。 */
  private current(page: string): boolean {
    if (!this.consent || !this.registered || !this.active || this.source === null) {
      return false;
    }
    const names = this.source();
    return this.visible === page + ':' + names.length.toString() && names[names.length - 1] === page;
  }

  home(slot: string, click: boolean): boolean {
    try {
      const spm = UsageLocation.spm(slot);
      return spm !== null && spm.startsWith('home.') && this.current('Home')
        && this.emit(click ? ClientEvents.click('Home', spm) : ClientEvents.exposure('Home', spm));
    } catch (_) {
      return false;
    }
  }

  agent(slot: string, click: boolean): boolean {
    try {
      const spm = UsageLocation.spm(slot);
      return spm !== null && spm.startsWith('agent.') && this.current('AgentChat')
        && this.emit(click ? ClientEvents.click('AgentChat', spm) : ClientEvents.exposure('AgentChat', spm));
    } catch (_) {
      return false;
    }
  }

  search(): boolean {
    try {
      return this.current('Search') && this.emit(ClientEvents.search('Search', 'search.input.1'));
    } catch (_) {
      return false;
    }
  }

  converted(page: string): boolean {
    try {
      const spec = Routes.spec(page);
      return spec !== undefined && !spec.debugOnly && spec.kind === RouteKind.H5 && this.current(page)
        && this.emit(ClientEvents.convert(page));
    } catch (_) {
      return false;
    }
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
