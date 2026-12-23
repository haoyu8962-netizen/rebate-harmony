import { bundleManager, common, OpenLinkOptions, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { InstalledState, JumpPorts, JumpTypes } from 'core';
import { AppQueries } from 'generated';
import { AppClipboard } from '../clipboard/AppClipboard';

const DOMAIN: number = 0x0000;
const TAG: string = 'CouliTrade';

/**
 * 外跳的鸿蒙系统能力（APP-06b；03 §4.5、BR-ATTR-27）。只在用户点击触发的购买 / 授权流程里由 TradeJumpExecutor 调用。
 * - 安装检测（FU-HM-PDD-INSTALLED）：只查生成物 AppQueries.HARMONY_SCHEMES（apps.json 里 status 为 verified 的鸿蒙 query_schemes，
 *   gen.py 同时写进 entry module.json5 的 querySchemes），用 bundleManager.canOpenLink 判断；没有查询项（现锁定快照三家都是
 *   candidate）或检测抛异常一律 unknown（不能当 false，共性第 13 条），规则见 InstalledState.detect；
 * - scheme：openLink（DeepLinking，不经浏览器）；universal_link：openLink(appLinkingOnly=true)，只拉起已声明该链接的 App，
 *   没装就失败、不落到浏览器（只拉起目标 App）；
 * - h5：交系统浏览器（want action viewData + entity.system.browsable），不进本 App 的两类容器（03 §4.5、AuthJumpStep）。
 *   API 20 不能保证一定由系统浏览器打开（已注册 App Linking 的应用会被优先拉起，见 features/web ExternalWebView 注释），记 rule-gaps H05；
 * - copy_tpwd：系统剪贴板（纯文本）。
 * value 原样交出，不改不补参数（BR-ATTR-05）；日志不打 value（02 §12.6）。
 */
export class HarmonyJumpPorts implements JumpPorts {
  private context: common.UIAbilityContext | null = null;

  attach(context: common.UIAbilityContext): void {
    this.context = context;
  }

  /**
   * Release 制品里没有任何模拟安装状态 / 模拟外跳结果的开关或分支（APP-06b 共性第 42 条）：本机假服务的安装状态覆盖由 staging 的
   * DebugJumpPorts 包住本类实现（BuildVariant.jumpPorts），Release 的 BuildVariant.jumpPorts 原样返回本类。
   */
  installed(platform: string): string {
    return InstalledState.detect(AppQueries.HARMONY_SCHEMES, platform,
      (link: string): boolean => bundleManager.canOpenLink(link));
  }

  async launchApp(type: string, value: string): Promise<boolean> {
    const context: common.UIAbilityContext | null = this.context;
    if (context === null) {
      return false;
    }
    const options: OpenLinkOptions = { appLinkingOnly: type === JumpTypes.UNIVERSAL_LINK };
    try {
      await context.openLink(value, options);
      return true;
    } catch (e) {
      hilog.info(DOMAIN, TAG, 'launch %{public}s failed', type);
      return false;
    }
  }

  async openBrowser(url: string): Promise<boolean> {
    const context: common.UIAbilityContext | null = this.context;
    if (context === null || !/^https?:\/\//i.test(url)) {
      return false;
    }
    const want: Want = {
      action: 'ohos.want.action.viewData',
      entities: ['entity.system.browsable'],
      uri: url
    };
    try {
      await context.startAbility(want);
      return true;
    } catch (e) {
      hilog.info(DOMAIN, TAG, '%{public}s', 'open browser failed');
      return false;
    }
  }

  /** 复制口令 copy_tpwd（APP-07）：经 App 唯一的写剪贴板入口，写入前先记 hash，识别时排除。 */
  copy(text: string): Promise<boolean> {
    return AppClipboard.shared.write(text);
  }
}
