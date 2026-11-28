// 百川鸿蒙 SDK 的真绑定（HM-17，plan.md §4.5）：只在 tools/vendor/hm-baichuan-staging.sh 的带包构建里，由 entry/hvigorfile.ts 的
// couliBaichuanSdkPlugin 把 staging target 的 src/baichuan_stub 换成本目录时才编译；Release（product=default）永远不编本目录。
// 第 1 个提交（build：注入）只搭目录：这里暂时和桩一样返回不可用，不 import @ohos/alibc。真正的 Alibc 调用（init 里动态导入、
// setAuthorizeWindowStage、authorize、logout、onNewWant）在第 4 个提交（impl：entry）补上。导出与签名和桩保持一致。
import { Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { BaichuanAdapter, UnavailableBaichuan } from 'core';

export class BaichuanVariant {
  /** 本份是不是真绑定（本目录恒为 true，用来核对带包构建确实换进了本目录）。 */
  static linked(): boolean {
    return true;
  }

  /** 百川适配层：第 1 个提交暂时返回不可用实现。 */
  static adapter(): BaichuanAdapter {
    return new UnavailableBaichuan();
  }

  /** EntryAbility.onWindowStageCreate 交来的 windowStage：第 1 个提交暂不保存。 */
  static setWindowStage(_windowStage: window.WindowStage): void {
  }

  /** SDK 回跳：第 1 个提交一律不认。 */
  static onNewWant(_want: Want): boolean {
    return false;
  }
}
