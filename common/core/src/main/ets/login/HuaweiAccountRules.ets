import { ApiOperation, ApiOperations } from 'generated';
import { QuickLoginCredential, QuickLoginCredentialKind, QuickLoginFallback, QuickLoginPrefetch } from './HuaweiQuickLoginPort';
import { OneTapLoginPort } from './OneTapLoginPort';
import { OAuthLoginService } from './OAuthLoginService';

/** Account Kit 仅作匿名号码预取与授权。B1-33 没有真实接口时不触发授权，不把授权码转交普通 OAuth。 */
export class HuaweiAccountRules {
  static reverifyLive(): boolean {
    const check = ApiOperations.byId('reverifyByOauth');
    const attempt = ApiOperations.byId(OAuthLoginService.CREATE_OPERATION);
    return check !== undefined && !check.planned && check.method === 'POST' && check.signed && check.idempotent
      && check.auth === 'login' && check.pathTemplate === '/v1/me/reverify/oauth'
      && attempt !== undefined && !attempt.planned && attempt.signed && attempt.method === 'POST';
  }

  static ordinaryLive(): boolean {
    const login = ApiOperations.byId('loginByHuawei');
    const attempt = ApiOperations.byId(OAuthLoginService.CREATE_OPERATION);
    return login !== undefined && !login.planned && login.pathTemplate === '/v1/auth/login/huawei'
      && login.auth === 'none' && login.method === 'POST' && login.signed
      && attempt !== undefined && !attempt.planned && attempt.signed && attempt.method === 'POST';
  }

  static live(): boolean {
    return HuaweiAccountRules.supports(ApiOperations.byId(OneTapLoginPort.OPERATION_ID),
      ApiOperations.byId(OAuthLoginService.CREATE_OPERATION));
  }

  static supports(login: ApiOperation | undefined, attempt: ApiOperation | undefined): boolean {
    return login !== undefined && attempt !== undefined && !login.planned && !attempt.planned
      && login.operationId === OneTapLoginPort.OPERATION_ID && login.pathTemplate === OneTapLoginPort.PATH
      && login.method === 'POST' && login.auth === 'none' && login.signed
      && attempt.operationId === OAuthLoginService.CREATE_OPERATION && attempt.method === 'POST' && attempt.signed;
  }

  /** 只允许匿名值作为界面状态。明文手机号或夹带其他内容都按不可用处理。 */
  static anonymous(expected: string, state: string | undefined, value: Object | undefined): QuickLoginPrefetch {
    if (!expected || state !== expected) {
      return QuickLoginPrefetch.failed(QuickLoginFallback.ERROR);
    }
    if (typeof value !== 'string' || !/^(?:\+?86[ -]?)?1\d{2}\*{4}\d{4}$/.test(value as string)) {
      return QuickLoginPrefetch.failed(QuickLoginFallback.NO_PHONE);
    }
    return QuickLoginPrefetch.phone(value as string);
  }

  static prefetchError(code: number): QuickLoginPrefetch {
    switch (code) {
      case 1001502001:
        return QuickLoginPrefetch.failed(QuickLoginFallback.NOT_LOGGED_IN);
      case 1001500001:
      case 1001502014:
        return QuickLoginPrefetch.failed(QuickLoginFallback.NO_PERMISSION);
      case 801:
      case 1001500003:
        return QuickLoginPrefetch.failed(QuickLoginFallback.UNSUPPORTED);
      default:
        return QuickLoginPrefetch.failed(QuickLoginFallback.ERROR);
    }
  }

  static credential(code: number, value: string | undefined): QuickLoginCredential {
    switch (code) {
      case 0:
        if (value !== undefined && value.trim().length > 0) {
          return QuickLoginCredential.code(value);
        }
        return QuickLoginCredential.of(QuickLoginCredentialKind.ERROR);
      case 1001502012:
        return QuickLoginCredential.of(QuickLoginCredentialKind.CANCELLED);
      case 1005300001:
        return QuickLoginCredential.of(QuickLoginCredentialKind.AGREEMENT_NOT_ACCEPTED);
      case 1001502005:
        return QuickLoginCredential.of(QuickLoginCredentialKind.NETWORK_ERROR);
      default:
        return QuickLoginCredential.of(QuickLoginCredentialKind.ERROR);
    }
  }
}
