# 包内协议阅读

按项目锁定的 DevEco Studio 6.1.1，API 24 声明核对，最低兼容 API 20。以下路径以 sdk/default/openharmony/ets 为根。

- api/@ohos.resourceManager.d.ts 的 getRawFileContentSync(path) 从已安装的应用资源读取 Uint8Array。缺文件、超限、解析或完整性校验失败时不使用包内页。
- api/@ohos.util.d.ts 的 util.TextDecoder.create('utf-8', { fatal: true }).decodeToString 读取 UTF-8。
- 协议资源由构建工具转成静态 HTML，在 Core 核对 SHA-256 和固定正文结构，只解码一次正文实体。阅读页用 ArkUI 的 NavDestination、Scroll 和 Text 直接显示，不启动浏览器，不请求网络或向页面注入桥。
