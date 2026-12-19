// 百川鸿蒙 SDK 的桩（HM-17，D10-3742 Q4 / Q8）：entry 三个 target（default、staging、ohosTest）静态挂的源码目录，所有现有构建、
// 整轮与设备用例都编这一份。没有 SDK：adapter() 一律给不可用实现，setWindowStage 什么都不做，onNewWant 一律不认。
// 同名文件在 src/baichuan_sdk/ets/variant/BaichuanVariant.ets（真绑定，只在 tools/vendor/hm-baichuan-staging.sh 的带包构建里
// 由 entry/hvigorfile.ts 的 couliBaichuanSdkPlugin 换进 staging target）。两份的导出与签名保持一致。
import { common, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { BaichuanAdapter, BaichuanAuthResult, UnavailableBaichuan } from 'core';

export class BaichuanVariant {
  /** 本份是不是真绑定（桩恒为 false）。 */
  static linked(): boolean {
    return false;
  }

  /**
   * 百川适配层：桩没有 SDK，一律不可用（初始化失败、sdk 步骤报 INIT_FAILED、sdk_token 不可用）。参数与真绑定相同，桩不用：
   * 初始化失败照旧由 AppTrade.initializeUnionSdk 按 initialize() 的返回值同步上报，没有异步失败，也没有晚到令牌。
   */
  static adapter(_context: () => common.UIAbilityContext | null, _account: () => string | null, _onInitFailed: (code?: number) => void,
    _lateToken: (token: BaichuanAuthResult) => boolean): BaichuanAdapter {
    return new UnavailableBaichuan();
  }

  /** EntryAbility.onWindowStageCreate 交来的 windowStage：桩不需要。 */
  static setWindowStage(_windowStage: window.WindowStage): void {
  }

  /** EntryAbility.onNewWant 先问这里是不是 SDK 的回跳：桩一律不认，照现有顺序处理。 */
  static onNewWant(_want: Want): boolean {
    return false;
  }
}
