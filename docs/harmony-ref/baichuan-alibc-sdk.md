# 百川鸿蒙 SDK（@ohos/alibc 1.0.1）使用的接口子集

2026-11-28，HM-17（TB-APP-AUTH-HM）提交 7。依据 D10-3742 Q11：本目录可以放第三方 SDK 接口页，**摘要自写、不抄原文**，出处注私有库存档路径。
本页只登记本 App 实际用到的接口，以真绑定 `entry/src/baichuan_sdk/ets/variant/BaichuanVariant.ets`（下称「真绑定」）为准；不复制 SDK 声明和官方文档。

- **SDK 包不进仓库**。存档位置（仓库外，只读）：`~/couli-private/baichuan-sdk/harmony/1.0.1/alibc-default-1.0.1.tgz`。tgz 里有集成态 HSP `alibc-default.hsp`
  和接口 HAR `alibc.har`；HAR 里只有 `.d.ets` 声明，代码都在 HSP 里。下文「HAR `<文件>`:N」指 `alibc.har` 解开后 `package/` 下的文件和行号。
  包的摘要见 `tools/vendor/baichuan-harmony-1.0.1.sha256`。
- **官方接入文档存档**：私有库 `rebate-private/docs-mirror/baichuan/prior-snapshots/121845.md`（下称 BC:121845，文档更新于 2024-08-23，存档取于 2026-10-02）。
- **版本**：HAR `oh-package.json5`:2-3 包名 `@ohos/alibc`、版本 1.0.1；:7 接口 HAR（`InterfaceHar`），:12 集成态 HSP，:11 要求标准化 OHMUrl，
  :19 最低兼容 API 12，:21 已混淆。模块声明 HAR `src/main/module.json`:1（单行）：模块名 `alibc`、shared，最低 API 12、目标 API 20。
  本仓库最低兼容 API 20（见 README「锁定版本」），高于 SDK 的下限；两个 product 都已开 `useNormalizedOHMUrl`。
- **对外导出**：HAR `Index.d.ets`:1-4 只导出 `Alibc` 类和几个本单不用的类型（打开链接的参数、授权浮层页）。授权、初始化的参数类型和错误码类
  **都不导出**，见第五节。

## 一、导入方式

- 只在真绑定一个文件里用，**动态导入**：`AlibcSdkPort` 的私有方法 `load()` 里 `await import('@ohos/alibc')`（真绑定:143）。
  模块顶层没有 `import` / `import type`，同意隐私之前 HSP 的模块代码不会执行（硬规则 5）。导入结果的 `Alibc.*` 包成闭包存在文件内的 `AlibcCalls`，
  本文件不写 SDK 的任何类型名。
- `load()` 由 `init` 调；`init` 只经 `AppTrade.initializeUnionSdk()` → `PrivacyGate.onConsented()` 的「联盟」步骤调到（`AppPrivacy.ets` 登记该步骤）。
  HM-LINT-4 对这个文件按完整路径单独放行 `Alibc`（`tools/ci/lint.py` 的 `SDK_INIT_FILE_ALLOW`），接线由 `tools/ci/hm17/test_hm17.py` 证明。
- 编译进哪里：真绑定只在 `tools/vendor/hm-baichuan-staging.sh` 的带包 staging 构建里编译。`entry/hvigorfile.ts` 的插件在
  「product=staging、`-p couliBaichuan=on`、SDK 目录摘要核对通过」三条都满足时，把 staging target 的 `src/baichuan_stub` 换成 `src/baichuan_sdk`；
  依赖 `"@ohos/alibc": "file:…tgz"` 只写进该脚本自己镜像里的 `entry/oh-package.json5`，仓库内任何 `oh-package*.json5` 都不出现它（D10-3742 Q3 / Q4）。
  Release（product=default）和整轮的 Debug / Staging 一律编桩 `src/baichuan_stub`（Q8）。
- 导入失败、`init` 抛错或 Promise 被拒：真绑定按本端码 -2 交回初始化失败；没有 UIAbilityContext 为 -1；`init` 的 Promise 给 `false` 不用码，
  经 `onResolved(false)` 交适配层判失败。
- **撤回同意之后不再碰 SDK**（本进程内）：适配层把 `wanted()` 随 `init` 交给真绑定，撤回后恒 false。导入期间撤回的不再调 `Alibc.init`；`init` 已经
  发出、撤回后才成功的不置就绪、不交 windowStage；之后 Ability 重建来的新 windowStage 也不交。已发出的 `init` 取消不了。接线由 test_hm17 的 W7 钉。

## 二、用到的接口（6 个）

签名按 HAR 声明改写成可读形式（SDK 形参名已混淆，这里换成有意义的名字）。

| 接口 | 签名（改写） | 本 App 的用法 | 出处 |
| --- | --- | --- | --- |
| `Alibc.init` | `static init(option: { context: UIAbilityContext; onSuccess?: () => void; onFailure?: (code: number, msg: string) => void }): Promise<boolean>` | 异步初始化。**必须是 UIAbilityContext**（AppTrade.start 存下的那一个），不是 ApplicationContext。Promise 给 `true` 或 `onSuccess` 谁先到就就绪；Promise 给 `false`、`onFailure`、15 秒都没结论判失败；超时之后才到的成功照样就绪；`onFailure` 之后只有 `onSuccess` 能翻回就绪，Promise `true` 不能；只有 Promise `true`、之后又来 `onFailure` 的退回未就绪（D10-3882、D10-3888、D10-3926、D10-3933） | HAR `src/main/ets/alibcnbtrade/Alibc.d.ets`:16；参数 HAR `src/main/ets/alibccommon/base/model/AlibcInitOption.d.ets`:2-6 |
| `Alibc.setAuthorizeWindowStage` | `static setAuthorizeWindowStage(windowStage: window.WindowStage): void` | 授权浮层画在这个 windowStage 的子窗口里，`authorize` 之前必须交过。`EntryAbility.onWindowStageCreate` 只存引用（`BaichuanVariant.setWindowStage`），**初始化成功后**才交给 SDK；之后 Ability 重建来了新的 windowStage，SDK 已初始化就马上再交；撤回同意之后都不交。抛错时记「窗口没就绪」，适配层不走 SDK 授权 | Alibc.d.ets:50（要求先调的说明 :46-49）；BC:121845:248-257 |
| `Alibc.authorize` | `static authorize(option: { appName: string; appLogoSrc: Resource; appKey: string; onSuccess?: (p: { accessToken: string; expireTime: string }) => void; onFailure?: (code: string, msg: string) => void }): void` | appName 用常量「凑狸」（D10-3742 Q10），图标 `$r('app.media.startIcon')`（PNG，分层图标是 json，SDK 未必画得了），每次授权时现取。appKey 由调用方传入（服务端下发的 `sdk_app_key`），**不用** `Alibc.getAppKey()`。onSuccess 的形参不标类型，靠上下文推断 | Alibc.d.ets:55；参数 HAR `src/main/ets/alibccommon/base/model/AlibcAuthOption.d.ets`:1-11 |
| `Alibc.logout` | `static logout(option: { onComplete?: () => void }): void` | 清 SDK 里的淘宝登录态。账号标记只放内存（Q13）：冷启动后第一次授权、账号变了都先 logout；会话结束、撤回同意时，本进程调起过授权（调过 `authorize`）才 logout 一次，没调起过、或只做过换人先 logout 的不调（D10-3927，同安卓；那种情况磁盘上以前进程留下的百川登录态不清，下一次授权会先 logout）；撤回之后再来的会话结束不再调。换人先 logout 最多等 10 秒（`BAICHUAN_LOGOUT_TIMEOUT_MILLIS`，与安卓 D10-3815 同值），超时不拉起浮层、也不排除 sdk_token，诊断日志记 `logout_ms=timeout`，回来的记 `logout_ms=<毫秒>`。SDK 没初始化过时真绑定不调它，直接抛错交适配层按「没能确认清掉」处理 | Alibc.d.ets:44；参数 HAR `src/main/ets/alibccommon/base/model/AlibcLoginOption.d.ets`:12-14 |
| `Alibc.onNewWant` | `static onNewWant(want: Want): boolean` | 只在 `EntryAbility.onNewWant`（热启动）第一行经 `BaichuanVariant.onNewWant` 调：core 的 `BaichuanWant.forwardToSdk` 判定 uri 的 scheme 以 `taobaooauth` 开头、且 SDK 已就绪时才交；返回 true 就不再走现有的启动参数、深链和分享。冷启动 `onCreate` 的回跳不交 SDK（Q5、D10-3762 (5)）。抛错按 false | Alibc.d.ets:22；BC:121845:199-203 |
| （初始化码、授权码） | 见第三节 | 码映射在 core 的 `SdkBaichuanAdapter` | — |

列出但**本单不用**：`Alibc.login`（:39）、`Alibc.openByUrl`（:34）、`Alibc.setChannel`（:29）、`Alibc.getAppKey`（:60，读的是安全图片里的百川 AppKey）。

## 三、错误码（含义自写）

初始化失败码（`onFailure` 的 `code: number`），HAR `AlibcInitOption.d.ets`:7-12，含义据 BC:121845:301-308：

| 码 | 含义 |
| --- | --- |
| 1000 | 安全组件初始化失败（安全图片缺失或不匹配时预期是这一类，待真机确认） |
| 2000 | 网关（MTOP）初始化失败 |
| 3000 | 埋点（UT）初始化失败 |
| 4000 | 登录组件初始化失败 |
| -1 / -2 | 本端码，不是 SDK 的：没有 UIAbilityContext / 动态导入或 init 调用失败 |

初始化失败（Promise 给 `false`、`onFailure`、15 秒没结论）时 sdk_token 方式不可用、走兜底；`sdk_init_failed` 按下面两种情况报（BR-ATTR-27）：

- 同意隐私后的那次初始化失败：经适配层 `onInitFailed` 报 phase=startup，同一进程只报一次（同一次初始化的失败只认一次，超时之后才到的失败不再报）；
- 下一次 sdk 步骤前的那 1 次重试失败：不经 `onInitFailed`，由外跳执行器按 `retryInitIfFailed()` 的返回值报 phase=purchase。
- 超时（15 秒，`BAICHUAN_INIT_TIMEOUT_MILLIS`）：诊断日志打 `init timeout init_ms=15000: failed`，照上面两种情况报。
- 失败之后才到的成功照样置就绪，打 `init late success after failure: ready`；已报过的失败不撤回（D10-3888）。`onFailure` 之后只认 `onSuccess`，
  Promise `true` 不认，打 `init promise true after failure: ignored`（D10-3933）。
- Promise 先给 `true`、之后又来 `onFailure`：退回未就绪，打 `init failure after promise true: not ready`，没报过的照报一次，照现有的那 1 次重试；
  `onSuccess` 到过之后的失败不推翻（D10-3926）。已开着的授权浮层不收：成功照收，失败码按 NOT_LAUNCHED（D10-3933）。

授权失败码（`onFailure` 的 `code: string`），HAR `src/main/ets/alibctradebiz/auth/AlibcAuth.d.ets`:3-9，含义据 BC:121845:333-343：

| 码 | 含义 | 本 App 的结局 |
| --- | --- | --- |
| `AUTH_NOT_INIT` | 授权前没交 windowStage（真绑定在 SDK 未初始化就被要求授权时也交回同名码） | FAILED |
| `AUTH_UI_ERROR` | 系统没能建出浮层子窗口 | FAILED |
| `AUTH_NETWORK_ERROR` | 授权接口请求失败，官方提示先查 appKey | FAILED |
| `AUTH_USER_CANCEL` | 用户取消 | **CANCELLED**（D10-3742 Q1：以它为准；超时只作兜底，只在授权期间进过后台时计时，缺省 8 秒） |
| `AUTH_FREQUENCY_LIMIT` | 两次授权间隔不到 1 秒 | FAILED（适配层按 1100 毫秒保证间隔，正常走不到） |

成功回调的 `expireTime` 是字符串：令牌非空、`expireTime` 是正整数秒的十进制串才算拿到令牌，否则按 FAILED。码比的是字符串字面量（类型不导出）。

没调到 `authorize` 就结束的不是 SDK 的码，由适配层给结局：空 key、没就绪、没有 windowStage、游客、单飞被拒、换人先 logout 抛错或超时、等待期间
换了账号或 SDK 不可用、会话结束或撤回同意 → NOT_LAUNCHED（按授权失败、不排除 sdk_token）；换人先 logout 或等间隔期间应用进过后台、拉起时在
后台，或拉起那一刻发起页的外跳许可已作废（应用没进后台、只是发起页被盖住也算，再露出来不恢复）→ NOT_PERMITTED（许可作废：第一轮按钮回到可点，
30104 恢复中回前台查询授权状态；不算失败也不算取消，D10-3946、D10-3952）。许可由流程层把各页的 canJump 原样交给适配层（`authorize` 的第三参
`permitted`），只在调 `authorize` 之前那一刻核；调起之后许可作废的不影响这次，进后台再回来、静默 8 秒判 CANCELLED 的口径不变。

## 四、要求的声明、权限、安全图片

- **module.json5 声明**（BC:121845:100-124）：EntryAbility 的 skills 要有授权回跳 scheme `taobaooauth<appKey>`；模块级 querySchemes 要有 `tbopen`、
  `tbaccount34692017`。**现在两项都是空的**：生成器归契约线，与鸿蒙 AppKey 同单登（D10-3742 Q6 / Q7）；appKey 默认用凑狸鸿蒙百川应用自己的。
  带包产物的声明由 `tools/ci/hm17/check_module_surface.py`（M1-M5）核：不带 `--sdk` 时不得出现这些声明，带 `--sdk` 时依赖里恰好一项 `alibc`。
- **权限**：SDK 的模块声明自带 `ohos.permission.INTERNET`、`GET_NETWORK_INFO`、`GET_WIFI_INFO`（HAR `src/main/module.json`:1 的 requestPermissions），
  装进来就整个应用都有，不能像安卓那样移除。本仓库 `entry/src/main/module.json5` 只声明 INTERNET、GET_NETWORK_INFO（BR-ID-11 网络恢复补注册）、VIBRATE；两项网络 / WiFi 权限登
  `specs/system-permissions` 走 FU-HM-BAICHUAN-PERMISSIONS-SPEC（Q12）。OAID 权限不加。
- **安全图片**：官方要求放在资源 `media` 下、固定文件名（BC:121845:64、:92）。**不进仓库**，构建时注入：放在 SDK 目录（环境变量
  `COULI_BAICHUAN_HM_DIR`）的 `resources/base/media/` 下；插件只在它存在、且其摘要在同目录仓库外清单 `MANIFEST.sha256` 里核对通过时，把
  `<SDK 目录>/resources` 追加到 staging target 资源目录的**最后**（我们自己的同名资源优先）。摘要不进公开仓库（Q10）。没放图片时仍可带包构建，
  SDK 初始化预期失败，正好验失败路径。
- **build-profile**：BC:121845:96 的配置在存档里是图片、没存下来；推断就是 `useNormalizedOHMUrl`，本仓库已开。

## 五、限制与约定

1. **只能在 Stage 模型、API 12 起用，要用标准化 OHMUrl**（BC:121845:84-88）。
2. **`setAuthorizeWindowStage` 必须在 `authorize` 之前**；真绑定在初始化成功时交，`windowReady()` 为 false 时适配层不走 SDK 授权。
3. **两次 `authorize` 间隔要大于 1 秒**，否则回 `AUTH_FREQUENCY_LIMIT`；`SdkBaichuanAdapter` 按 1100 毫秒留余量，不足就等满，最多等 1100 毫秒
   （`BAICHUAN_AUTHORIZE_INTERVAL_MILLIS`，D10-3882；时钟是墙钟，单调时钟见 FU-HM-AUTH-MONOTONIC-CLOCK）。
4. **不导出的类型只能写对象字面量**：授权参数、成功参数、初始化参数、登出参数、`AlibcInitCode`、`AlibcAuthCallbackCode` 都不在 `Index.d.ets` 里。
   参数靠调用处上下文定类型，回调形参不标类型；错误码按字面量比。不改成 `ESObject`（等于 any，碰硬规则 3），也不改成静态 import。
5. **诊断日志**：hilog 标签 `TBAPPAUTH`，只打码值、长度和格式（`token_len`、`msg_len`、`expire=digits:N / other:N`），**不打令牌，也不打 msg 原文**。
   `tools/ci/hm17/test_hm17.py` 的 s05 钉住（hilog 与 console 的实参都看，含模板串的 `${…}`）。官方示例把令牌和 msg 打进 public 日志，不照抄。
6. **调用点只在真绑定**：产品源码集里 `entry/src/baichuan_sdk/` 以外不得出现 `@ohos/alibc` 或 `Alibc.`（含空白、可选链、跨行写法，test_hm17 s01）。
   HM-LINT-4 的正则不认 `Alibc?.init(` 这类可选链，靠 s01 和真绑定内的接线测试兜底（FU-HM-LINT-OPTIONAL-CHAIN，D10-3865）；不要用可选链调 SDK。
7. **Release 不含 SDK**：release-scan 对 Release 制品「只禁 Release」地拦 `@ohos/alibc`、`taobaooauth`、`tbaccount34692017`、`TBAPPAUTH`、`AlibcSdkPort`、
   真绑定源码路径 `entry/src/baichuan_sdk/`
   和 module.json 依赖里的 alibc。回跳前缀 `taobaooauth` 只写在真绑定，core 由调用方传入（D10-3762 (4)）。
8. **只有 arm64 原生库全套**，x86_64 只有两个基础库：x86 模拟器跑不起 SDK，带包的运行验证只在真机做（Q9、D10-3756）。
9. **混淆**：SDK 自己已混淆、没带给宿主的保留规则；本仓库 Release 现在不开混淆。以后开混淆时，要给授权浮层的命名路由和传给 SDK 的对象字段加保留规则。
10. **logout 在 SDK 未初始化时的行为没写**：真绑定不调，交适配层兜底。没登录淘宝时 logout 会不会回 `onComplete` 也没写，适配层按 10 秒上限兜底，真机实验 (f) 核。

## 六、本单新增依赖的系统接口

权威声明：本机 DevEco 6.1.1 自带 SDK 6.1.1.125，路径前缀 `/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/ets/`。

| 接口 | @since | 声明位置 | 本单用法 | 仓库先例 |
| --- | --- | --- | --- | --- |
| `window.WindowStage` | 9（末段 11） | `api/@ohos.window.d.ts`:9234 | **只存引用、原样交给 SDK**，百川代码里不调它的任何方法（`BaichuanVariant.setWindowStage`，真绑定:254；桩里是空操作） | `EntryAbility.onWindowStageCreate`（`entryability/EntryAbility.ets`:187） |
| `Want.uri` | 9（末段 11） | `api/@ohos.app.ability.Want.d.ts`:137 | 读 `want.uri` 交 core `BaichuanWant.forwardToSdk` 判是不是授权回跳（真绑定:267）；整个 want 原样交 `Alibc.onNewWant` | `routing/AppRouting.ets`:222（深链只取 uri） |
| `common.UIAbilityContext` | 9（末段 11） | `api/application/UIAbilityContext.d.ts`:66 | 作为 `Alibc.init` 的 context 原样传入 | `clientcore/AppClientCore.ets`:74 等 |
| 动态导入 `import('<字面量>')` | 语言特性，无 @since | 见下 | 真绑定:143 `await import('@ohos/alibc')` | `entry/src/ohosTest/ets/testrunner/OpenHarmonyTestRunner.ets`:11（测试源码集） |

动态导入的支持情况（查的是自带 SDK 的构建工具，不是 API 声明；集成态 HSP 能不能这样导入，仍要锁内带包构建和真机确认）：

- ArkTS 检查器 `build-tools/ets-loader/node_modules/typescript/lib/typescript.js`（ohos-typescript 4.9.5-r4）:164033-164047 的 `handleImportCall`
  对 `import(...)` 只拦「带 `assert` 的第二参数」（规则 arkts-no-import-assertions，:159608），单个字符串字面量的动态导入不报。
- 编译器 `build-tools/ets-loader/lib/fast_build/ark_compiler/module/module_source_file.js`（压缩成单行，第 1 行）：约第 2626 字符处把
  `ImportExpression` 列为要处理的节点，约第 17174 字符处对字面量模块名按静态 import 同样的方式换成 OHM URL；
  `common/process_ark_config.js`（单行）约第 2645 字符处把 HSP 名到 OHM URL 的映射（`hspNameOhmMap`）交给编译器。推断：字面量动态导入 HSP 时，
  模块名解析和静态 import 走同一条路。
- 本仓库 `tools/ci/lint.py` 要求 `import()` 的模块名能静态确定（变量名报退出码 4，R3-03 / RC-02 夹具）；`'@ohos/alibc'` 必须保持字面量。

计划里「账号标记用 preferences」没有落地：D10-3742 Q13 定标记只放内存，本单不新增 preferences 用法。

## 2026-12-19 补充 · 打开后台已转好的商品或店铺推广链接

HM-17 上述授权流程保持不变。只在装有真实 SDK 的独立预发布构建里使用此接口。参照同一归档 `src/main/ets/alibcnbtrade/Alibc.d.ets` 的 openByUrl 和 `model/AlibcOpenByUrlOption.d.ets`。

- 入口接收服务端 JumpStep.sdk。限定 provider=baichuan、open_by=url、合法推广域名的 HTTPS。商品、店铺分别按服务端链接模块的主机白名单核对，原文不重写。拒绝混合 url 与商品编号、渠道参数的指令。不根据 value、粘贴板、分享原文或外部链接启动 SDK。
- Alibc.openByUrl 是同步返回 void、通过回调给出结果的接口。设置 url，needBaichuanLinkConvert 为 false，不传 taokeParams。只接受第一个回调，成功表示请求已受理。失败只记数字错误码，不读取描述。无回调按 unknown 停止后续跳转。注销、切换账号或撤回同意作废旧回调。
- 对照 `model/AlibcTaokeParams.d.ets`，当前包没有约定传入 relationId 的字段，也没有公开 openByCode 方法。只保留原始指令用于此次选择，不把 item_id 拼成网址，不用 unionId、extParams 等字段替代渠道关系。等待 SDK 能力或服务端下发合规推广链接；只有服务端明确提供的后续步骤可以尝试。
- 主应用与测试应用包名不同。编译成功不等于授权、外跳、订单或返利核验通过。
