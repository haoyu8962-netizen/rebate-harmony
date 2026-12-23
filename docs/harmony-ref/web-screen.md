# 自有网页首屏检测

已核对本机 DevEco SDK 的 openharmony/ets/component/web.d.ts 与 openharmony/ets/api/@ohos.web.webview.d.ts，最低支持 API 20。

- [Web 事件](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-references/arkts-basic-components-web-events/) 的 onHttpErrorReceive 接收 OnHttpErrorReceiveEvent（API 12）。用 request.isMainFrame() 区分主框架与单个图片等子资源，后者不触发整页失败。
- [WebResourceResponse](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-references/arkts-basic-components-web-webresourceresponse/) 的 getResponseCode() 只取数字状态码，忽略错误地址、错误正文和请求信息。
- [WebviewController](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-references/arkts-apis-webview-webviewcontroller/) 的 runJavaScript(script) 返回 Promise<string>。仅在已登记、当前文档仍可信的自有 H5 路由执行固定脚本。只处理明确的 0 或 1，其余结果不作为白屏依据。
- 按规划 03 §8.3，在首屏结束后等待三秒探测一次 #root。约定与 apps/h5/src/shared/whitescreen 一致。检测结果只用于原生重试和 h5_white_screen 事件，事件页名来自契约路由。不会把 URL、网页原文、表单、令牌、图片或用户数据送出页面。
