// HM-08 个人设置。一个实例仅供一个设置子页使用，读到的通知开关不能跨账号、跨会话复用。
import { ApiRequest, ApiResult } from '../network/ApiClient';
import { LocalRejectReason } from '../network/NetworkPolicy';
import { MeApiPort, MeContractPort } from './MeSession';

class NotificationPreferences {
  readonly service: boolean;
  private readonly subscription: boolean;
  private readonly marketing: boolean;

  constructor(service: boolean, subscription: boolean, marketing: boolean) {
    this.service = service;
    this.subscription = subscription;
    this.marketing = marketing;
  }

  static decode(data: Record<string, Object>): NotificationPreferences | null {
    const service = data['service_push'];
    const subscription = data['subscription_push'];
    const marketing = data['marketing_push'];
    if (typeof service !== 'boolean' || typeof subscription !== 'boolean' || typeof marketing !== 'boolean') {
      return null;
    }
    return new NotificationPreferences(service, subscription, marketing);
  }

  withService(service: boolean): string {
    const fields: Record<string, boolean> = {};
    fields['service_push'] = service;
    fields['subscription_push'] = this.subscription;
    fields['marketing_push'] = this.marketing;
    return JSON.stringify(fields);
  }
}

export class MeSettingsRemote implements MeContractPort {
  private readonly api: MeApiPort;
  private readonly owner: () => boolean;
  private preferences: NotificationPreferences | null = null;
  private revision: number = 0;
  private saving: boolean = false;

  constructor(api: MeApiPort, owner: () => boolean) {
    this.api = api;
    this.owner = owner;
  }

  private async request(operation: string, body: string | null, sendAllowed: () => boolean): Promise<ApiResult> {
    try {
      if (!this.owner() || !sendAllowed()) {
        return ApiResult.rejected(LocalRejectReason.CANCELLED);
      }
      const request = new ApiRequest(operation, {}, '', body);
      request.owner = this.owner;
      request.sendAllowed = sendAllowed;
      const result = await this.api.request(request);
      return this.owner() ? result : ApiResult.rejected(LocalRejectReason.CANCELLED);
    } catch (e) {
      return ApiResult.rejected(LocalRejectReason.CANCELLED);
    }
  }

  updateNickname(nickname: string, sendAllowed: () => boolean): Promise<ApiResult> {
    const fields: Record<string, string> = {};
    fields['nickname'] = nickname.trim();
    if (fields['nickname'].length === 0) {
      return Promise.resolve(ApiResult.rejected(LocalRejectReason.BAD_REQUEST));
    }
    return this.request('updateMe', JSON.stringify(fields), sendAllowed);
  }

  async getNotificationSettings(sendAllowed: () => boolean): Promise<ApiResult> {
    if (this.saving) {
      return ApiResult.rejected(LocalRejectReason.CANCELLED);
    }
    const seq = ++this.revision;
    this.preferences = null;
    const result = await this.request('getNotificationSettings', null, sendAllowed);
    if (seq !== this.revision || !this.owner()) {
      return ApiResult.rejected(LocalRejectReason.CANCELLED);
    }
    if (!result.ok) {
      return result;
    }
    const prefs = NotificationPreferences.decode(result.data);
    if (prefs === null) {
      return ApiResult.rejected(LocalRejectReason.BAD_REQUEST);
    }
    this.preferences = prefs;
    // 旧页面只消费 service。单独构造页面对象，避免修改网络响应。
    const fields: Record<string, Object> = {};
    fields['service'] = prefs.service;
    return new ApiResult(result.outcome, result.code, result.msg, fields, result.traceId, result.httpStatus,
      result.failure, result.localRejectReason, result.effect, result.idempotencyKey);
  }

  async putNotificationSettings(service: boolean, sendAllowed: () => boolean): Promise<ApiResult> {
    const snapshot = this.preferences;
    if (!snapshot || this.saving || !this.owner()) {
      return ApiResult.rejected(LocalRejectReason.CANCELLED);
    }
    this.saving = true;
    ++this.revision;
    try {
      // PUT 是全量替换。仅改服务通知，另外两项沿用同一会话读回的值，不用默认值代替。
      const result = await this.request('updateNotificationSettings', snapshot.withService(service), sendAllowed);
      if (!result.ok) {
        return result;
      }
      const saved = NotificationPreferences.decode(result.data);
      if (!saved || saved.service !== service || !this.owner()) {
        return ApiResult.rejected(LocalRejectReason.BAD_REQUEST);
      }
      this.preferences = saved;
      return result;
    } finally {
      this.saving = false;
    }
  }
}
