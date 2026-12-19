# 包内协议阅读

按项目锁定的 DevEco Studio 6.1.1，API 24 声明核对，最低兼容 API 20。以下路径以 sdk/default/openharmony/ets 为根。

- api/@ohos.resourceManager.d.ts 的 getRawFileContentSync(path) 从已安装的应用资源读取 Uint8Array。缺文件、超限、解析或完整性校验失败时不使用包内页。
- api/@ohos.util.d.ts 的 util.TextDecoder.create('utf-8', { fatal: true }).decodeToString 读取 UTF-8。util.Base64Helper.encodeToStringSync 只编码已核对摘要的静态 HTML。
- api/@ohos.web.webview.d.ts 的 [WebviewController.loadData](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-references/arkts-apis-webview-webviewcontroller/) 接收 Base64 编码的 data、text/html 和 base64。不传 baseUrl 与 historyUrl，中文、百分号和井号不会被当作 URL 片段。
- component/web.d.ts 的 Web 用 onControllerAttached 加载已校验的正文。关闭 javaScriptAccess、fileAccess、domStorageAccess，启用 blockNetwork。无网络请求、无 JSBridge、无第三方资源，正文中的网址只显示文字。
