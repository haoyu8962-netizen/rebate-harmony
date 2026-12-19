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

## 网页链接缩略图

2026-12-20 以本机 DevEco SDK 6.1.1 API 24 复核，以下接口均满足最低 API 20。

- [系统分享](https://developer.huawei.com/consumer/cn/doc/harmonyOS-references/share-system-share/) 的 `systemShare.SharedRecord.thumbnail` 可接收可选的 `Uint8Array`，见 HMS `@hms.collaboration.systemShare.d.ts` 第 125–132 行，自 API 11 起提供。
- [解码](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-references/arkts-apis-image-imagesource/)及[裁剪](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-references/arkts-apis-image-pixelmap/)使用 `@kit.ImageKit`。见 OpenHarmony `@ohos.multimedia.image.d.ts` 第 2684、3579、3618、5597、6455、11326、11379 行。设置 `editable` 与 `desiredSize`，以解码后的宽高为准，在内存中居中裁去长边多余部分，核对成品尺寸。
- [图片编码](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/arkts-apis-image-imagepacker/)见同一声明第 3177–3271、5021、12546、12697 行。`createImagePacker()` 创建的编码器自 API 13 支持 `packToData(pixelMap, options)`，以 JPEG 重新编码，`needsPackProperties` 设为 false。按顺序释放编码器、位图与源。
- 仅在已允许的 `share.open` 链接提供合法公开 HTTPS 缩略图时请求。沿用公开图片的大小、格式、像素数与重定向限制。按分享卡片目标限制成品为 32 KiB 以内的方形 JPEG。超时或失败时保留原链接，用户退出或页面失效时停止分享。无相册读写、磁盘缩略图、外部凭据或第三方 SDK。
