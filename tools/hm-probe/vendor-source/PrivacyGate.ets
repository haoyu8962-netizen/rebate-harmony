import { common } from '@kit.AbilityKit';
import { ProbeRules } from './ProbeRules';

/** 只消费同意后由测试人员确认的、经过服务端处理的推广链接。不把 relation_id 猜成其他 SDK 字段。 */
export class PrivacyGate {
  static readonly linked: boolean = true;
  private static initialized: boolean = false;
  private static pending: Promise<boolean> | null = null;

  static async onConsented(context: common.UIAbilityContext, url: string, active: () => boolean): Promise<string> {
    if (!active() || !ProbeRules.accepts('taobao', 'sdk', url)) {
      return 'failed';
    }
    try {
      const sdk = await import('@ohos/alibc');
      if (!active()) {
        return 'failed';
      }
      if (!PrivacyGate.initialized && PrivacyGate.pending === null) {
        PrivacyGate.pending = new Promise<boolean>((resolve: (ready: boolean) => void): void => {
          const timer = setTimeout((): void => resolve(false), 10000);
          const finish = (ok: boolean): void => {
            clearTimeout(timer);
            resolve(ok);
          };
          sdk.Alibc.init({
            context: context,
            onSuccess: (): void => finish(true),
            onFailure: (_code: number, _reason: string): void => finish(false)
          }).then((started: boolean): void => {
            if (!started) {
              finish(false);
            }
          }).catch((): void => finish(false));
        });
      }
      if (PrivacyGate.pending !== null) {
        PrivacyGate.initialized = await PrivacyGate.pending;
        PrivacyGate.pending = null;
      }
      if (!PrivacyGate.initialized || !active()) {
        return 'failed';
      }
      return await new Promise<string>((resolve: (result: string) => void): void => {
        const timer = setTimeout((): void => resolve('unknown'), 10000);
        const finish = (value: string): void => {
          clearTimeout(timer);
          resolve(value);
        };
        sdk.Alibc.openByUrl({
          url: url,
          needBaichuanLinkConvert: false,
          onSuccess: (_code: number, _msg: string): void => finish('requested'),
          onFailure: (_code: number, _msg: string): void => finish('failed')
        });
      });
    } catch (error) {
      return 'failed';
    }
  }
}
