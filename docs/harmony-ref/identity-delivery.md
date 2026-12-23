# 个人信息核实与交付

按工程锁定的 API 24 声明核对，最低兼容 API 20。以本机 DevEco Studio 的 sdk/default 为根。

- openharmony/ets/component/text_input.d.ts 的 TextInput 使用 InputType.Password、showPasswordIcon(false)、enableAutoFill(false) 和 copyOption(CopyOptions.None)。onPaste 的 PasteEvent 取 rich_editor.d.ts 的可选 preventDefault。输入只存页面变量，提交、被覆盖和离开都销毁。
- 第三方核实沿用 [Account Kit](account-quick-login.md) 的授权请求，服务端先签发 purpose=reverify 的尝试。校验回调归属，只把本次凭证交给核实接口，不提交给登录、收款或绑定接口。

- openharmony/ets/api/@ohos.file.picker.d.ts 中 DocumentViewPicker(context).save(DocumentSaveOptions) 接受 newFileNames，异步返回用户选择的 URI。仅写入本次选择的单个文件，不申请全盘权限，不留存 URI。
- @ohos.file.fs.d.ts 中 fileIo 的 open、unlink、lseek、read、stat、copyFile、fsync、truncate、close。先在沙箱内新建随机名字的临时文件，打开后立即解除目录项，文件描述符只在一次操作内使用。检查 ZIP 后才打开系统保存窗口。
- hms/ets/api/@hms.collaboration.rcp.d.ts 中 Session.get 的 DownloadToFile 支持文件描述符，transfer.autoRedirect 关闭重定向，tracing.httpEventsHandler.onDownloadProgress 检查下载体积和归属。每次新建独立 Session，禁止附带业务认证头，结束或取消时关闭。
