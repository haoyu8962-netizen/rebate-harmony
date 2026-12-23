// Release（entry 模块 default target，product=default）的构建变体。
// 与 src/staging/ets/variant/BuildVariant.ets 同名同接口，由 hvigor 按 target 二选一编译；
// 本文件不得引用任何调试能力、非 prod 地址或 debug_only 路由（tools/ci/release-scan.sh 检查产物）。
import { common, Want } from '@kit.AbilityKit';
import {
  HuaweiQuickLoginPort, UnavailableHuaweiAdapter, UnavailableHuaweiQuickLogin,
  AppEnvironment, CouliPreferences, DeepLinkConfig, HarmonyClipboardAdapter, HomeContractPort, HttpStreamTransport, HttpTransport,
  JumpPorts,
  MeContractPort, NoPushTokenSource,
  PendingKeyBackend, PushTokenSource, RcpTransport, RouteTable, ShareImageFetcher, ThirdPartyAuthAdapter, UnavailableWebCodeAuthorizer,
  UnavailableWechatAdapter, UpdateChecker, WalletContractPort, WebCodeAuthorizer
} from 'core';
import { RouteSpec } from 'generated';
import { SystemNeutralPreset } from 'designsystem';

/** Release 本地发布闸关着的路由（FU-HM-DELETION-ENTRY-GATE；开门归 APP-13a-OPEN-harmony）。 */
const RELEASE_GATED_DELETE_ACCOUNT: string = 'DeleteAccount';

export class BuildVariant {
  static readonly CONFIG_NAME: string = 'Release';

  static defaultEnvironment(): AppEnvironment {
    return AppEnvironment.PROD;
  }

  static readonly IS_DEBUG_BUILD: boolean = false;

  /**
   * 深链入站配置：只认自有 scheme couli://r/…，与契约 apps.json 的 inbound 一致（tools/ci/stghosts/check_staging_hosts.py 核对）；
   * module.json 的系统声明由 entry/hvigorfile.ts 从同一份契约生成。https 链接域名等域名校验与真机核对（CAP-X-03）之后再加。
   */
  static deepLinkConfig(): DeepLinkConfig {
    return new DeepLinkConfig(['couli'], []);
  }

  /** 网络传输层：真实 RCP（没有本机假服务）。 */
  static networkTransport(): HttpTransport {
    return new RcpTransport();
  }

  /** 流式传输（APP-10b，ApiClient.stream）：与整包请求同一个 RCP 传输（同一会话）。 */
  static networkStreamTransport(transport: HttpTransport): HttpStreamTransport | null {
    return transport instanceof RcpTransport ? transport as RcpTransport : null;
  }

  /** HM-14b 前正式包没有华为授权能力，权限获批不代表客户端已接入。 */
  static huaweiAdapter(): ThirdPartyAuthAdapter {
    return new UnavailableHuaweiAdapter();
  }

  static huaweiQuickLogin(): HuaweiQuickLoginPort {
    return new UnavailableHuaweiQuickLogin();
  }

  static alternateQuickAction(port: HuaweiQuickLoginPort): (() => Promise<void>) | null {
    return null;
  }

  static huaweiQuickLoginCapable(): boolean {
    return false;
  }

  /**
   * 微信登录适配器（APP-05b）：Release 恒为不可用实现（不引入微信 SDK、没有 AppID / 通用链接，06 Q-C12 验证前不启用），
   * 登录页不显示微信按钮。
   */
  static wechatAdapter(): ThirdPartyAuthAdapter {
    return new UnavailableWechatAdapter();
  }

  /** 淘宝 web_code 授权（APP-06b）：回跳 scheme 未登记（apps.json inbound 为空，TODO(N-28)），Release 不可用。 */
  static webCodeAuthorizer(): WebCodeAuthorizer {
    return new UnavailableWebCodeAuthorizer();
  }

  /**
   * 外跳端口：Release 原样用系统实现（安装状态按真实检测，apps.json 未给查询项时一律 unknown）。Release 不含任何模拟安装状态 /
   * 模拟外跳结果的开关与分支（APP-06b 共性第 42 条；release-scan 查 DebugJumpPorts 与它的标记）。
   */
  static jumpPorts(system: JumpPorts): JumpPorts {
    return system;
  }

  /** 「将通过浏览器打开」的停留时长：缺省。 */
  static browserNoticeMillis(defaultMillis: number): number {
    return defaultMillis;
  }

  /** Release 的未决记录一律在 Asset（原样返回 SecurePendingKeyBackend）。 */
  static pendingKeyBackend(secure: PendingKeyBackend): PendingKeyBackend {
    return secure;
  }

  /** HM-05r 剪贴板适配器：Release 原样返回系统适配器（不包、不计数；staging 才计探测次数）。 */
  static clipboardAdapter(_context: common.Context, real: HarmonyClipboardAdapter): HarmonyClipboardAdapter {
    return real;
  }

  /**
   * Debug 假服务（实名提交 + 劳务协议，APP-09 G01、G02）：Release 恒为 null。实名提交走真实接口（AppWallet.deps 的 d.realname）；
   * 劳务协议的接口契约还没有，【同意并签署】置灰、显示草稿说明，不发任何请求。TODO(N-32)：契约补上后劳务改为真实接口。
   */
  static walletContract(): WalletContractPort | null {
    return null;
  }

  /**
   * 二次验证发码的槽位（LOCK-harmony 段 3，D10-1658 ①，同安卓 "bound"）：服务端按本人令牌发到账号绑定的手机，发码体不带号码；本机没有
   * 保存手机号、不编造。有账号时给不含数字的占位，只作 SmsResendClock 的键、不上送；没有账号为 null。
   */
  static stepUpPhone(account: string): string | null {
    return account.length > 0 ? 'bound' : null;
  }

  /** 可选调试替身。无替身时 AppMe 经本人会话访问真实设置接口。 */
  static meContract(): MeContractPort | null {
    return null;
  }

  /**
   * 推送令牌来源（APP-12 G17）：Release 恒为「无令牌」——不初始化任何推送 SDK、不上报、不报错；没有任何推送凭据（AppKey 等 TODO(N-33)）。
   */
  static pushTokenSource(): PushTokenSource {
    return new NoPushTokenSource();
  }

  /** 微信已装检测：Release 没有覆盖（按生成物登记的查询项判定；鸿蒙现为空，一律 unknown，rule-gaps H05）。 */
  static wechatInstalledOverride(): string | null {
    return null;
  }

  /** 客服链接的打开：Release 没有覆盖（经系统打开外部链接）。 */
  static csOpenOverride(): Promise<boolean> | null {
    return null;
  }

  /** Release 的通知引导条只按真实条件（G28）。 */
  static guideBarOverride(): boolean | null {
    return null;
  }

  /** 系统颜色中性角色：Release 恒用令牌，没有方案开关（FU-HM-THEME-BASE）。 */
  static themeNeutralPreset(): SystemNeutralPreset {
    return SystemNeutralPreset.TOKEN;
  }

  /** Release 没有截图用的子页直达参数。 */
  static settingsInitialSub(): string {
    return '';
  }

  /** Release 没有 debug_only 路由。 */
  static registerDebugOnlyTable(): void {
  }

  /**
   * 本构建的路由表（APP-13a G01）：Release 取 RouteTable，没有路由可用性覆盖开关；只有一道本地发布闸
   * （FU-HM-DELETION-ENTRY-GATE，D10-2913 ②、D10-2998 ①）：契约 routes.json 里 DeleteAccount 的 since.harmony 已是 1.0.0，
   * 闸把它换成 since=null 的副本（其余字段原样），让设置行、强更页链接、风控 / 申诉、10007 落点与守卫在 Release 保持关门。
   * 开门归 APP-13a-OPEN-harmony（删掉这道闸）；与安卓 AppRouting RELEASE_GATED_ROUTES、iOS DeleteAccountEntry.sinceIOS = nil 同口径。
   * Staging 变体不设这道闸（缺省按契约可用，couli_debug_route_unavailable 可关）。
   */
  static routeSpec(name: string): RouteSpec | undefined {
    const spec: RouteSpec | undefined = RouteTable.spec(name);
    if (spec === undefined || name !== RELEASE_GATED_DELETE_ACCOUNT) {
      return spec;
    }
    return new RouteSpec(spec.name, spec.kind, spec.auth, null, spec.entries, spec.h5Path, spec.debugOnly,
      spec.agentGuide, spec.agentGuideAccount, spec.params, spec.requiredParams, spec.additionalParams);
  }

  /**
   * Release 的版本检查器（F-X-01）：原样用 EntryAbility 组合的真实检查器（ApiUpdateChecker，经 ApiClient 请求
   * GET /v1/app-versions/check；只在已同意、环境就绪、非基本模式时发，失败按 unknown 不误拦）。没有调试假数据（release-scan 查标记）。
   */
  static updateChecker(context: common.Context, real: UpdateChecker): UpdateChecker {
    return real;
  }

  /** Release 的强更结论存储：couli_update（Debug / Staging 的调试假结果存在 couli_update_debug，这里不读）。 */
  static readonly UPDATE_NAMESPACE: string = CouliPreferences.UPDATE_NAMESPACE;

  /** Release 的可信容器没有任何额外 origin（本机一致性测试源只在 Debug 构建，APP-04）。 */
  static debugTrustedOrigins(): string[] {
    return [];
  }

  /** Release 的根布局按窗口宽度（没有调试用的窄屏宽度）。 */
  static layoutWidthOverride(): number | null {
    return null;
  }

  /** Release 不模拟视口（二次验证半屏按窗口实际高度布局）。 */
  static stepUpViewportOverride(): number {
    return 0;
  }

  /**
   * 首页的 getPage / listPageSectionItems（FU-X-HOME-PAGE-API）：Release 一律走真实端口（经 ApiClient 的 ApiClientHomeContractPort），
   * 没有本机假服务。
   */
  static homeContract(real: HomeContractPort): HomeContractPort {
    return real;
  }

  /** Release 的包内默认首页没有覆盖（Debug 用来模拟坏文件）。 */
  static homeDefaultOverride(): string | null {
    return null;
  }

  /** Release 的首页图片地址原样（Debug 截图可把测试图片地址换成包内样例图）。 */
  static homeImage(url: string): string {
    return url;
  }

  /** 分享页素材图的取图（APP-13s）：Release 原样用真实取图（RCP），没有假服务的测试图。 */
  static shareImageFetcher(_context: common.Context, real: ShareImageFetcher): ShareImageFetcher {
    return real;
  }

  /** Release 的首页时钟是真实时钟。 */
  static homeClock(): number {
    return Date.now();
  }

  /** Release 的首页按端门槛比较用真实 App 版本。 */
  static homeAppVersion(real: string): string {
    return real;
  }

  /** Release 没有调试专用页（debug_only 路由不在路由表里）。 */
  static ownsRoute(_name: string): boolean {
    return false;
  }

  /** Release 没有暂存的调试启动参数（Debug / Staging 在环境就绪时判定剪贴板、分享样例）。 */
  static environmentSettled(): void {
  }

  /** Release 不认任何调试启动参数。 */
  static applyLaunchOptions(context: common.ApplicationContext, want: Want): void {
  }

  /**
   * 换手机号入口（FU-HM-PHONECHANGE-B120B，D10-2203 ⑤）：Release 恒不可用——设置页手机号行（已绑定）显示为不可点、换号子页工厂不建，
   * 不认任何调试覆盖名单。B1-20b 部署 staging 后另开小单开门。
   */
  static phoneChangeAvailable(): boolean {
    return false;
  }
}

/** Release 首屏不叠加任何内容。 */
@Builder
export function VariantHomeOverlay(pathStack: NavPathStack) {
}

/** Release 没有调试路由；业务路由由 HM-02 的 Router 接管。 */
@Builder
export function VariantDestination(name: string, param: Object) {
}
