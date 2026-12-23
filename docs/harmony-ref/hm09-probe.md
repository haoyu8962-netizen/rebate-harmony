# HM-09 真机验证所用接口

独立探测应用位于 tools/hm-probe。资料按本机 DevEco Studio 6.1.1 默认 SDK 的 API 24 声明核对，最低兼容 API 20。以下 API 只给独立的内部安装包使用。

- [应用链接及域名校验](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/app-linking-startupapp/) 要求把 HTTPS skill 和启动、分享的 skill 分开。前者声明 viewData、browsable 和 domainVerify。测试子域 l-stg.couliapp.cn 的 /.well-known/applinking.json 要关联测试 App ID，并在开发者中心完成域名关联。发布包不加该声明。
- [分享接收](https://developer.huawei.com/consumer/cn/doc/harmonyOS-faqs/share-kit-faq-0001/) 使用 sendData、UTD、onCreate / onNewWant 与 systemShare.getSharedData。hms/ets/api/@hms.collaboration.systemShare.d.ts 的 SharedRecord 可读 utd、content、uri、title；图片仅从系统授权的媒体 URI 经 fileIo.open 只读句柄和 image.createImageSource(fd).getImageInfo 取尺寸。声明见 openharmony/ets/api/@ohos.file.fs.d.ts 和 @ohos.multimedia.image.d.ts。
- openharmony/ets/api/@ohos.pasteboard.d.ts 的 detectPatterns 使用 API 13 的 URL、NUMBER、EMAIL_ADDRESS；不调用 API 24 才加入的 HTTP_URL。只在组件 PasteButton 返回 SUCCESS 时取 getData().getPrimaryText()。遵循[华为剪贴板读取指南](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/get-pastedata-permission-guidelines/)，使用系统粘贴安全控件，不声明 READ_PASTEBOARD。编译器对 getData 仍会给静态权限提示。
- 参照正式端 HarmonyJumpPorts 的 bundleManager.canOpenLink、UIAbilityContext.openLink、OpenLinkOptions.appLinkingOnly 和 startAbility。探测包声明的应用查询协议只用于 X-04 候选路径，未证实前不得搬进 apps.json。
- 测试记录使用 util.generateRandomUUID、沙箱 fileIo.open / write / close / unlink；仅在手动上报时使用 hms/ets/api/@hms.collaboration.rcp.d.ts 的独立 Session、Request 与 fetch，禁用重定向。没有任何自动上传原文的路径。
- 可选百川模块使用[已锁版本](baichuan-alibc-sdk.md)，仅在测试者同意并显式发起后动态导入。查验 HAR 内 Alibc.d.ets 的 openByUrl、model/AlibcOpenByUrlOption.d.ets、AlibcTaokeParams.d.ets。1.0.1 明示 pid、unionId、subPid、extParams，未直接声明 relationId。禁止猜测字段或对已转好的推广链接二次转链。渠道关系由测试服务端预置，需另核订单回传。
