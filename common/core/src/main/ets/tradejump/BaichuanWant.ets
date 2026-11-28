/**
 * EntryAbility 收到的 want 要不要先交给百川 SDK（HM-17，plan §4.7 / §7.2；D10-3742 Q5）。纯函数，放在 core 以便本机单测；
 * entry 的 EntryAbility / BaichuanVariant 照它的结论接线（提交 4）：
 * - onNewWant（热启动）：uri 是百川授权回跳且 SDK 已就绪（真绑定、初始化成功）才交给 SDK，SDK 认了就不再走现有的
 *   applyLaunchOptions / handleWant / receiveShare；别的 want（couli-debug 深链、系统分享等）不交给 SDK；
 * - onCreate（冷启动）：一律不交给 SDK。授权回跳的冷启动 want 是授权途中进程被回收后的回跳，新进程里 SDK 没初始化、也没有
 *   那次授权的上下文；交现有路由，DeepLinkParser 不认这个 scheme，只打「deep link ignored」，不打 uri。
 * 回跳 scheme 的前缀（taobaooauth）由调用方传入，只写在 entry/src/baichuan_sdk 的真绑定里：core 会编进 Release，Release 制品
 * 里不出现这个串（plan §4.8 制品行「只禁 Release」的标记）。
 *
 * 先红骨架（HM-17 提交 2）：isAuthBack、forwardToSdk 恒为 false；实现在提交 3。
 */
export class BaichuanWant {
  /** uri 的 scheme 是不是以 schemePrefix 开头（不分大小写；只看 scheme，query 里出现不算）。 */
  static isAuthBack(_uri: string | undefined, _schemePrefix: string): boolean {
    return false;
  }

  /**
   * 这个 want 要不要先交给 SDK。schemePrefix：授权回跳 scheme 的前缀；coldStart：来自 onCreate；sdkReady：真绑定已初始化成功。
   */
  static forwardToSdk(_uri: string | undefined, _schemePrefix: string, _coldStart: boolean, _sdkReady: boolean): boolean {
    return false;
  }
}
