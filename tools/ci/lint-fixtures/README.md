# lint-fixtures

每个子目录是一个「违反样例」，目录名就是它要触发的规则号（见 `tools/ci/lint.py` 文件头）。
`tools/ci/verify.sh` 对每个子目录跑 `lint.py --root <子目录>`，必须退出非零且输出含该规则号，证明规则有牙齿。
这些文件不参与构建（hvigor 不编译 tools/，code-linter.json5 也忽略 tools/）。

HM-LINT-4 目录里另有 HM-17（D10-3742 Q2）的三个文件：反例 `entry/src/main/ets/trade/EarlyAlibc.ets`（别处写 `Alibc.init(`）、
反例 `entry/src/baichuan_stub/ets/variant/BaichuanVariant.ets`（同名文件、别的目录），以及放行样例
`entry/src/baichuan_sdk/ets/variant/BaichuanVariant.ets`（唯一放行的完整路径，不得报）。目录整体照旧以 1 退出、样例数照旧是 10；
报告里的文件与行号逐条由 `tools/ci/hm17/test_hm17.py`（LintHmLint4）核对，放行样例单独成树时必须以 0 退出。
