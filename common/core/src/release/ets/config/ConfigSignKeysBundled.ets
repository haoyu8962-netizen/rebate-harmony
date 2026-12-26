// Release（core 模块 default target；ohosTest 也编译这一份）：随包的配置签名公钥表只放 prod 钥（N-22，D10-3507）。
// 生产：当前 config-prod-2026-12a（SPKI DER sha256 前 16 位 b3ea8331393995fb）+ 备用 config-prod-2026-12b（965e55158e64f986），2026-12-26 生成；只是公钥。
// 格式见 ConfigSignKeys.parse：空白或逗号分隔的若干项 `env:kid:<SPKI DER 十六进制>`。
// Debug / Staging 的同名文件在 src/staging/ets/config/，由 hvigor 按 target 二选一编译（同 DevOrigins / EnvironmentCatalog）。
// 本文件只许出现 prod 项（core 单测 BridgeOriginsKeys.test 的 keys_06 断言）。

export const CONFIG_SIGN_KEYS_BUNDLED: string =
  'prod:config-prod-2026-12a:3059301306072a8648ce3d020106082a8648ce3d03010703420004f8fdd5c0432a1cc25fe79b742ca6dd' +
    '931656b3d5e09ba8d634399d912a1fbc07782024466489efeedd678347c3f1cd8ce6dd0b61a23b9035c4be6aa182a68999 ' +
    'prod:config-prod-2026-12b:3059301306072a8648ce3d020106082a8648ce3d03010703420004dfc2a939f59b4fdecda06f7c925592' +
    'dcf3f14f6a9cb8334154894e1f03f5097be352416afecac4112a51d4375519915c2e8a145893ceb1afe34f2c634dca108d';
