import { RouteKind, RouteSpec } from 'generated';
import { RouteAvailability, RouteTable } from '../router/RoutePolicy';
import { RouteParamValidator } from '../router/RouteParamValidator';
import { RouteDestination } from '../router/Router';
import { BridgeJson, BridgeSchema } from './BridgeSchema';
import { TrustedNavAction, TrustedNavPolicy } from './TrustedNavPolicy';

/** 已经由 Router 处理登录、手机号、入口与只读限制的业务页。没有可加载的地址时绝不回落到外部浏览器。 */
export class H5Route {
  readonly url: string;
  readonly maintenance: boolean;
  readonly release: string;

  private constructor(url: string = '', maintenance: boolean = false, release: string = '') {
    this.url = url;
    this.maintenance = maintenance;
    this.release = release;
  }

  stillTrusted(trusted: string[]): boolean {
    return this.url.length > 0 && TrustedNavPolicy.initial(this.url, trusted).action === TrustedNavAction.LOAD;
  }

  static matches(name: string): boolean {
    return RouteTable.spec(name)?.kind === RouteKind.H5;
  }

  private static read(text: string | null): Object | null {
    try {
      return text === null ? null : JSON.parse(text) as Object;
    } catch (_) {
      return null;
    }
  }

  private static disabled(name: string, path: string, features: string | null): boolean {
    const data: BridgeJson | null = BridgeSchema.objectOf(H5Route.read(features));
    const flags: BridgeJson | null = data === null ? null : BridgeSchema.objectOf(data['flags']);
    if (flags === null) {
      return false;
    }
    const page: string = path.substring(1);
    return flags['h5.enabled'] === false || flags['h5.route.' + name + '.enabled'] === false ||
      flags['h5.route.' + page + '.enabled'] === false || flags['h5.route.' + page.replace(/-/g, '_') + '.enabled'] === false;
  }

  /** 入口的版本由服务端选择。h5_base_url 已含部署前缀，SPA 路径直接取契约，不把版本号猜成路径。 */
  static resolve(name: string, dest: RouteDestination | null, appVersion: string,
    read: (key: string) => string | null, trusted: string[]): H5Route {
    const spec: RouteSpec | undefined = RouteTable.spec(name);
    if (dest === null || dest.route !== name || spec === undefined || spec.kind !== RouteKind.H5 ||
      !RouteAvailability.available(spec, appVersion) || spec.h5Path === null ||
      !/^\/[a-zA-Z0-9_-]+(\/[a-zA-Z0-9_-]+)*$/.test(spec.h5Path) || !RouteParamValidator.isValid(dest.params, spec)) {
      return new H5Route();
    }
    if (H5Route.disabled(name, spec.h5Path, read('features'))) {
      return new H5Route('', true);
    }
    const base: Object | null = H5Route.read(read('h5_base_url'));
    const info: BridgeJson | null = BridgeSchema.objectOf(H5Route.read(read('h5_release')));
    const version: Object | null | undefined = info === null ? null : info['version'];
    if (typeof base !== 'string' || !/^https:\/\/[A-Za-z0-9.-]+(:[0-9]{1,5})?(\/[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)*)*\/?$/.test(base) ||
      typeof version !== 'string' || version.trim().length === 0) {
      return new H5Route();
    }
    const query: string[] = [];
    try {
      for (const key of Object.keys(dest.params)) {
        const value: Object = dest.params[key];
        if (spec.param(key) === undefined || (typeof value !== 'string' && typeof value !== 'number') ||
          (typeof value === 'number' && !Number.isSafeInteger(value))) {
          return new H5Route();
        }
        query.push(encodeURIComponent(key) + '=' + encodeURIComponent(String(value)));
      }
    } catch (_) {
      return new H5Route();
    }
    const url: string = base.replace(/\/$/, '') + spec.h5Path + (query.length > 0 ? '?' + query.join('&') : '');
    return TrustedNavPolicy.initial(url, trusted).action === TrustedNavAction.LOAD ?
      new H5Route(url, false, version) : new H5Route();
  }
}
