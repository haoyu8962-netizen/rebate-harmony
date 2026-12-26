// Debug / Staging（core 模块 staging target）：随包的配置签名公钥表 = staging 钥 + prod 钥（N-22，D10-3507；scope.md P6）。
// staging 项：kid config-staging-2026-12c，SPKI DER（公钥，sha256 前 16 位 16b7b123eafed58f）。2026-12-25 重建 staging 时新生成；旧的 2026-11b 私钥已失，不再随包。
// prod 项与 Release 同（当前 + 备用两把，两份一起改）。向量测试钥（env test）只在测试里注入，不进这里。
// 格式见 ConfigSignKeys.parse：空白或逗号分隔的若干项 `env:kid:<SPKI DER 十六进制>`。
// kid 字面量也登记在 tools/ci/release-scan.sh 的 markers 表：Release 制品命中即阻断，Staging / Debug 自测必须命中。

export const CONFIG_SIGN_KEYS_BUNDLED: string =
  'staging:config-staging-2026-12c:3059301306072a8648ce3d020106082a8648ce3d03010703420004c2e4c2d9e5babdeed56bf8f797f3d8' +
    'c6045a94c94401bb87bbb9049697d9b58f85b930b930a666043b2819ba3a71e1ceed2e023b6ae49040785981d7d2c67ea7 ' +
    'prod:config-prod-2026-12a:3059301306072a8648ce3d020106082a8648ce3d03010703420004f8fdd5c0432a1cc25fe79b742ca6dd' +
    '931656b3d5e09ba8d634399d912a1fbc07782024466489efeedd678347c3f1cd8ce6dd0b61a23b9035c4be6aa182a68999 ' +
    'prod:config-prod-2026-12b:3059301306072a8648ce3d020106082a8648ce3d03010703420004dfc2a939f59b4fdecda06f7c925592' +
    'dcf3f14f6a9cb8334154894e1f03f5097be352416afecac4112a51d4375519915c2e8a145893ceb1afe34f2c634dca108d';
