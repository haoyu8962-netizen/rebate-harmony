# Account Kit 华为账号一键登录（HM-14）

2026-12-20，按本机 DevEco SDK 6.1.1 / API 24 声明核对，最低兼容 API 20。
查看 hms/ets/kits/@kit.AccountKit.d.ts、hms/ets/api/@hms.core.authentication.d.ts 和
hms/ets/api/@hms.core.account.LoginComponent.d.ets。

- [一键登录客户端开发](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/account-phone-unionid-login/)。
  HuaweiIDProvider.createAuthorizationWithHuaweiIDRequest 与 AuthenticationController.executeRequest
  用于静默查询。只请求 quickLoginAnonymousPhone，forceAuthorization 设为 false，生成一次性 state 并核对返回值。
  只保留脱敏展示值，失败或超时回短信。授权资格、签名指纹、客户端配置和服务器换号需在实机一起检验。
- [登录组件控制器](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-references/account-api-component-manager/)。
  LoginWithHuaweiIDButton（QUICK_LOGIN，API 12 起）、LoginWithHuaweiIDButtonController 的
  onClickEvent、onClickLoginWithHuaweiIDButton、setAgreementStatus、continueLogin 均在最低兼容范围。
  使用官方按钮，自定义页另展示匿名号码、绑定号码说明和可点的认证协议。浅色与深色分别按官方协议地址打开浏览器。
  点击与凭据回调分别对接 QuickLoginFlow。仅在协议确认后继续。授权码只交服务端换号，不落盘、不打印。
- 1001502001 未登录，1001502014 权限不可用，1001500003 能力不支持，1001502005 网络异常，
  1001502012 用户取消，1005300001 未确认协议。其他错误统一回短信页。
- 只读已生成的真实接口表判断 B1-33 是否就绪。占位 operation 和普通华为 OAuth 均不能启用一键换号。
  第三方帐号能力只在隐私同意后使用。假服务只存在于 staging 源集。

[普通账号登录](https://developer.huawei.com/consumer/cn/doc/harmonyOS-guides/account-unionid-login-api/)
使用 HuaweiIDProvider.createLoginWithHuaweiIDRequest，用户点选且同意后才开启 forceLogin。
[Authentication](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-references/account-api-authentication/)
的返回值独立校验 state，仅提交本次尝试的授权码。普通登录按未绑定手机号的第三方流程处理，不向一键接口发送请求。
