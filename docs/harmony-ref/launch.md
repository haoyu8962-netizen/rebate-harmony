# 鸿蒙入站链接验收

[华为 App Linking 开发指导](https://developer.huawei.com/consumer/cn/doc/harmonyOS-guides/app-linking-startupapp/) 规定 HTTPS 技能需包含 viewData、browsable 和域名校验。已查本机 SDK 的 openharmony/ets/api/bundleManager/Skill.d.ts，domainVerify 属于 Skill，pathStartWith 属于 SkillUri。自有 scheme 的形状沿用 entry/hvigorfile.ts 中的 viewData、host r。

从仓库根执行以下只读检查。第一条检查 Debug 或 Staging 包的测试 scheme，第二条连同契约、Release 解析开关和 HAP 检查正式入口。

    python3 -B tools/launch/check.py --debug --hap Debug.hap
    python3 -B tools/launch/check.py --hap Release.hap

正式包还需取得平台域名验证、在 contracts/apps.json 写入自有 verified_link 并确定 path_prefix，按 FU-X-APPLINKS 更新打包和环境策略。当前不把配置值写死进 App。检查只认自有入口，不复用三方回调。需覆盖 /i/ 邀请与 /r/ 商品分享，按实际登记的前缀精确比对。测试 scheme 不能替代 HTTPS 验证。静态检查不能证明系统域名关联已生效，仍要在真机验证冷启动、热启动、访客、未同意与恢复登录。
