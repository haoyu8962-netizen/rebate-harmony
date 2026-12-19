# 商品收藏、分享与购物 App 判断

依据为当前工程编译时的 DevEco Studio SDK 6.1.1.125（API 24），兼容下限 API 20。以下路径从 SDK 的 default/ 起算。

| 调用 | 声明位置 | 使用范围 |
| --- | --- | --- |
| @kit.AbilityKit 的 bundleManager.canOpenLink(link) | openharmony/ets/api/@ohos.bundle.bundleManager.d.ts，API 12 | 只查询应用登记表已声明且随包写入 querySchemes 的链接。缺配置、链接非法、查询抛错时保持未知。结果只用于打开前判断，不能证明返利归属。 |
| @kit.ShareKit 的 systemShare.SharedRecord、SharedData、addRecord、ShareController.show | hms/ets/api/@hms.collaboration.systemShare.d.ts，API 11 | 用户确认后才把本地文件或文本交给系统分享面板。图片按预览顺序加入，按内容选择单项或多项。面板关闭不作分享成功依据。 |
| ArkUI SymbolGlyph | openharmony/ets/component/symbolglyph.d.ts，系统符号由 restool 解析 | 收藏态使用 sys.symbol.star 与 sys.symbol.star_fill，同时保留文字、读屏状态与点击操作。 |

复核时同时检查 Debug 与 Release 的资源编译结果、API 兼容警告，以及实机的查询权限、分享取消与目标应用接收结果。编译通过只覆盖声明和资源解析。
