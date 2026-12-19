# 商品收藏、分享与购物 App 判断

依据为当前工程编译时的 DevEco Studio SDK 6.1.1.125（API 24），兼容下限 API 20。以下路径从 SDK 的 default/ 起算。

| 调用 | 声明位置 | 使用范围 |
| --- | --- | --- |
| @kit.AbilityKit 的 bundleManager.canOpenLink(link) | openharmony/ets/api/@ohos.bundle.bundleManager.d.ts，API 12 | 只查询应用登记表已声明且随包写入 querySchemes 的链接。缺配置、链接非法、查询抛错时保持未知。结果只用于打开前判断，不能证明返利归属。 |
| @kit.ShareKit 的 systemShare.SharedRecord、SharedData、addRecord、ShareController.show | hms/ets/api/@hms.collaboration.systemShare.d.ts，API 11 | 用户确认后才把本地文件或文本交给系统分享面板。图片按预览顺序加入，按内容选择单项或多项。面板关闭不作分享成功依据。 |
| ShareController.on/off('shareCompleted') 与 on/off('dismiss') | hms/ets/api/@hms.collaboration.systemShare.d.ts，API 18 / 11 | 网页分享只在完成事件里确认交接。不读取或报告目标应用名，面板被关闭与 show() 兑现都不代表成功。 |
| uniformTypeDescriptor.UniformDataType.HYPERLINK | openharmony/ets/api/@ohos.data.uniformTypeDescriptor.d.ts | 经桥链接白名单准入的地址使用系统链接记录，附标题和说明。 |
| ArkUI SymbolGlyph | openharmony/ets/component/symbolglyph.d.ts，系统符号由 restool 解析 | 收藏态使用 sys.symbol.star 与 sys.symbol.star_fill，同时保留文字、读屏状态与点击操作。 |

复核时同时检查 Debug 与 Release 的资源编译结果、API 兼容警告，以及实机的查询权限、分享取消与目标应用接收结果。编译通过只覆盖声明和资源解析。

## 运营位图标

复用分享模块独立的 @kit.RemoteCommunicationKit RCP 取图逻辑，不携带业务凭据。仅在用户已同意、前台页面仍有效时处理图片。字节先限大小并核对下发的 SHA-256，再经 openharmony/ets/api/@ohos.util.d.ts 中 util.Base64Helper.encodeToStringSync(Uint8Array)（API 12）在内存编码交给 ArkUI Image。图标不可用时保留入口和内置图标。离开页面丢弃内容，不写相册或磁盘。
