# 首启协议与清单

法务定稿后，后台在同一环境发布《隐私政策》《用户协议》《第三方 SDK 共享清单》和《个人信息收集清单》。发版人员核对运营主体、商店登记主体与法务记录。劳务协议仍按签署接口返回的版本单独读取。

| 阶段 | 命令 |
| --- | --- |
| 本地功能自查，使用内存中的虚构文章 | `python3 -B tools/legal/test_bundle.py` |
| 测试包构建前 | `python3 -B tools/legal/bundle.py export --env staging` |
| 测试包构建后 | `python3 -B tools/legal/bundle.py check --env staging --hap "$STAGING_HAP"` |
| 正式包构建前 | `python3 -B tools/legal/bundle.py export --env prod` |
| 正式包交付前 | `bash tools/ci/release-preflight.sh "$RELEASE_HAP"` |

- 在独立、可清理的构建目录执行。测试资源写入 entry/src/staging/resources/rawfile，正式资源写入 entry/src/main/resources/rawfile。两类构建目录分开。CI 普通编译不访问线上服务。
- 工具从工程环境表读取 API 地址和版本，使用匿名 GET。配置、总表与分类型发布指针必须一致，按文章版本读取原始正文，核对正文 SHA-256 后导出无脚本静态 HTML。读取前后版本变化、正文缺段、未知内容、清单缺失或摘要不符都会失败，不能把上一次导出当作本次结果。
- 交付核验会从 HAP 里的 resources/rawfile/legal_pages_v1.json 读取四页，再从对应环境重新导出比对。命令失败须停止交付。资源未发布的开发包能测试受信任的在线路由，不能视作协议验收通过。
