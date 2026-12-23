# 分享图片和相册确认

2026-12-20，DevEco SDK 6.1.1 API 24，兼容 API 20。

- 依照 [华为 PhotoAccessHelper 文档](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/arkts-apis-photoaccesshelper-photoaccesshelper/)，用系统保存对话框
  `showAssetsCreationDialog`（API 12）。本机声明位于 openharmony/ets/api/@ohos.file.photoAccessHelper.d.ts。
  仅显式操作时传给系统本批来源 URI 及类型，用户同意后按返回顺序写入对应目标。空列表按取消处理。
  不读取相册，不添加广泛读写权限，不把本次授权记为永久许可。
- @kit.CoreFileKit 的 fileIo.open、copyFile、stat、fsync 和 close，见 @ohos.file.fs.d.ts。
  输入文件位于分享缓存，写出只用系统授权返回的目标描述符。复制失败仍需释放两端描述符。
- @kit.ImageKit 的 image.createImageSource、getImageInfo、createPixelMap 与 release，
  见 @ohos.multimedia.image.d.ts。先检查图片像素范围再解码缩略图，拒绝伪图片和解码失败的文件。
- @kit.RemoteCommunicationKit 仅取 HTTPS 公开图片，使用 RCP Session.get 的 IncomingDataCallback 分块计数，
  禁止自动重定向，校验 Content-Type、文件头和大小。请求不带业务凭据。超出限制立即停止，离页关闭会话。
