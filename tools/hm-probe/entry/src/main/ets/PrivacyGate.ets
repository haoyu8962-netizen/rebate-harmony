import { common } from '@kit.AbilityKit';

/** 默认探测包不带商业 SDK。带包构建只在临时镜像用核过摘要的 SDK 与对应实现。 */
export class PrivacyGate {
  static readonly linked: boolean = false;

  static async onConsented(_context: common.UIAbilityContext, _url: string, _active: () => boolean): Promise<string> {
    return 'unavailable';
  }
}
