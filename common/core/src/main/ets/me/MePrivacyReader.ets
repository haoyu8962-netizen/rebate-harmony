// BR-ID-13。合并由服务端完成。仅应用同一账号、本次请求之后没有再次操作的响应。
import { ApiOperation, ApiOperations } from 'generated';
import { ApiRequest } from '../network/ApiClient';
import { MeApiPort, MeLocalStore } from './MeSession';

export class MePrivacyReader {
  private readonly api: MeApiPort;
  private readonly store: MeLocalStore;
  private readonly current: () => string;
  private readonly operation: ApiOperation | undefined;
  private bound: string = '';
  private owner: (() => boolean) | null = null;

  constructor(api: MeApiPort, store: MeLocalStore, current: () => string,
    operation: ApiOperation | undefined = ApiOperations.byId('getPrivacySettings')) {
    this.operation = operation;
    this.api = api;
    this.store = store;
    this.current = current;
  }

  private bind(scope: string): void {
    const previous = this.owner;
    this.owner = null;
    this.bound = scope;
    if (previous !== null) {
      this.api.cancelOwned(previous);
    }
    this.store.useMember(scope);
  }

  /** 登录成功以登录响应里的合并结果为准。无需重复写 consent，也不携带用户资料。 */
  accepted(off: boolean): void {
    const scope = this.current();
    if (scope.length > 0) {
      this.bind(scope);
      this.store.applyMember(scope, this.store.preferenceVersion, !off);
    }
  }

  /** 恢复已登录会话和再次打开隐私页时读取。基本模式、受限会话、强更都不给 scope。 */
  async sync(refresh: boolean = false): Promise<void> {
    const scope = this.current();
    if (this.bound === scope && (!refresh || this.owner !== null)) {
      return;
    }
    this.bind(scope);
    if (scope.length === 0 || this.bound !== scope) {
      return;
    }
    // 接口已登记但尚未开通时仍要切换本机作用域，保留登录返回的偏好，不用 404 探测。
    const op = this.operation;
    if (op === undefined || op.planned || op.operationId !== 'getPrivacySettings' ||
      op.pathTemplate !== '/v1/me/privacy-settings' || op.method !== 'GET' || op.auth !== 'login' ||
      !op.sessionScopes.includes('full')) {
      return;
    }
    const revision = this.store.preferenceVersion;
    const owns: () => boolean = (): boolean => this.owner === owns && this.current() === scope
      && this.store.preferenceVersion === revision;
    this.owner = owns;
    try {
      const request = new ApiRequest(op.operationId);
      request.owner = owns;
      request.sendAllowed = owns;
      request.singleShot = true;
      request.autoRetry = false;
      const result = await this.api.request(request);
      if (!owns() || !result.ok) {
        return;
      }
      const off = result.data['personalization_off'];
      const time: Object | null | undefined = result.data['personalization_switched_at'];
      if (typeof off === 'boolean' && (time === null || (typeof time === 'string'
        && Number.isFinite(Date.parse(time as string))))) {
        this.store.applyMember(scope, revision, !(off as boolean));
      }
    } catch (error) {
      // 网络故障保留已有选择，下一次打开时重新读取。
    } finally {
      if (this.owner === owns) {
        this.owner = null;
      }
    }
  }
}
