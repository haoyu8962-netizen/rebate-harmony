#!/usr/bin/env python3
"""项目自有静态规则（Python 3 标准库；HM-LINT-10 另用 node + typescript，见下）。codelinter 管通用规则，这里管凑狸自己的硬规则。

用法：
    python3 tools/ci/lint.py                 # 检查仓库
    python3 tools/ci/lint.py --root <目录>    # 检查另一个目录（verify.sh 用它证明 lint-fixtures 会被拦）
    python3 tools/ci/lint.py --self-test-hm10 # HM-LINT-10 正反例自测
    python3 tools/ci/lint.py --hm10-toolchain # 打印 HM-LINT-10 扫描器所用的 node 与 typescript（找不到以 3 退出）

退出码：0 = 无违反；1 = 有违反；2 = 参数不对（自测：失败用例 1、扫描器不可用 2）；3 = HM-LINT-10 找不到 node / typescript
（或扫描器出错）；4 = 无法保证扫完（fail-closed）：① HM-LINT-10 某个文件有语法错误，且退回扫描时遇到未闭合的模板 /
字符串 / 正则 / 块注释，或模板插值的花括号无法配对（FU-HM-0716 R3-01；修好该文件的语法错误后重跑）；② 扫描范围里某个目录
无法列举、某个条目无法确认类型、某个源码文件读不出（FU-HM-0718 第 3 项 ①：不静默跳过子树）；③ HM-LINT-10 的范围
（entry/src/staging）里出现不支持的文件——除 .ets / .ts 源码与资源数据文件（.json / .json5 / 图片）以外的任何文件（.js、.c 等
其他语言不套 TS 词法）、符号链接或特殊文件（FU-HM-0718 第 3 项 ②）；④ HM-LINT-1…9 扫的源码（含 oh-package.json5）解析器报语法错误、或扫描器与语法树对正则 / 模板的边界不一致（FU-HM-0723
第 2 轮修复：注释 / 字符串 / 正则 / 导入一律由 TypeScript 解析器给出——hm10-scan.js --lex，与 HM-LINT-10 同一条解析链；lint.py 只消费
它输出的 JSON，不再手写词法；字符串与模块名一律按解码后的值比较；解析链缺失或输出不完整按 3）。

扫描范围（HM-LINT-1…9，D10-788）：entry / common / features 下的 .ets / .ts。源码集 <模块>/src/<集>/ 内部不按 SKIP_DIRS 剪枝
（集内 mock / build 等子目录照扫）；src/ohosTest、src/mock 两个测试源码集整集跳过（src/test 照扫）；源码集之外的模块根生成 / 依赖
目录（build、oh_modules、node_modules、.hvigor、.preview、.test）继续跳过；不跟随符号链接。HM-LINT-10 的范围另见下文。

规则（命中任一即退出 1，每行输出带规则号）：
    HM-LINT-1 no-cjk-in-features   features/ 下 .ets 的字符串字面量含中日韩字符（BR-TEXT-12：文案经字典取键）
    HM-LINT-2 no-v1-decorators     出现 V1 状态管理装饰器（只用 V2：@ComponentV2、@Local、@Param、@ObservedV2、@Trace …）
    HM-LINT-3 no-router            import 了 @ohos.router，或从 @kit.ArkUI 导入 router（导航只用 Navigation + NavPathStack）
    HM-LINT-4 sdk-init-in-privacy  第三方 SDK 初始化调用出现在 PrivacyGate.ets 以外（03 §4.1）。唯一的单文件放行（HM-17，
                                   D10-3742 Q2）：百川 SDK 的 Alibc.<init…>( 可以写在 entry/src/baichuan_sdk/ets/variant/
                                   BaichuanVariant.ets（按完整仓库相对路径，不按文件名、不按目录；只放行 Alibc 这一个名字，
                                   同文件里别的 SDK 照报）；它只经「联盟」步骤调到，接线由 tools/ci/hm17/test_hm17.py 证明
    HM-LINT-5 no-feature-deps      feature 的 oh-package.json5 依赖或 import 了另一个 feature
    HM-LINT-6 webview-containers   CSB-10 / CSB-03：ExternalWebView.ets 出现注入脚本、样式或消息通道的调用；或在 features/web 的
                                   两个容器封装之外创建 Web 组件
    HM-LINT-7 webview-no-external  APP-04 R1-09：两类容器（features/web）与 App 的桥接线（entry/src/main/ets/web）里拉起外部
                                   应用或系统浏览器（openLink、startAbility*）。API 20 不能保证 https 只交给系统浏览器（已注册
                                   App Linking 的应用会被优先拉起），所以容器不提供「在浏览器打开」出口
    HM-LINT-8 webview-system-back  APP-04 R1-11：entry/src/main 里承载 TrustedWebView / ExternalWebView 的文件，每个容器都要有
                                   NavDestination.onBackPressed 把系统返回交给容器（网页有历史时先后退）
    HM-LINT-9 webview-navbar-size  APP-04 R4-01：TrustedWebView.ets 的标题栏 navBar() 里不得出现 Image 组件或百分比高度。
                                   标题栏只有最小高度，百分比高度会参照整页、把标题栏撑满并挤掉 layoutWeight(1) 的网页区域；
                                   背景图只能用 backgroundImage 等背景属性（不参与尺寸测量）
    HM-LINT-11 theme-drift         DS-02：designsystem 的 resources/base|dark 颜色资源、entry 启动窗底色与 theme/CouliThemeTokens.ets
                                   与锁定快照 contracts/snapshot/design/design-tokens.json 不一致（tools/codegen/gen_theme.py --check；
                                   只在检查仓库本身时）
    [couli-g1/*]                   G1 改义（D10-827 ③ / D10-901 ② / D10-951，只警告：不计入违反、不改退出码；豁免与基线判定在
                                   tools/ci/check_system_controls.py）：系统控件是首选（白名单 SYSTEM_CONTROLS），禁止自绘系统已有控件。
                                   couli-g1/self-drawn-control      .accessibilityRole 是 SWITCH / CHECKBOX / RADIO / TAB_BAR，组件本身或子树里却没有对应系统件
                                   couli-g1/click-without-feedback  Row / Column / Stack / Flex / Text / Image / RelativeContainer 上的 .onClick 没有 stateStyles / clickEffect
                                   couli-g1/edge-effect-none        代码里出现 EdgeEffect.None（范围另含 common/designsystem/src/main）
                                   couli-g1/hide-title-bar          NavDestination 的 .hideTitleBar 第一个参数不是字面量 false（根 Navigation 不算）
                                   范围：features/*/src/main、entry/src/main、entry/src/release 的 .ets；entry/src/staging、src/test、ohosTest、tools/ 不计
    HM-LINT-10 debug-mock-gate     F-X-02：entry/src/staging 里只有 DebugFakeServer.ets 能读 DebugFakeServer.enabled。其余调试替身
                                   一律经 DebugFakeServer.mockGate（假服务打开 且 当前环境允许 MOCK_DATA，每次使用时重新判断），
                                   切到 prod 后不给假数据。FU-HM-0711b R1-06、R2-03：检查真实的属性访问，认导入别名
                                   （import { DebugFakeServer as X }、import * as NS）、局部别名（const X = DebugFakeServer）、可选链、
                                   方括号取值与解构；注释、字符串、正则字面量与模板文本不算。F-HM-33（FU-HM-0716）：用真正的
                                   TypeScript 解析器判定（tools/ci/hm10-scan.js，node + 鸿蒙 SDK 的 ohos-typescript，推导顺序见
                                   hm10_toolchain），代替原来手写的 HM10Lexer；找不到 node / typescript 时 lint 以 3 退出，不退化。
                                   文件有语法错误时退回扫描器逐记号判定；扫描器无法保证扫完该文件时 lint 以 4 退出（R3-01）。
                                   FU-HM-0718：范围内逐层显式列举（不套 SKIP_DIRS，staging 下名为 mock 的目录照扫），目录列举
                                   失败、不支持的文件类型、符号链接都以 4 退出。
                                   `--self-test-hm10` 跑正反例，`--hm10-toolchain` 打印所用的 node 与 typescript
"""

import bisect
import json
import os
import re
import subprocess
import sys

FEATURES = ["home", "search", "product", "agent", "orders", "wallet", "me", "auth", "web"]
SCAN_DIRS = ["entry", "common", "features"]
SKIP_DIRS = {"oh_modules", "node_modules", "build", ".hvigor", ".test", ".preview", "ohosTest", "mock"}
# D10-788（LINT-STYLE-harmony r4）：HM-LINT-1…9 只在「源码集之外」（模块根及以上：build / oh_modules / .hvigor 等生成与依赖目录）
# 按 SKIP_DIRS 剪枝；源码集 <模块>/src/<集>/ 内部不剪枝（集内 mock / build 等子目录是手写源码，会被 import 进制品）；
# <集> 为下面这些测试源码集时整集跳过（src/test 现状照扫，不在此列）。
TEST_SOURCE_SETS = {"ohosTest", "mock"}

CJK = re.compile(r"[　-〿㐀-䶿一-鿿豈-﫿＀-￯]")
V1_DECORATORS = [
    "Component", "State", "Prop", "Link", "Observed", "ObjectLink", "Provide", "Consume",
    "StorageLink", "StorageProp", "LocalStorageLink", "LocalStorageProp", "Watch", "Track",
]
V1_RE = re.compile(r"@(%s)(?![A-Za-z0-9_])" % "|".join(V1_DECORATORS))
# HM-17（D10-3742 Q2）：末尾补上百川鸿蒙 SDK 的真实入口 Alibc（整词：Alibc.init(、ns.Alibc.init( 都中；MyAlibc. / Alibcx. 不中）。
# 只在原有分支之后追加一个分支，原来能命中的写法照旧命中（同一位置、同一分组）。
SDK_INIT_RE = re.compile(
    r"\b(MobPush\w*|AGConnect\w*|WXApi\w*|AlibcTrade\w*|Alibc\w*Sdk|Sentry\w*|JPush\w*|UMConfigure|UMeng\w*|Alibc)"
    r"\s*\.\s*(init\w*|register\w*|setup\w*|start\w*|asyncInit\w*|configure\w*)\s*\(")
# HM-LINT-4 的单文件放行（HM-17，D10-3742 Q2）：完整仓库相对路径 → 该文件里允许的 SDK 名（SDK_INIT_RE 的第 1 组，整串相等）。
# 不按文件名、不按目录；PrivacyGate.ets 的原放行（按文件名）照旧，不在这里。
SDK_INIT_FILE_ALLOW = {"entry/src/baichuan_sdk/ets/variant/BaichuanVariant.ets": frozenset({"Alibc"})}
EXTERNAL_INJECTION_RE = re.compile(
    r"\b(javaScriptProxy|registerJavaScriptProxy|javaScriptOnDocumentStart|javaScriptOnDocumentEnd|"
    r"runJavaScriptOnDocumentStart|runJavaScriptOnDocumentEnd|runJavaScriptOnHeadEnd|runJavaScript|runJavaScriptExt|"
    r"createWebMessagePorts|postMessage|injectOfflineResources|setStyle)\s*\(")
WEB_COMPONENT_RE = re.compile(r"(?<![A-Za-z0-9_.])Web\s*\(\s*\{")
WEB_CONTAINER_FILES = {"features/web/src/main/ets/TrustedWebView.ets", "features/web/src/main/ets/ExternalWebView.ets"}
EXTERNAL_LAUNCH_RE = re.compile(r"\b(openLink|startAbility\w*)\s*\(")
WEB_CONTAINER_USE_RE = re.compile(r"(?<![A-Za-z0-9_.])(TrustedWebView|ExternalWebView)\s*\(\s*\{")
BACK_PRESSED_RE = re.compile(r"\.onBackPressed\s*\(")
FAKE_FLAG_OWNER = "entry/src/staging/ets/variant/DebugFakeServer.ets"
# HM-LINT-10 的范围（FU-HM-0718 第 3 项）：这个目录下每个文件都要有归属——源码交给 TypeScript 解析器（.ets 按 ArkTS、.ts 按 TS，
# hm10-scan.js 按扩展名选 ScriptKind），资源数据文件不含可执行代码、不扫描，其余一律「不支持」→ exit 4。
HM10_SCOPE = "entry/src/staging"
# G1 改义（D10-827 ③ / D10-901 ② / D10-951）：系统控件是首选，白名单里的控件在任何范围都不报；只起「判 S1 是否合法」与说明的作用。
SYSTEM_CONTROLS = (
    "Tabs", "TabContent", "BottomTabBarStyle", "SubTabBarStyle", "Navigation", "NavDestination",  # 容器与导航
    "bindSheet", "showAlertDialog", "AlertDialog", "openCustomDialog", "ActionSheet", "bindMenu", "bindContextMenu", "showToast",  # 弹层
    "List", "ListItem", "ListItemGroup", "Refresh",  # 列表
    "Toggle", "Checkbox", "CheckboxGroup", "Radio",  # 选择
    "SegmentButton", "TabSegmentButtonV2", "CapsuleSegmentButtonV2", "MultiCapsuleSegmentButtonV2",
    "Search", "TextInput", "TextArea", "DatePicker", "TextPicker",  # 输入
    "Button", "Divider", "LoadingProgress", "SymbolGlyph", "Image", "Badge", "PasteButton", "ExceptionPrompt",  # 其他
)
G1_SELF_DRAWN = "couli-g1/self-drawn-control"
G1_CLICK = "couli-g1/click-without-feedback"
G1_EDGE = "couli-g1/edge-effect-none"
G1_TITLE = "couli-g1/hide-title-bar"
G1_DETECTORS = (G1_SELF_DRAWN, G1_CLICK, G1_EDGE, G1_TITLE)
G1_PAGE_SCOPE_RE = re.compile(r"(?:features/[^/]+/src/main/|entry/src/main/|entry/src/release/)")
G1_LIBRARY_SCOPE = "common/designsystem/src/main/"  # 薄封装同样不得关系统回弹：只查 S3
# S1：读屏角色 → 合法的系统件（含组件库以系统件为底的薄封装）；TAB_BAR 另认名字里带 SegmentButton 的（含 V2 各型）
G1_ROLE_CONTROLS = {
    "SWITCH": {"Toggle", "CouliSwitch"},
    "CHECKBOX": {"Checkbox", "CheckboxGroup", "CouliCheckbox", "CouliCheckboxRow", "AgreementCheckRow"},
    "RADIO": {"Radio", "CouliRadio"},
    "TAB_BAR": {"Tabs", "TabContent", "Segmented", "TopTabs"},
}
G1_ROLE_HEADS = None  # None = 任何组件头（S1 不限组件种类）
G1_CLICK_HEADS = {"Row", "Column", "Stack", "Flex", "Text", "Image", "RelativeContainer"}
G1_CLICK_FEEDBACK = {"stateStyles", "clickEffect"}
G1_TITLE_HEADS = {"NavDestination"}
G1_NOT_HEAD = {"if", "for", "while", "switch", "catch", "function", "return", "typeof", "await", "yield", "void", "delete", "new", "in",
               "of", "case", "super"}
G1_BUILDER_MODIFIERS = {"export", "default", "function", "public", "private", "protected", "static"}
G1_SKIP_STRINGS = True
G1_BRACE_CROSSCHECK = True
HM10_SOURCE_SUFFIXES = (".ets", ".ts")
HM10_DATA_SUFFIXES = (".json", ".json5", ".png", ".jpg", ".jpeg", ".webp", ".gif", ".svg")
# Finder 元数据（不含代码；镜像同步也排除它），不算不支持的文件。
HM10_IGNORED_NAMES = {".DS_Store"}


HM10_SCANNER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "hm10-scan.js")
# 鸿蒙 SDK 的 ets-loader 自带 ohos-typescript（能解析 ArkTS 的 struct、装饰器与组件尾随闭包）；相对 SDK 目录的位置。
SDK_TYPESCRIPT = os.path.join("default", "openharmony", "ets", "build-tools", "ets-loader", "node_modules", "typescript")


class HM10ToolchainError(Exception):
    pass


def _version_key(name):
    return [int(x) if x.isdigit() else 0 for x in re.split(r"[.]", name.lstrip("v"))]


def hm10_toolchain():
    """HM-LINT-10 扫描器用的 node 与 typescript 包（F-HM-33）。推导顺序：
    node：① COULI_HM_NODE（显式指定；不存在即失败，不往下找）② $DEVECO_HOME/tools/node/bin/node（DevEco Studio 自带，
          DEVECO_HOME 默认 /Applications/DevEco-Studio.app/Contents，与 verify.sh 同口径）③ $NVM_BIN/node
          ④ ~/.nvm/versions/node/ 下版本最高的 bin/node ⑤ PATH 里的 node。
    typescript：① COULI_HM_TYPESCRIPT（显式指定；不存在即失败）② $DEVECO_SDK_HOME/default/openharmony/ets/build-tools/
          ets-loader/node_modules/typescript（鸿蒙 SDK 的 ohos-typescript，带 ets 编译选项；DEVECO_SDK_HOME 默认 $DEVECO_HOME/sdk）
          ③ $DEVECO_HOME/tools/hvigor/hvigor/node_modules/typescript ④ $DEVECO_HOME/tools/ohpm/node_modules/typescript
          （③④ 是普通 typescript，解析不了 ArkTS 组件语法的文件按「扫描器 + AST 可用部分」判定）。
    都找不到就抛 HM10ToolchainError：lint 以非零退出并提示，不退化为旧的手写词法启发式。不装依赖、不改 package 清单。"""
    deveco = os.environ.get("DEVECO_HOME") or "/Applications/DevEco-Studio.app/Contents"
    sdk = os.environ.get("DEVECO_SDK_HOME") or os.path.join(deveco, "sdk")

    def pick(env, candidates, what, ok):
        explicit = os.environ.get(env)
        if explicit:
            if ok(explicit):
                return explicit, env
            raise HM10ToolchainError("%s=%s 不是可用的 %s" % (env, explicit, what))
        for path, source in candidates:
            if path and ok(path):
                return path, source
        raise HM10ToolchainError("找不到 %s（依次找过：%s；可设 %s 或 DEVECO_HOME）"
                                 % (what, "、".join(p or s for p, s in candidates), env))

    nvm_root = os.path.expanduser("~/.nvm/versions/node")
    nvm_latest = None
    if os.path.isdir(nvm_root):
        versions = sorted(os.listdir(nvm_root), key=_version_key)
        if versions:
            nvm_latest = os.path.join(nvm_root, versions[-1], "bin", "node")
    nvm_bin = os.environ.get("NVM_BIN")
    which = None
    for d in os.environ.get("PATH", "").split(os.pathsep):
        if d and os.access(os.path.join(d, "node"), os.X_OK):
            which = os.path.join(d, "node")
            break
    node, node_src = pick("COULI_HM_NODE", [
        (os.path.join(deveco, "tools", "node", "bin", "node"), "DevEco 自带 node"),
        (os.path.join(nvm_bin, "node") if nvm_bin else None, "NVM_BIN"),
        (nvm_latest, "nvm 最高版本"),
        (which, "PATH"),
    ], "node", lambda p: os.path.isfile(p) and os.access(p, os.X_OK))
    typescript, ts_src = pick("COULI_HM_TYPESCRIPT", [
        (os.path.join(sdk, SDK_TYPESCRIPT), "鸿蒙 SDK ets-loader 的 ohos-typescript"),
        (os.path.join(deveco, "tools", "hvigor", "hvigor", "node_modules", "typescript"), "DevEco hvigor 的 typescript"),
        (os.path.join(deveco, "tools", "ohpm", "node_modules", "typescript"), "DevEco ohpm 的 typescript"),
    ], "typescript 包", lambda p: os.path.isfile(os.path.join(p, "package.json")))
    return {"node": node, "node_source": node_src, "typescript": typescript, "typescript_source": ts_src}


def fake_flag_scan(sources):
    """HM-LINT-10：sources 为 [(文件名, 原始源码)]；一次调用 node + typescript 解析全部文件（hm10-scan.js），返回
    (工具链信息, [每个文件的 {"hits": [{"pos", "line"}], "diagnostics": n, "mode": "ast" | "ast+scanner",
    "incomplete": None | {"line", "reason"}}])。incomplete 非空表示退回扫描无法保证扫完该文件（lint 据此以 4 失败）。
    认导入别名、命名空间导入、局部别名（可连锁）、可选链、方括号取值与解构（FU-HM-0711b 的规则口径）；注释、字符串、正则与模板
    文本由解析器排除。工具链不可用或扫描器出错时抛 HM10ToolchainError。"""
    tool = hm10_toolchain()
    payload = json.dumps({"sources": [{"name": name, "text": text} for name, text in sources]}, ensure_ascii=False)
    try:
        proc = subprocess.run([tool["node"], HM10_SCANNER, tool["typescript"]], input=payload.encode("utf-8"),
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=600)
    except (OSError, subprocess.SubprocessError) as e:
        raise HM10ToolchainError("运行 %s 失败：%s" % (tool["node"], e))
    if proc.returncode != 0:
        raise HM10ToolchainError("hm10-scan.js 退出 %d：%s" % (proc.returncode, proc.stderr.decode("utf-8", "replace").strip()))
    try:
        out = json.loads(proc.stdout.decode("utf-8"))
        results = out["results"]
    except (ValueError, KeyError) as e:
        raise HM10ToolchainError("hm10-scan.js 输出无法解析：%s" % e)
    if len(results) != len(sources):
        raise HM10ToolchainError("hm10-scan.js 返回 %d 份结果，应为 %d" % (len(results), len(sources)))
    if any(not isinstance(r, dict) or "incomplete" not in r for r in results):
        raise HM10ToolchainError("hm10-scan.js 的结果缺少 incomplete 字段（扫描器与 lint.py 版本不一致）")
    tool.update(out.get("typescript") or {})
    return tool, results


def lex_scan(sources):
    """HM-LINT-1…9 的词法与导入（FU-HM-0723 第 2 轮修复：不再手写词法）：sources 为 [(文件名, 原始源码)]，一次调用
    `hm10-scan.js --lex`（与 HM-LINT-10 同一条 node + 鸿蒙 SDK ohos-typescript 解析链）。每个 .ets / .ts 返回
    {"code", "navbars": [{"line", "invalid", "hits": [{"line", "what"}]}], "strings": [{"line", "quote", "value"（解码后）}], "imports": [{"line", "kind", "module"（解码后）, "typeOnly",
    "names"}], "diagnostics", "incomplete"}；.json5 返回 {"json", "incomplete"}。incomplete 非空（语法错误、扫描器与语法树不一致）
    → 该文件 lint 以 4 失败；工具链不可用、输出缺失 / 不完整抛 HM10ToolchainError（lint 以 3 失败）。"""
    tool = hm10_toolchain()
    payload = json.dumps({"sources": [{"name": name, "text": text} for name, text in sources]}, ensure_ascii=False)
    try:
        proc = subprocess.run([tool["node"], HM10_SCANNER, tool["typescript"], "--lex"], input=payload.encode("utf-8"),
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=900)
    except (OSError, subprocess.SubprocessError) as e:
        raise HM10ToolchainError("运行 %s 失败：%s" % (tool["node"], e))
    if proc.returncode != 0:
        raise HM10ToolchainError("hm10-scan.js --lex 退出 %d：%s" % (proc.returncode,
                                                                 proc.stderr.decode("utf-8", "replace").strip()))
    try:
        results = json.loads(proc.stdout.decode("utf-8"))["results"]
    except (ValueError, KeyError) as e:
        raise HM10ToolchainError("hm10-scan.js --lex 输出无法解析：%s" % e)
    if len(results) != len(sources):
        raise HM10ToolchainError("hm10-scan.js --lex 返回 %d 份结果，应为 %d" % (len(results), len(sources)))
    for (name, _), r in zip(sources, results):
        if not isinstance(r, dict) or "incomplete" not in r:
            raise HM10ToolchainError("hm10-scan.js --lex 的结果缺少 incomplete 字段（%s）" % name)
        if r["incomplete"] is None:
            want = ("json",) if name.endswith(".json5") else ("code", "strings", "imports", "navbars")
            missing = [k for k in want if k not in r]
            if missing:
                raise HM10ToolchainError("hm10-scan.js --lex 的结果不完整（%s 缺 %s）" % (name, ", ".join(missing)))
    return results


def describe_toolchain(tool):
    return "node %s（%s）+ %s %s（%s%s）" % (
        tool["node"], tool["node_source"], tool.get("name", "typescript"), tool.get("version", "?"), tool["typescript"],
        "，带 ets 编译选项" if tool.get("etsOptions") else "，无 ets 编译选项")


HM10_CASES = [
    # (说明, 源码, 应报的个数)
    ("直接读", "const a = DebugFakeServer.enabled;", 1),
    ("可选链", "const a = DebugFakeServer?.enabled;", 1),
    ("跨行", "const a = DebugFakeServer\n  .enabled;", 1),
    ("导入别名", "import { DebugFakeServer as Fake } from './DebugFakeServer';\nconst a = Fake.enabled;", 1),
    ("多个导入里的别名", "import { DEBUG_FAKE_SERVER_KEY, DebugFakeServer as F } from 'entry/ets/variant/DebugFakeServer';\n"
                  "if (F.enabled) {}", 1),
    ("命名空间导入", "import * as S from './DebugFakeServer';\nconst a = S.DebugFakeServer.enabled;", 1),
    ("局部别名", "const Srv = DebugFakeServer;\nconst a = Srv.enabled;", 1),
    ("方括号取值", "const a = DebugFakeServer['enabled'];", 1),
    ("解构", "const { enabled } = DebugFakeServer;", 1),
    ("模板字符串里的表达式", "const a = `x${DebugFakeServer.enabled ? 1 : 0}`;", 1),
    ("普通字符串（反例）", "const a = 'DebugFakeServer.enabled';", 0),
    ("双引号字符串（反例）", 'log("see DebugFakeServer.enabled");', 0),
    ("模板字符串文本（反例）", "const a = `DebugFakeServer.enabled`;", 0),
    ("行注释（反例）", "// DebugFakeServer.enabled\nconst a = 1;", 0),
    ("块注释（反例）", "/* DebugFakeServer.enabled */ const a = 1;", 0),
    ("mockGate（反例）", "const a = DebugFakeServer.mockGate();", 0),
    ("别的类的 enabled（反例）", "const a = this.enabled; const b = other.enabled; const c = Fake.enabled;", 0),
    ("别名来自别的模块（反例）", "import { DebugFakeServer as Fake } from './Elsewhere';\nconst a = Fake.enabled;", 0),
    ("前缀相近的名字（反例）", "const a = MyDebugFakeServer.enabled; const b = x.DebugFakeServer.enabled;", 0),
    ("组件属性（反例）", "Button('x').enabled(true)", 0),
    # FU-HM-0711b R2-03：评审给出的三例与同类情形
    ("正则字面量（反例）", "const r = /DebugFakeServer.enabled/;", 0),
    ("模板表达式里的块注释（反例）", "const a = `${ /* DebugFakeServer.enabled */ 1 }`;", 0),
    ("模板表达式里字符串含右花括号", "const a = `${ '}' + DebugFakeServer.enabled }`;", 1),
    ("return 之后的正则（反例）", "function f(s: string) { return /DebugFakeServer.enabled/.test(s); }", 0),
    ("字符类里有斜杠的正则（反例）", "const r = /[/]DebugFakeServer.enabled/g;", 0),
    ("除号不是正则", "const a = x / DebugFakeServer.enabled / 2;", 1),
    ("模板表达式里的行注释（反例）", "const a = `${ 1 // DebugFakeServer.enabled\n}`;", 0),
    ("嵌套模板", "const a = `${ `${DebugFakeServer.enabled}` }`;", 1),
    ("模板表达式里的花括号嵌套", "const a = `${ ({ k: 1 }).k + (DebugFakeServer.enabled ? 1 : 0) }`;", 1),
    ("模板表达式结束后的文本（反例）", "const a = `${ '${' } DebugFakeServer.enabled`;", 0),
    ("模板文本里有引号", "const a = `it's ${DebugFakeServer.enabled}`;", 1),
    ("模板字符串键名的方括号取值", "const a = DebugFakeServer[`enabled`];", 1),
    ("字符串里的方括号形式（反例）", "const a = \"DebugFakeServer['enabled']\";", 0),
    # F-HM-29（FU-HM-0711b R3-02）：评审给出的两例与同类情形
    ("if 右括号之后的正则（反例）", "if (ready) /DebugFakeServer.enabled/.test(s);", 0),
    ("后缀 ++ 之后的除号", "const x = count++ / (DebugFakeServer.enabled ? 1 : 2) / 2;", 1),
    ("后缀 -- 之后的除号", "const x = count-- / (DebugFakeServer.enabled ? 1 : 2);", 1),
    ("while 右括号之后的正则（反例）", "while (more()) /DebugFakeServer.enabled/g.exec(s);", 0),
    ("for 右括号之后的正则（反例）", "for (const s of list) /DebugFakeServer.enabled/.test(s);", 0),
    ("with 右括号之后的正则（反例）", "with (o) /DebugFakeServer.enabled/.test(s);", 0),
    ("块结束之后的正则（反例）", "if (a) { b(); }\n/DebugFakeServer.enabled/.test(s);", 0),
    ("函数体结束之后的正则（反例）", "function f() {}\n/DebugFakeServer.enabled/.test(s);", 0),
    ("对象字面量结束之后的除号", "const a = { k: 1 } / DebugFakeServer.enabled / 2;", 1),
    ("普通调用右括号之后的除号", "const a = f(x) / DebugFakeServer.enabled / 2;", 1),
    ("if 条件里调用的右括号之后的除号", "if (f(x) / DebugFakeServer.enabled) {}", 1),
    ("前缀 ++ 之后仍是操作数开头", "const a = ++i / DebugFakeServer.enabled;", 1),
    ("箭头之后的正则（反例）", "const t = (s: string) => /DebugFakeServer.enabled/.test(s);", 0),
    # F-HM-29 第 1 轮修复（R1-02）：评审给出的四例（前两例是真实读取，必须报出；后两例是正则，不得误报）与同类情形
    ("成员名 if 的调用之后的除号", "const x = obj.if(a) / (DebugFakeServer.enabled ? 1 : 2) / 2;", 1),
    ("模板表达式里对象字面量之后的除号", "const x = `${{a: 1} / DebugFakeServer.enabled / 2}`;", 1),
    ("case 标签之后语句块结束的正则（反例）", "switch (a) { case 1: {} /DebugFakeServer.enabled/.test(b); }", 0),
    ("数组返回类型的函数体结束之后的正则（反例）",
     "function f(): number[] { return []; }\n/DebugFakeServer.enabled/.test(s);", 0),
    ("可选链成员名 while 的调用之后的除号", "const x = obj?.while(a) / DebugFakeServer.enabled / 2;", 1),
    ("模板入口直接是正则（反例）", "const x = `${/DebugFakeServer.enabled/.test(s)}`;", 0),
    ("default 标签之后语句块结束的正则（反例）", "switch (a) { default: {} /DebugFakeServer.enabled/.test(b); }", 0),
    ("case 表达式含三元之后的块（反例）", "switch (a) { case b ? 1 : 2: {} /DebugFakeServer.enabled/.test(b); }", 0),
    ("case 里对象字面量之后的除号", "switch (a) { case 1: x = {k: 1} / DebugFakeServer.enabled; }", 1),
    ("泛型返回类型的函数体结束之后的正则（反例）",
     "function f(): Promise<void> { return p; }\n/DebugFakeServer.enabled/.test(s);", 0),
    ("模板表达式里调用之后的除号", "const x = `${f(a) / DebugFakeServer.enabled}`;", 1),
    # F-HM-30（FU-HM-0711c R2-01）：评审给出的两例（比较运算符 > 之后的对象字面量、case 里的 ??）与同类情形
    ("比较运算符之后对象字面量的除号", "const x = a > { k: 1 } / (DebugFakeServer.enabled ? 1 : 2) / 2;", 1),
    ("模板表达式里比较运算符之后对象字面量的除号",
     "const x = `${a > { k: 1 } / (DebugFakeServer.enabled ? 1 : 2) / 2}`;", 1),
    ("case 表达式含 ?? 之后的块（反例）", "switch(a) { case b ?? 1: {} /DebugFakeServer.enabled/.test(s); }", 0),
    ("case 表达式含 ??= 之后的块（反例）", "switch(a) { case (b ??= 1): {} /DebugFakeServer.enabled/.test(s); }", 0),
    ("?? 之后的正则（反例）", "const x = a ?? /DebugFakeServer.enabled/.test(s);", 0),
    ("?? 之后的真实读取", "const x = a ?? b / DebugFakeServer.enabled;", 1),
    ("case 含 ?? 与三元之后的块（反例）",
     "switch (a) { case b ?? (c ? 1 : 2): {} /DebugFakeServer.enabled/.test(s); }", 0),
    ("比较之后再比较对象字面量的除号",
     "for (let i = 0; i < n; i++) {}\nconst x = a > { k: 1 } / DebugFakeServer.enabled;", 1),
    ("if 条件里 < 比较之后 > 对象字面量的除号", "if (a < b) {}\nconst x = c > { k: 1 } / DebugFakeServer.enabled;", 1),
    ("嵌套泛型返回类型的函数体结束之后的正则（反例）",
     "function f(): Map<string, Array<number>> { return m; }\n/DebugFakeServer.enabled/.test(s);", 0),
    ("对象类型泛型返回类型的函数体结束之后的正则（反例）",
     "function f(): Promise<{ a: number }> { return p; }\n/DebugFakeServer.enabled/.test(s);", 0),
    ("泛型类声明体结束之后的正则（反例）",
     "class A<T> extends B<T> { x: T; }\n/DebugFakeServer.enabled/.test(s);", 0),
    ("函数类型泛型返回类型的函数体结束之后的正则（反例）",
     "function f(): Array<() => void> { return []; }\n/DebugFakeServer.enabled/.test(s);", 0),
    (">= 之后对象字面量的除号", "const x = a >= { k: 1 } / DebugFakeServer.enabled;", 1),
    # F-HM-33（FU-HM-0714 R1-01 / R1-02）：改用 TypeScript 解析器后，评审构造例与同类组合（FU-HM-0716）
    ("同一表达式里 < 与 > 比较之后对象字面量的除号",
     "const x = a < b && c > { k: 1 } / (DebugFakeServer.enabled ? 1 : 2) / 2;", 1),
    ("模板表达式里 < 与 > 比较之后对象字面量的除号",
     "const x = `${a < b && c > { k: 1 } / (DebugFakeServer.enabled ? 1 : 2) / 2}`;", 1),
    ("三元分支里 < 与 > 比较之后对象字面量的除号",
     "const x = t ? a < b && c > { k: 1 } / (DebugFakeServer.enabled ? 1 : 2) : 0;", 1),
    ("成员名 if 调用与 < > 比较组合的除号", "const x = obj.if(a < b) && c > { k: 1 } / DebugFakeServer.enabled;", 1),
    ("后缀 ++ 与 < > 比较组合的除号", "const x = i++ < b && c > { k: 1 } / DebugFakeServer.enabled;", 1),
    ("case 表达式含 ?? 与对象字面量之后的块（反例）",
     "switch(a) { case b ?? { k: 1 }: {} /DebugFakeServer.enabled/.test(s); }", 0),
    ("case 表达式含括号里的 ?? 与对象字面量之后的块（反例）",
     "switch(a) { case (b ?? { k: 1 }): {} /DebugFakeServer.enabled/.test(s); }", 0),
    ("case 表达式含 ??= 与对象字面量之后的块（反例）",
     "switch(a) { case (b ??= { k: 1 }): {} /DebugFakeServer.enabled/.test(s); }", 0),
    ("case 表达式含对象字面量与三元之后的块（反例）",
     "switch(a) { case t ? { k: 1 } : { k: 2 }: {} /DebugFakeServer.enabled/.test(s); }", 0),
    ("case 里对象字面量之后读取", "switch(a) { case b ?? { k: 1 }: x = DebugFakeServer.enabled; }", 1),
    ("泛型函数声明之后的正则（反例）",
     "function f<T>(x: T): T { return x; }\n/DebugFakeServer.enabled/.test(s);", 0),
    ("泛型类声明之后的正则（反例）", "class A<T> {}\n/DebugFakeServer.enabled/.test(s);", 0),
    ("泛型调用之后的除号", "const x = f<number>(a) / DebugFakeServer.enabled;", 1),
    ("无分号：换行之后的 / 仍是除号（不插分号）", "const a = b\n/DebugFakeServer.enabled/ 2", 1),
    ("无分号：return 换行之后的正则（反例）", "function f(s: string) { return\n/DebugFakeServer.enabled/.test(s) }", 0),
    ("无分号：换行之后的前缀 ++", "const a = x\n++DebugFakeServer.enabled", 1),
    ("无分号：换行之后的括号是调用", "const a = f\n(DebugFakeServer.enabled)", 1),
    ("无分号：语句块之后换行的正则（反例）", "if (a) {}\n/DebugFakeServer.enabled/.test(s)", 0),
    ("模板表达式里的正则与读取", "const x = `${/DebugFakeServer.enabled/.test(s) && DebugFakeServer.enabled}`;", 1),
    ("括号包住的引用", "const a = (DebugFakeServer).enabled;", 1),
    ("非空断言的引用", "const a = DebugFakeServer!.enabled;", 1),
    ("可选链方括号取值", "const a = DebugFakeServer?.['enabled'];", 1),
    ("改名解构", "const { enabled: on } = DebugFakeServer;", 1),
    ("赋值解构", "let on = false;\n({ enabled: on } = DebugFakeServer);", 1),
    ("命名空间导入的局部别名连锁",
     "import * as S from './DebugFakeServer';\nconst A = S.DebugFakeServer;\nconst B = A;\nconst x = B.enabled;", 1),
    ("ArkTS 组件里的读取",
     "@ComponentV2\nstruct P {\n  build() {\n    Column() {\n      Text(DebugFakeServer.enabled ? 'a' : 'b')\n    }\n  }\n}", 1),
    ("ArkTS 组件里的字符串与正则（反例）",
     "@ComponentV2\nstruct P {\n  @Local s: string = 'DebugFakeServer.enabled';\n  build() {\n    Column() {\n"
     "      Text(/DebugFakeServer.enabled/.test(this.s) ? 'a' : 'b')\n    }\n  }\n}", 0),
    # FU-HM-0716 R1-01：解构右侧剥掉类型断言（as / satisfies / ! / 括号）并认 ?? || &&（右值）三元 逗号 赋值可能返回的
    # 假服务引用；覆盖声明、参数默认值、赋值解构、嵌套与改名、模板内解构（正例均转成 JS 实际执行确认 getter 被调用）
    ('解构右侧 as 类型断言', 'const { enabled } = DebugFakeServer as typeof DebugFakeServer;', 1),
    ('解构右侧 ?? 回退', 'const { enabled } = DebugFakeServer ?? other;', 1),
    ('解构右侧 || 回退', 'const { enabled } = DebugFakeServer || other;', 1),
    ('参数默认值解构右侧 as', 'function f({ enabled }: Fake = DebugFakeServer as Fake) { return enabled; }\nf();', 1),
    ('赋值解构右侧 ??（改名）', 'let e = false;\n({ enabled: e } = DebugFakeServer ?? other);', 1),
    ('改名解构右侧括号里的 as 加非空断言', 'const { enabled: on } = (DebugFakeServer as Fake)!;', 1),
    ('模板表达式里的解构右侧 as', 'const s = `${(() => { const { enabled } = DebugFakeServer as Fake; return enabled; })()}`;', 1),
    ('解构右侧尖括号类型断言', 'const { enabled } = <Fake>DebugFakeServer;', 1),
    ('解构右侧 satisfies', 'const { enabled } = DebugFakeServer satisfies Fake;', 1),
    ('解构右侧 && 的右值', 'const { enabled } = other && DebugFakeServer;', 1),
    ('解构右侧三元的一支', 'const { enabled } = no ? other : DebugFakeServer;', 1),
    ('解构右侧逗号表达式的右值', 'const { enabled } = (0, DebugFakeServer);', 1),
    ('解构右侧 ??= 的右值', 'let v: Fake | null = nil;\nconst { enabled } = (v ??= DebugFakeServer);', 1),
    ('箭头函数参数默认值解构右侧 ??', 'const g = ({ enabled }: Fake = DebugFakeServer ?? nil) => enabled;\ng();', 1),
    ('嵌套赋值解构（改名）', 'let e = false;\n({ a: { enabled: e } } = { a: DebugFakeServer as Fake });', 1),
    ('嵌套声明解构', 'const { a: { enabled } } = { a: DebugFakeServer ?? other };', 1),
    ('嵌套解构默认值 as', 'const { a: { enabled } = DebugFakeServer as Fake } = {};', 1),
    ('嵌套赋值解构默认值 as', 'let e = false;\n({ a: { enabled: e } = DebugFakeServer as Fake } = {});', 1),
    ('简写属性的嵌套解构', 'const { DebugFakeServer: { enabled } } = { DebugFakeServer };', 1),
    ('数组解构里的对象解构', 'const [{ enabled }] = [DebugFakeServer as Fake];', 1),
    ('for…of 解构', 'for (const { enabled } of [DebugFakeServer as Fake]) {}', 1),
    ('计算键名解构右侧 as', "const { ['enabled']: on } = DebugFakeServer as Fake;", 1),
    ('as 断言的局部别名', 'const X = DebugFakeServer as Fake;\nconst a = X.enabled;', 1),
    ('?? 回退的局部别名', 'const X = nil ?? DebugFakeServer;\nconst a = X.enabled;', 1),
    ('as 断言之后点取值', 'const a = (DebugFakeServer as Fake).enabled;', 1),
    ('?? 回退之后方括号取值', "const a = (nil ?? DebugFakeServer)['enabled'];", 1),
    ('解构右侧是无关对象的 as（反例）', 'const { enabled } = other as Fake;', 0),
    ('解构右侧是无关对象的 ??（反例）', 'const { enabled } = other ?? nil;', 0),
    ('解构右侧 && 的左值（反例）', 'const { enabled } = DebugFakeServer && other;', 0),
    ('解构右侧逗号表达式的左值（反例）', 'const { enabled } = (DebugFakeServer, other);', 0),
    ("解构右侧字符串 'DebugFakeServer'（反例）",
     "const { length } = 'DebugFakeServer' as string;\nconst { enabled } = 'DebugFakeServer' as Fake;", 0),
    ('解构别的键（反例）', 'const { mockGate } = DebugFakeServer as Fake;', 0),
    ('嵌套解构取的是别的键（反例）', 'const { a: { enabled } } = { a: other, b: DebugFakeServer };', 0),
    ('数组解构取的是别的下标（反例）', 'const [, { enabled }] = [DebugFakeServer, other];', 0),
    ('调用结果的解构（反例）', 'const { enabled } = h(DebugFakeServer as Fake);', 0),
    ('调用 mockGate 的回退（反例）', 'const { enabled } = DebugFakeServer.mockGate() ?? other;', 0),
    # FU-HM-0716 R2-01：短路赋值 ??= ||= &&= 不赋值时返回左值，左右两侧都算候选；普通 = 只算右值（正例转成 JS 执行确认）
    ('解构右侧 ??= 的左值', 'let X = DebugFakeServer;\nconst { enabled } = X ??= other;', 1),
    ('??= 的左值之后点取值', 'let X = DebugFakeServer;\nconst a = (X ??= other).enabled;', 1),
    ('??= 的左值之后方括号取值', "let X = DebugFakeServer;\nconst a = (X ??= other)['enabled'];", 1),
    ('??= 的左值作局部别名', 'let X = DebugFakeServer;\nconst Y = X ??= other;\nconst a = Y.enabled;', 1),
    ('参数默认值解构右侧 ??= 的左值', 'let X = DebugFakeServer;\nfunction f({ enabled }: Fake = X ??= other) { return enabled; }\nf();', 1),
    ('解构右侧 ||= 的左值', 'let X = DebugFakeServer;\nconst { enabled } = X ||= other;', 1),
    ('||= 的左值之后点取值', 'let X = DebugFakeServer;\nconst a = (X ||= other).enabled;', 1),
    ('||= 的左值之后方括号取值', "let X = DebugFakeServer;\nconst a = (X ||= other)['enabled'];", 1),
    ('||= 的左值作局部别名', 'let X = DebugFakeServer;\nconst Y = X ||= other;\nconst a = Y.enabled;', 1),
    ('参数默认值解构右侧 ||= 的左值', 'let X = DebugFakeServer;\nfunction f({ enabled }: Fake = X ||= other) { return enabled; }\nf();', 1),
    ('解构右侧 &&= 的左值（按同一口径保守多报）', 'let X = DebugFakeServer;\nconst { enabled } = X &&= other;', 1),
    ('解构右侧 ??= 两侧都无关（反例）', 'let Y = other;\nconst { enabled } = Y ??= nil;', 0),
    ('||= 两侧都无关之后点取值（反例）', 'let Y = other;\nconst a = (Y ||= nil).enabled;', 0),
    ('&&= 两侧都无关之后方括号取值（反例）', "let Y = other;\nconst a = (Y &&= other)['enabled'];", 0),
    ('解构右侧普通赋值 = 的左值（反例，只算右值）', 'let X = DebugFakeServer;\nconst { enabled } = (X = other);', 0),
    # 解析出错时退回扫描器 + AST 可用部分（宁可多报，不漏报）
    ("语法错误的文件里的读取（扫描器退回）", "const = ;\nconst a = DebugFakeServer.enabled;", 1, "ast+scanner"),
    ("语法错误的文件里的字符串与正则（扫描器退回，反例）",
     "const = ;\nconst a = 'DebugFakeServer.enabled'; const r = /DebugFakeServer.enabled/;", 0, "ast+scanner"),
    ("语法错误的文件里的方括号与解构（扫描器退回）",
     "const = ;\nconst a = DebugFakeServer['enabled'];\nconst { enabled } = DebugFakeServer;", 2, "ast+scanner"),
    # R3-01：退回扫描不依赖错误 AST 的模板边界，自己配对 ${ 与 }；扫不完全文时判 incomplete（lint 以 4 失败）
    ("模板插值误加分号之后的读取（R3-01 复现）", "const s = `${value;}`;\nconst a = DebugFakeServer.enabled;", 1, "ast+scanner"),
    ("模板插值误加分号之后的方括号、解构与可选链",
     "const s = `${value;}`;\nconst a = DebugFakeServer['enabled'];\nconst { enabled } = DebugFakeServer;\n"
     "const b = DebugFakeServer?.enabled;", 3, "ast+scanner"),
    ("嵌套模板插值误加分号之后的读取", "const s = `a${`b${v;}`;}c`;\nconst a = DebugFakeServer.enabled;", 1, "ast+scanner"),
    ("模板续段之前的插值误加分号", "const s = `${a;}x${b}`;\nconst a = DebugFakeServer.enabled;", 1, "ast+scanner"),
    ("语法错误的文件里插值含对象字面量", "const = ;\nconst s = `${ {k: 1}.k }`;\nconst a = DebugFakeServer.enabled;", 1,
     "ast+scanner"),
    ("语法错误的文件里正常的嵌套模板", "const = ;\nconst s = `${a}`;\nconst t = `b${ `c${d}` }`;\n"
     "const a = DebugFakeServer.enabled;", 1, "ast+scanner"),
    ("语法错误的文件里嵌套模板文本（反例）",
     "const = ;\nconst s = `x ${`DebugFakeServer.enabled ${v}`} DebugFakeServer.enabled`;", 0, "ast+scanner"),
    ("正常的多层嵌套模板（AST）", "const s = `a${`b${ {k: `c${v}`}.k }`}d`;\nconst a = DebugFakeServer.enabled;", 1),
    ("未闭合的反引号（扫不完全文）", "const s = `abc;\nconst a = DebugFakeServer.enabled;", None, "incomplete"),
    ("未闭合的字符串（扫不完全文）", "const s = 'abc; const a = DebugFakeServer.enabled;\n", None, "incomplete"),
    ("未闭合的块注释（扫不完全文）", "const a = 1; /* abc\nconst b = DebugFakeServer.enabled;", None, "incomplete"),
    ("模板插值到文件末尾仍未闭合（扫不完全文）", "const s = `${ {k: 1}.k ;\nconst a = DebugFakeServer.enabled;", None,
     "incomplete"),
    ("未闭合的正则（扫不完全文）", "const = ;\nconst r = /abc\nconst a = DebugFakeServer.enabled;", None, "incomplete"),
    # FU-HM-0723 第 3 项（F-X-07 补充，iOS FU-IOS-0712 R1-02 样例的 ArkTS 版本）：注释 / 字符串记号不改变边界
    ("块注释里的记号之后跟真实读取、行注释里的 */（iOS R1-02 同构）",
     "/* DebugFakeServer.enabled note */\nconst a = DebugFakeServer.enabled;\n// */", 1),
    ("行内块注释之后接读取", "/* note */ const a = DebugFakeServer.enabled;", 1),
    ("字符串里的 /* 与 */ 之间的读取", "const s = '/*';\nconst a = DebugFakeServer.enabled;\nconst t = '*/';", 1),
    ("模板插值里的反引号字符串之后的读取", 'const t = `${"`"}`;\nconst s = "/*";\nconst a = DebugFakeServer.enabled;\n'
     'const z = "*/";', 1),
    ("正则里的引号之后的读取", "const re = /'/;\nconst s = '/*';\nconst a = DebugFakeServer.enabled;\nconst t = '*/';", 1),
]

# R3-01：整条 lint 的退出码（把源码放进临时目录的 entry/src/staging 下跑 main）。复现例只要报出或非零失败二者之一，
# 这里按实现要求更严：复现例必须报出（1），未闭合例必须以 4 失败。
HM10_LINT_CASES = [
    # FU-HM-0723 第 2 轮修复：HM-LINT-1…9 改由解析器给出词法与导入，有语法错误的文件判不了 → 整条 lint 以 4 失败（与「解析器报语法
    # 错误 → 4」同口径）。下面两例原来分别是 1、0（只有 HM-LINT-10 的退回扫描参与），现在更严：4。HM-LINT-10 自己的退回扫描判定仍由
    # 上面 HM10_CASES 的 ast+scanner 用例覆盖（「报出」那一例的 hits 仍为 1）。
    ("模板插值误加分号之后的读取 → 4（语法错误的文件 HM-LINT-1…9 判不了）", "const s = `${value;}`;\nconst a = DebugFakeServer.enabled;", 4),
    ("未闭合的反引号 → 4", "const s = `abc;\nconst a = DebugFakeServer.enabled;", 4),
    ("未闭合的字符串 → 4", "const s = 'abc; const a = DebugFakeServer.enabled;\n", 4),
    ("未闭合的块注释 → 4", "const a = 1; /* abc\nconst b = DebugFakeServer.enabled;", 4),
    ("语法错误但 HM-LINT-10 能扫完的文件没有读取 → 4（HM-LINT-1…9 判不了）", "const = ;\nconst s = `${a}`;", 4),
]

# FU-HM-0718 第 3 项：整条 lint 在一棵目录树上的退出码。(说明, {相对路径: 内容}, 不可列举的子目录, [(符号链接, 指向)], 应有退出码)。
# 不可列举用 chmod 000 造（以 root 运行时列举照样成功，这几例会失败——本机 CI 不以 root 跑）。
HM10_READ = "const a = DebugFakeServer.enabled;\n"
HM10_OK = "const a = 1;\n"
HM10_TREE_CASES = [
    ("一个正常源码 + 一个不可列举的 staging 源码子目录 → 4（不静默跳过子树）",
     {"entry/src/staging/ets/Ok.ets": HM10_OK, "entry/src/staging/ets/hidden/Bad.ets": HM10_READ},
     ["entry/src/staging/ets/hidden"], [], 4),
    ("不可列举的子目录在 HM-LINT-1…9 的范围（common）→ 4",
     {"entry/src/staging/ets/Ok.ets": HM10_OK, "common/core/src/main/ets/Ok.ets": HM10_OK,
      "common/core/src/main/ets/locked/X.ets": HM10_OK},
     ["common/core/src/main/ets/locked"], [], 4),
    ("staging 里的 .js 读取 → 4（其他语言不套 TS 词法）",
     {"entry/src/staging/ets/Ok.ets": HM10_OK, "entry/src/staging/ets/Legacy.js": HM10_READ}, [], [], 4),
    ("staging 里的 .js 不含读取也 → 4（不支持即失败）",
     {"entry/src/staging/ets/Ok.ets": HM10_OK, "entry/src/staging/ets/util.mjs": HM10_OK}, [], [], 4),
    ("staging 里的 .c → 4", {"entry/src/staging/ets/Ok.ets": HM10_OK,
                            "entry/src/staging/cpp/native.c": "int f(void) { return 0; }\n"}, [], [], 4),
    ("staging 里的源码子目录是符号链接 → 4（不跟随）",
     {"entry/src/staging/ets/Ok.ets": HM10_OK, "outside/Bad.ets": HM10_READ}, [],
     [("entry/src/staging/ets/linked", "outside")], 4),
    ("staging 资源 json / json5 / png 与正常源码 → 0",
     {"entry/src/staging/ets/Ok.ets": HM10_OK, "entry/src/staging/resources/base/element/string.json": '{"string": []}\n',
      "entry/src/staging/resources/base/profile/x.json5": "{}\n", "entry/src/staging/resources/base/media/i.png": "png"},
     [], [], 0),
    ("staging/ets/mock 目录里的读取 → 1（HM-LINT-10 不套 SKIP_DIRS）",
     {"entry/src/staging/ets/mock/Fake.ets": HM10_READ}, [], [], 1),
    ("staging 里的 .ts 读取 → 1（.ts 按 TS 解析）", {"entry/src/staging/ets/Plain.ts": HM10_READ}, [], [], 1),
]

# FU-HM-0723 第 3 项（F-X-07 补充，iOS FU-IOS-0712 R1-02 同类）：HM-LINT-1…9 的词法边界（第 2 轮修复起由解析器给出，lex_scan）。
# iOS 样例的 ArkTS 版本：记号在注释 / 字符串 / 模板 / 正则里不得改变边界，真实指令照报（1）；解析器报语法错误一律 4。样例里的「指令」是 @ohos.router 导入（HM-LINT-3）。
LEX_ROUTER = "import router from '@ohos.router';\n"
TW = "features/web/src/main/ets/TrustedWebView.ets"
NAVBAR_PLAIN = "@ComponentV2\nstruct TrustedWebView {\n  @Builder\n  navBar() {\n    %s\n  }\n\n  build() {\n    this.navBar()\n  }\n}\n"
# 末轮窄修 R3-02 / R3-04：TrustedWebView.ets 的样例（navBar() 之前的方法里有 emoji，之后的方法里有 Image——只该检查 navBar 本身）。
NAVBAR_EMOJI_BEFORE = ("@ComponentV2\nstruct TrustedWebView {\n  before(): void {\n    const s: string = '😀😀😀😀😀😀😀😀😀😀😀😀';\n  }\n"
                       "\n  @Builder\n  navBar() {\n    %s\n  }\n\n  @Builder\n  after() {\n    Image('x.png')\n  }\n\n"
                       "  build() {\n    this.navBar()\n  }\n}\n")
LEX_MAIN = "entry/src/main/ets/Lex.ets"


def _lex_case(title, src, want):
    return (title, {"entry/src/staging/ets/Ok.ets": HM10_OK, LEX_MAIN: src}, [], [], want)


LEX_TREE_CASES = [
    _lex_case("块注释里的记号、之后的真实导入、行注释里的 */（iOS R1-02 原样例同构）→ 1",
              "/* import router from '@ohos.router' note */\n" + LEX_ROUTER + "// */\n", 1),
    _lex_case("行内 /* */ 之后接真实导入 → 1", "/* note */ " + LEX_ROUTER, 1),
    _lex_case("字符串里的 /* 与 */ 夹着真实导入 → 1", "const a = '/*';\n" + LEX_ROUTER + "const b = '*/';\n", 1),
    _lex_case("模板插值里的反引号字符串，之后字符串里的 /* */ 夹着真实导入 → 1",
              'const t = `${"`"}`;\nconst s = "/*";\n' + LEX_ROUTER + 'const z = "*/";\n', 1),
    _lex_case("嵌套模板文本里的 /*、插值里的 */ → 1",
              "const t = `a${`/*`}b${'*/'}`;\n" + LEX_ROUTER, 1),
    _lex_case("正则里的引号，之后字符串里的 /* */ 夹着真实导入 → 1",
              "const re = /'/;\nconst s = '/*';\n" + LEX_ROUTER + "const t = '*/';\n", 1),
    _lex_case("正则里的 // 之后同一行的真实导入 → 1",
              "const ok = /^https?:\\/\\//.test(u); " + LEX_ROUTER, 1),
    _lex_case("只在块注释里的导入 → 0", "/* " + LEX_ROUTER.strip() + " */\nconst a = 1;\n", 0),
    _lex_case("除号（a / b / c）不当正则 → 0", "const v = (a + b) / 2 / c;\nconst w = x / y;\n", 0),
    _lex_case("未闭合的块注释 → 4", "const a = 1; /* note\n" + LEX_ROUTER, 4),
    _lex_case("字符串里未转义的换行（未闭合）→ 4", "const a = 'abc;\n" + LEX_ROUTER, 4),
    _lex_case("未闭合的模板 → 4", "const t = `abc;\n" + LEX_ROUTER, 4),
    _lex_case("模板插值到文件末尾仍未闭合 → 4", "const t = `${ {k: 1}.k ;\n" + LEX_ROUTER, 4),
    _lex_case("未闭合的正则 → 4", "const r = /abc\n" + LEX_ROUTER, 4),
    # 第 2 轮修复：手写词法里的「歧义」由解析器按语法决定（合法代码照常判定），下面三例原为 4。
    _lex_case(") 之后的除号由解析器定为除号，字符串里的 /* */ 不影响，真实导入照报 → 1",
              "const v = (a) / '/*' / 2;\n" + LEX_ROUTER + "const w = '*/';\n", 1),
    # 第 1 轮修复 R1-04：上下文关键字（可作变量名）之后的 /——合法除法也不能静默放行（原实现把 of 当正则前关键字、吞掉中文字符串、退出 0）。
    ("变量 of 之后的除号与中文字符串（合法代码，R1-04）→ 1：解析器认出中文字符串",
     {"entry/src/staging/ets/Ok.ets": HM10_OK,
      "features/home/src/main/ets/Of.ets": "const of: number = 8;\nconst n: number = of / '中文'.length / 2;\n"}, [], [], 1),
    _lex_case("for…of 之后的正则（合法代码）→ 0", "for (const x of /a/.exec('b') ?? []) {}\n", 0),
    # 第 2 轮修复 R2-03 / R2-04 / R2-05 的反例（SDK 解析器零诊断的合法代码）：必须报出。
    ("R2-03 非空断言之后的除号与中文字符串 → 1",
     {"entry/src/staging/ets/Ok.ets": HM10_OK,
      "features/home/src/main/ets/Bang.ets": "const value: number = 8;\nconst n: number = value! / '中文'.length / 2;\n"},
     [], [], 1),
    _lex_case("R2-04 type 导入、注释夹在每个记号之间、无空白 from → 1",
              "import/*c*/type/*d*/{ router/*e*/as r }from'@kit.ArkUI';\n", 1),
    _lex_case("R2-04 模块名里的转义（'@ohos.\\u0072outer' 解码后是 @ohos.router）→ 1",
              "import router from '@ohos.\\u0072outer';\n", 1),
    _lex_case("R2-05 行注释之后的 U+2028 行终止符 → 1", "// note\u2028" + LEX_ROUTER, 1),
    _lex_case("R2-05 行注释之后的 U+2029 段终止符 → 1", "// note\u2029" + LEX_ROUTER, 1),
    ("字符串里转义的中文（'\\u4e2d\\u6587' 解码后比较）→ 1",
     {"entry/src/staging/ets/Ok.ets": HM10_OK, "features/home/src/main/ets/Esc.ets": "const s: string = '\\u4e2d\\u6587';\n"},
     [], [], 1),
    _lex_case("export … from 再导出 @ohos.router → 1", "export { default as R } from '@ohos.router';\n", 1),
    ("oh-package.json5 不带引号的键依赖另一个 feature → 1",
     {"entry/src/staging/ets/Ok.ets": HM10_OK,
      "features/home/oh-package.json5": "{ // c\n  name: 'home', dependencies: { search: 'file:../search', }, }\n"},
     [], [], 1),
    _lex_case("属性名 a.of 之后的除号照常 → 0", "const n: number = a.of / 2;\n", 0),
    # 第 1 轮修复 R1-05：注释夹在导入记号之间——删注释保留分隔、导入按记号识别（不依赖特定空白）
    _lex_case("from 与模块名之间的块注释 → 1", "import router from/* separator */'@ohos.router';\n", 1),
    _lex_case("from 之前的块注释 → 1", "import router /* c */from '@ohos.router';\n", 1),
    _lex_case("import 之后的块注释 → 1", "import/* c */router from '@ohos.router';\n", 1),
    _lex_case("只有副作用导入、import 之后的块注释 → 1", "import/* c */'@ohos.router';\n", 1),
    _lex_case("花括号内的块注释（@kit.ArkUI 导入 router）→ 1",
              "import { /* c */ router /* d */ } from '@kit.ArkUI';\n", 1),
    _lex_case("花括号内紧贴 as 的块注释（router/* c */as r）→ 1", "import { router/* c */as r } from '@kit.ArkUI';\n", 1),
    _lex_case("from 与模块名之间没有空白（合法写法）→ 1", "import router from'@ohos.router';\n", 1),
    _lex_case("副作用导入 import 与模块名之间没有空白 → 1", "import'@ohos.router';\n", 1),
    _lex_case("花括号内的行注释与换行 as 别名 → 1", "import {\n  router // c\n  as r } from/*x*/'@kit.ArkUI';\n", 1),
    ("features 里 import 之后的块注释导入另一个 feature → 1",
     {"entry/src/staging/ets/Ok.ets": HM10_OK,
      "features/home/src/main/ets/X.ets": "import { SearchView } from/* c */'search';\nimport/* d */'orders';\n"},
     [], [], 1),
    # 末轮窄修 R3-02：navBar() 之前有非 BMP 字符（emoji）——原来两端位置单位不一致，范围截错漏报 / 误报。
    ("R3-02 emoji 在 navBar() 之前、navBar 里的百分比高度（review 原样例，原实现范围收成空、漏报）→ 1",
     {"entry/src/staging/ets/Ok.ets": HM10_OK,
      TW: "class X { before() { const s = '😀😀😀😀😀😀😀😀😀😀😀😀'; }\nnavBar() { Column().height('100%'); }\nafter(){} }\n"},
     [], [], 1),
    ("R3-02 emoji 在 navBar() 之前、navBar 里的百分比高度（struct 写法）→ 1",
     {"entry/src/staging/ets/Ok.ets": HM10_OK, TW: NAVBAR_EMOJI_BEFORE % "Column() {}.height('100%')"}, [], [], 1),
    ("R3-02 emoji 在 navBar() 之前、navBar 干净、Image 在后面的方法里 → 0",
     {"entry/src/staging/ets/Ok.ets": HM10_OK, TW: NAVBAR_EMOJI_BEFORE % "Column() {}.height(56)"}, [], [], 0),
    # 末轮窄修 R3-04：百分比高度按解码后的参数值判（转义的 % 与数字也算），数值高度不算。
    ("R3-04 .height('100\\u0025')（转义百分号）→ 1",
     {"entry/src/staging/ets/Ok.ets": HM10_OK, TW: NAVBAR_PLAIN % "Column() {}.height('100\\u0025')"}, [], [], 1),
    ("R3-04 .height('\\u0031\\u0030\\u0030%')（转义数字）→ 1",
     {"entry/src/staging/ets/Ok.ets": HM10_OK, TW: NAVBAR_PLAIN % "Column() {}.height('\\u0031\\u0030\\u0030%')"},
     [], [], 1),
    ("R3-04 .height(100)（数值高度）与 .height('100')（不是百分比）→ 0",
     {"entry/src/staging/ets/Ok.ets": HM10_OK, TW: NAVBAR_PLAIN % "Column() {}.height(100).width('100')"}, [], [], 0),
    # 末轮窄修 R3-03：动态导入 / require 的模块名按可静态确定的值折叠；确定不了 → 4。
    _lex_case("R3-03 import('@ohos.' + 'router') → 1", "const m = import('@ohos.' + 'router');\n", 1),
    _lex_case("R3-03 import(('@ohos.router')) → 1", "const m = import(('@ohos.router'));\n", 1),
    _lex_case("R3-03 常量插值模板 import(`@ohos.${P}`) → 1",
              "const P: string = 'rou' + 'ter';\nconst m = import(`@ohos.${P}`);\n", 1),
    _lex_case("R3-03 require('@ohos.' + 'router') → 1", "const m = require('@ohos.' + 'router');\n", 1),
    ("R3-03 features/home 里 import('sea' + 'rch') → 1（HM-LINT-5）",
     {"entry/src/staging/ets/Ok.ets": HM10_OK, "features/home/src/main/ets/Dyn.ets": "const m = import('sea' + 'rch');\n"},
     [], [], 1),
    _lex_case("R3-03 模块名是变量（确定不了）→ 4", "function f(name: string) { return import(name); }\n", 4),
    # 末轮窄修二 RC-02：同名的其他绑定遮蔽外层安全的 const——不按名字误取外层值，按确定不了 → 4。
    # 末轮窄修三 RC-03：navBar 的高度参数用到同名绑定冲突的常量——不跳过，以 4 失败；对照：单一 const '100%' 照报，数值常量不报。
    ("RC-03 百分比常量 + 无关的同名参数，navBar 里 .height(H) → 4",
     {"entry/src/staging/ets/Ok.ets": HM10_OK,
      TW: "const H: string = '100%';\nfunction f(H: string) { return H; }\n" + NAVBAR_PLAIN % "Column() {}.height(H)"}, [], [], 4),
    ("RC-03 单一 const H = '100%'，navBar 里 .height(H) → 1（HM-LINT-9）",
     {"entry/src/staging/ets/Ok.ets": HM10_OK, TW: "const H: string = '100%';\n" + NAVBAR_PLAIN % "Column() {}.height(H)"},
     [], [], 1),
    ("RC-03 数值高度常量 const H = 56，navBar 里 .height(H) → 0",
     {"entry/src/staging/ets/Ok.ets": HM10_OK, TW: "const H: number = 56;\n" + NAVBAR_PLAIN % "Column() {}.height(H)"},
     [], [], 0),
    ("RC-03 属性取值高度 .height(CouliInteraction.minTouchTarget) → 0（与生产写法一致，不在不确定之列）",
     {"entry/src/staging/ets/Ok.ets": HM10_OK, TW: NAVBAR_PLAIN % "Column() {}.height(CouliInteraction.minTouchTarget)"},
     [], [], 0),
    _lex_case("RC-02 参数 P 遮蔽外层 const P='safe'，import(P) → 4",
              "const P: string = 'safe';\nfunction f(P: string) { return import(P); }\nf('@ohos.router');\n", 4),
    _lex_case("RC-02 参数 P 遮蔽，require(P) → 4",
              "const P: string = 'safe';\nfunction f(P: string) { return require(P); }\nf('@ohos.router');\n", 4),
    _lex_case("RC-02 块内 let P 遮蔽，import(P) → 4",
              "const P: string = 'safe';\nfunction f() {\n  let P: string = '@ohos.router';\n  return import(P);\n}\n", 4),
    _lex_case("RC-02 解构出的同名绑定遮蔽，import(P) → 4",
              "const P: string = 'safe';\nfunction f(o: Record<string, string>) {\n  const { P } = o;\n  return import(P);\n}\n", 4),
    ("RC-02 features/home 里参数遮蔽、调用方传 'search' → 4（不按外层安全值放行）",
     {"entry/src/staging/ets/Ok.ets": HM10_OK, "features/home/src/main/ets/Dyn.ets":
      "const M: string = './local';\nfunction load(M: string) { return import(M); }\nload('search');\n"}, [], [], 4),
    ("RC-02 对照：features/home 里只声明一次的 const M = 'search'，import(M) → 1（HM-LINT-5）",
     {"entry/src/staging/ets/Ok.ets": HM10_OK, "features/home/src/main/ets/Dyn.ets":
      "const M: string = 'sea' + 'rch';\nconst m = import(M);\n"}, [], [], 1),
    ("features 里模板文本的中文仍按 HM-LINT-1 报 → 1",
     {"entry/src/staging/ets/Ok.ets": HM10_OK, "features/home/src/main/ets/T.ets": "const t = `中文${x}`;\n"}, [], [], 1),
    ("oh-package.json5 未闭合的块注释 → 4",
     {"entry/src/staging/ets/Ok.ets": HM10_OK, "features/home/oh-package.json5": '{ /* x\n "dependencies": {} }\n'},
     [], [], 4),
]


def run_tree_case(files, unreadable, links):
    """在临时目录里搭一棵树跑整条 lint，返回退出码（跑完恢复权限再删）。"""
    import tempfile
    with tempfile.TemporaryDirectory(prefix="hm10-tree-") as tmp:
        for rel, text in files.items():
            path = os.path.join(tmp, *rel.split("/"))
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "w", encoding="utf-8") as f:
                f.write(text)
        for rel, target in links:
            os.symlink(os.path.join(tmp, *target.split("/")), os.path.join(tmp, *rel.split("/")))
        locked = [os.path.join(tmp, *rel.split("/")) for rel in unreadable]
        try:
            for path in locked:
                os.chmod(path, 0)
            return main(["lint.py", "--root", tmp])
        finally:
            for path in locked:
                os.chmod(path, 0o755)


def self_test_hm10():
    """HM-LINT-10 正反例：(说明, 源码, 应报个数[, 应有的判定方式])。没给判定方式的用例必须由 AST 完整解析（语法诊断为 0）；
    带 "ast+scanner" 的用例故意含语法错误，验证扫描器退回路径。"""
    try:
        tool, results = fake_flag_scan([("Case%d.ets" % k, case[1]) for k, case in enumerate(HM10_CASES)])
    except HM10ToolchainError as e:
        print("HM-LINT-10 自测：扫描器不可用：%s" % e, file=sys.stderr)
        return 2
    print("HM-LINT-10 扫描器：" + describe_toolchain(tool))
    failed = 0
    for case, res in zip(HM10_CASES, results):
        title, want = case[0], case[2]
        want_mode = case[3] if len(case) > 3 else "ast"
        got = len(res["hits"])
        if want_mode == "incomplete":
            # 扫不完全文：必须由扫描器退回路径判出 incomplete（lint 据此以 4 失败），报几处不计。
            ok = res["mode"] == "ast+scanner" and bool(res["incomplete"])
            print("  %s %s：应判扫不完全文，实际 %s（%s，语法诊断 %d，实报 %d）"
                  % ("PASS" if ok else "FAIL", title, res["incomplete"], res["mode"], res["diagnostics"], got))
        else:
            ok = got == want and res["mode"] == want_mode and not res["incomplete"]
            print("  %s %s：应报 %d，实报 %d（%s，语法诊断 %d%s）"
                  % ("PASS" if ok else "FAIL", title, want, got, res["mode"], res["diagnostics"],
                     "，扫不完全文 %s" % res["incomplete"] if res["incomplete"] else ""))
        failed += 0 if ok else 1
    import tempfile
    for title, src, want_exit in HM10_LINT_CASES:
        with tempfile.TemporaryDirectory(prefix="hm10-selftest-") as tmp:
            staging = os.path.join(tmp, "entry", "src", "staging")
            os.makedirs(staging)
            with open(os.path.join(staging, "Case.ets"), "w", encoding="utf-8") as f:
                f.write(src)
            got_exit = main(["lint.py", "--root", tmp])
        ok = got_exit == want_exit
        failed += 0 if ok else 1
        print("  %s lint 退出码：%s：应为 %d，实为 %d" % ("PASS" if ok else "FAIL", title, want_exit, got_exit))
    for title, files, unreadable, links, want_exit in HM10_TREE_CASES:
        got_exit = run_tree_case(files, unreadable, links)
        ok = got_exit == want_exit
        failed += 0 if ok else 1
        print("  %s lint 目录树：%s：应为 %d，实为 %d" % ("PASS" if ok else "FAIL", title, want_exit, got_exit))
    for title, files, unreadable, links, want_exit in LEX_TREE_CASES:
        got_exit = run_tree_case(files, unreadable, links)
        ok = got_exit == want_exit
        failed += 0 if ok else 1
        print("  %s lint 词法边界：%s：应为 %d，实为 %d" % ("PASS" if ok else "FAIL", title, want_exit, got_exit))
    total = len(HM10_CASES) + len(HM10_LINT_CASES) + len(HM10_TREE_CASES) + len(LEX_TREE_CASES)
    print("HM-LINT-10 自测：%d 例（扫描 %d 例 + lint 退出码 %d 例 + 目录树 %d 例 + 词法边界 %d 例），%d 例失败"
          % (total, len(HM10_CASES), len(HM10_LINT_CASES), len(HM10_TREE_CASES), len(LEX_TREE_CASES), failed))
    return 1 if failed else 0


def ets_files(root, incomplete):
    """HM-LINT-1…9 的扫描范围：SCAN_DIRS 下的 .ets / .ts（D10-788 口径）：
    ① 源码集 <模块>/src/<集>/ 内部不按 SKIP_DIRS 剪枝——集内名为 mock / build / oh_modules / .hvigor / ohosTest 等的子目录照扫
       （与 HM-LINT-10「范围内不套 SKIP_DIRS」同口径）；
    ② <集> 为 TEST_SOURCE_SETS（src/ohosTest、src/mock：Hypium 测试与本地测试 mock 源码集）时整集跳过；src/test 等其他集照扫；
    ③ 源码集之外（模块根下的 build / oh_modules / node_modules / .hvigor / .preview / .test 等生成与依赖目录）仍按 SKIP_DIRS 跳过。
    不跟随符号链接（os.walk 默认）。FU-HM-0718 第 3 项 ①：某个子目录无法列举时 os.walk 默认静默跳过整棵子树——现在经 onerror
    记进 incomplete（lint 以 4 退出），不再当成扫完。"""
    def walk_failed(err):
        incomplete.append("%s: 扫描目录无法列举（%s），该子树没有扫到，无法保证扫完"
                          % (os.path.relpath(err.filename or root, root), err.strerror or err))

    for top in SCAN_DIRS:
        base = os.path.join(root, top)
        try:
            os.lstat(base)
        except FileNotFoundError:
            continue
        except OSError as e:
            incomplete.append("%s: 扫描目录无法查询（%s），无法保证扫完" % (top, e.strerror or e))
            continue
        for dirpath, dirnames, names in os.walk(base, onerror=walk_failed):
            parts = os.path.relpath(dirpath, root).replace(os.sep, "/").split("/")
            if "src" in parts[:-1]:
                pass  # 源码集 <模块>/src/<集>/ 内部：不剪枝
            elif parts[-1] == "src":
                dirnames[:] = [d for d in dirnames if d not in TEST_SOURCE_SETS]  # 测试源码集整集跳过
            else:
                dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]  # 源码集之外：生成 / 依赖目录跳过
            for name in names:
                if name.endswith(".ets") or name.endswith(".ts"):
                    yield os.path.join(dirpath, name)


def hm10_scope_files(root, incomplete):
    """HM-LINT-10 范围（entry/src/staging）里要交给解析器的源码文件（FU-HM-0718 第 3 项）。逐层用 scandir 显式列举，不套
    SKIP_DIRS（staging 下的 mock / build 目录同样是会进 Debug / Staging 制品的源码），也不跟随符号链接。以下情形记进 incomplete
    （lint 以 4 退出），不静默跳过：范围目录或其中任一子目录无法列举；某个条目无法确认类型；符号链接、特殊文件；
    不支持的文件类型（只认 .ets / .ts 源码与资源数据文件，.js / .c 等其他语言不套 TS 词法）。范围目录明确不存在时没有要查的文件。"""
    base = os.path.join(root, *HM10_SCOPE.split("/"))

    def fail(path, why):
        incomplete.append("%s: HM-LINT-10 %s，无法保证扫完" % (os.path.relpath(path, root), why))

    try:
        os.lstat(base)
    except FileNotFoundError:
        return []
    except OSError as e:
        fail(base, "范围目录无法查询（%s）" % (e.strerror or e))
        return []
    out = []
    stack = [base]
    while stack:
        directory = stack.pop()
        try:
            with os.scandir(directory) as it:
                entries = sorted(it, key=lambda entry: entry.name)
        except OSError as e:
            fail(directory, "目录无法列举（%s），该子树没有扫到" % (e.strerror or e))
            continue
        for entry in entries:
            try:
                link = entry.is_symlink()
                is_dir = entry.is_dir(follow_symlinks=False)
                is_file = entry.is_file(follow_symlinks=False)
            except OSError as e:
                fail(entry.path, "无法确认条目类型（%s）" % (e.strerror or e))
                continue
            if link:
                fail(entry.path, "是符号链接（不跟随；按不支持处理）")
            elif is_dir:
                stack.append(entry.path)
            elif not is_file:
                fail(entry.path, "不是普通文件（按不支持处理）")
            elif entry.name.endswith(HM10_SOURCE_SUFFIXES):
                out.append(entry.path)
            elif entry.name.lower().endswith(HM10_DATA_SUFFIXES) or entry.name in HM10_IGNORED_NAMES:
                continue
            else:
                fail(entry.path, "是不支持的文件类型（只认 .ets / .ts 源码与资源数据文件；其他语言不套 TS 词法）")
    return sorted(out)


def read_source(path, root, incomplete):
    """读源码；读不出（权限、I/O、不是 UTF-8）记进 incomplete 并返回 None（FU-HM-0718：不以 Python 崩溃的 1 冒充「有违反」）。"""
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except (OSError, UnicodeDecodeError) as e:
        incomplete.append("%s: 源码文件读不出（%s），无法保证扫完" % (os.path.relpath(path, root), e))
        return None


def line_of(code, pos):
    return code.count("\n", 0, pos) + 1


class G1ScanError(Exception):
    """G1 检测器无法可靠切分某个文件（括号无法配对、与解析器给出的花括号不一致）：按 exit 4 处理，不猜。"""


_G1_REGEX_PREV = set("(,=:[!&|?{};+-*%<>~^")
_G1_REGEX_KEYWORDS = {"return", "typeof", "case", "do", "else", "in", "of", "new", "delete", "void", "throw", "yield", "await"}
_G1_NUMBER_RE = re.compile(r"0[xX][0-9A-Fa-f_]+n?|0[bB][01_]+n?|0[oO][0-7_]+n?|(?:\d[\d_]*(?:\.[\d_]*)?|\.\d[\d_]*)(?:[eE][+-]?\d+)?n?")


def _g1_tokens(code):
    """把解析器给出的代码（注释已换成空格，字符串 / 模板 / 正则原样）切成 (kind, text, pos)；kind：id / num / p / str / re（后两者 text 为空）。"""
    toks = []
    stack = []  # "{" 或 "${"
    i = 0
    n = len(code)

    def postfix_bang():
        """toks 末尾的 ! 是后缀非空断言：同一行紧跟在操作数后面（标识符、字面量、] 或调用的 )；关键字和 if (…) 的 ) 不是操作数）。"""
        j = len(toks) - 1
        while j > 0 and toks[j - 1][:2] == ("p", "!"):
            j -= 1
        if j == 0 or "\n" in code[toks[j - 1][2]:toks[j][2]]:
            return False
        k, t, _ = toks[j - 1]
        if k in ("num", "str"):
            return True
        if k == "id":
            return t not in _G1_REGEX_KEYWORDS or (j > 1 and toks[j - 2][:2] == ("p", "."))
        if k != "p" or t not in ")]":
            return False
        if t == "]":
            return True
        depth = 0
        for m in range(j - 1, -1, -1):
            if toks[m][0] == "p" and toks[m][1] in "()":
                depth += 1 if toks[m][1] == ")" else -1
                if depth == 0:
                    return not (m > 0 and toks[m - 1][0] == "id" and toks[m - 1][1] in ("if", "while", "for", "with"))
        return False

    def regex_allowed():
        if not toks:
            return True
        k, t, pos = toks[-1]
        before = toks[-2] if len(toks) > 1 else None
        if k == "p":
            # 后缀 ++ / -- 之后只能是除号（i++ / n）
            if t in "+-" and before is not None and before[:2] == ("p", t) and before[2] == pos - 1:
                return False
            # 后缀非空断言 x! / n 之后是除号；前缀取反 !/re/ 之后仍可以是正则（评审 r1 S2-1）
            if t == "!" and postfix_bang():
                return False
            return t in _G1_REGEX_PREV
        # a.of / 2：属性名不是关键字
        return k == "id" and t in _G1_REGEX_KEYWORDS and not (before is not None and before[:2] == ("p", "."))

    def read_template(i):
        while i < n:
            c = code[i]
            if c == "\\":
                i += 2
            elif c == "`":
                return i + 1, False
            elif c == "$" and i + 1 < n and code[i + 1] == "{":
                return i + 2, True
            else:
                i += 1
        raise G1ScanError("模板字面量未闭合")

    while i < n:
        c = code[i]
        if c.isspace() or c == "\ufeff":
            i += 1
        elif c in "'\"`" and not G1_SKIP_STRINGS:
            i += 1
        elif c in "'\"":
            j = i + 1
            while j < n and code[j] != c:
                if code[j] == "\n":
                    raise G1ScanError("字符串字面量未闭合")
                j += 2 if code[j] == "\\" else 1
            if j >= n:
                raise G1ScanError("字符串字面量未闭合")
            toks.append(("str", "", i))
            i = j + 1
        elif c == "`" or (c == "}" and stack and stack[-1] == "${"):
            if c == "}":
                stack.pop()
            toks.append(("str", "", i))
            i, opened = read_template(i + 1)
            if opened:
                stack.append("${")
        elif c.isdigit() or (c == "." and i + 1 < n and code[i + 1].isdigit()):
            m = _G1_NUMBER_RE.match(code, i)
            toks.append(("num", m.group(0), i))
            i = m.end()
        elif c.isalpha() or c in "_$" or ord(c) > 127:
            j = i + 1
            while j < n and (code[j].isalnum() or code[j] in "_$" or (ord(code[j]) > 127 and not code[j].isspace())):
                j += 1
            toks.append(("id", code[i:j], i))
            i = j
        elif c == "/" and regex_allowed():
            j = i + 1
            in_class = False
            while j < n and (code[j] != "/" or in_class):
                if code[j] == "\n":
                    raise G1ScanError("正则字面量未闭合")
                if code[j] == "\\":
                    j += 1
                elif code[j] == "[":
                    in_class = True
                elif code[j] == "]":
                    in_class = False
                j += 1
            j += 1
            while j < n and (code[j].isalnum() or code[j] == "_"):
                j += 1
            toks.append(("re", "", i))
            i = j
        else:
            if c == "{":
                stack.append("{")
            elif c == "}" and stack:
                stack.pop()
            toks.append(("p", c, i))
            i += 1
    if stack:
        raise G1ScanError("括号或模板插值无法配对")
    return toks


def _g1_check_braces(code, toks, braces):
    """与解析器给出的代码花括号逐个核对（解析器的位置是 UTF-16 下标）：记号切分错了（如把正则当除号）就不猜，以 4 失败。"""
    astral = [i for i, c in enumerate(code) if ord(c) > 0xFFFF]
    mine = [[pos + bisect.bisect_left(astral, pos), t] for k, t, pos in toks if k == "p" and t in "{}"]
    if mine != [list(b) for b in braces]:
        raise G1ScanError("记号切分与解析器给出的花括号不一致")


def _g1_match(toks):
    pairs = {")": "(", "]": "[", "}": "{"}
    match = {}
    stack = []
    for i, (k, t, _) in enumerate(toks):
        if k != "p":
            continue
        if t in "([{":
            stack.append(i)
        elif t in ")]}":
            if not stack or toks[stack[-1]][1] != pairs[t]:
                raise G1ScanError("括号无法配对")
            j = stack.pop()
            match[i] = j
            match[j] = i
    if stack:
        raise G1ScanError("括号无法配对")
    return match


def _g1_is(toks, i, kind, text):
    return 0 <= i < len(toks) and toks[i][0] == kind and toks[i][1] == text


def _g1_is_call(toks, i):
    """toks[i] 是直接调用的名字：后面跟 ( 、前面不是 . 或 new（成员调用与 new 不是组件头）。"""
    return (toks[i][0] == "id" and _g1_is(toks, i + 1, "p", "(") and not _g1_is(toks, i - 1, "p", ".")
            and not _g1_is(toks, i - 1, "id", "new"))


def _g1_chains(toks, match):
    """每个组件头一条记录：(头下标, 尾随闭包 (开, 闭) 或 None, 属性链 [(属性名, 名字下标, 开括号, 闭括号)])。"""
    chains = []
    for i, (_, t, _pos) in enumerate(toks):
        if t in G1_NOT_HEAD or not _g1_is_call(toks, i):
            continue
        j = match[i + 1] + 1
        body = None
        if _g1_is(toks, j, "p", "{"):
            body = (j, match[j])
            j = match[j] + 1
        attrs = []
        while _g1_is(toks, j, "p", ".") and j + 2 < len(toks) and toks[j + 1][0] == "id" and _g1_is(toks, j + 2, "p", "("):
            attrs.append((toks[j + 1][1], j + 1, j + 2, match[j + 2]))
            j = match[j + 2] + 1
        chains.append((i, body, attrs))
    return chains


def _g1_builders(toks, match):
    """同文件的 @Builder：{名字: [(函数体开, 闭)]}（方法与全局函数都算）。"""
    out = {}
    for i in range(len(toks) - 1):
        if not (_g1_is(toks, i, "p", "@") and _g1_is(toks, i + 1, "id", "Builder")):
            continue
        j = i + 2
        while j < len(toks) and toks[j][0] == "id" and toks[j][1] in G1_BUILDER_MODIFIERS:
            j += 1
        if j >= len(toks) or toks[j][0] != "id" or not _g1_is(toks, j + 1, "p", "("):
            continue
        k = match[j + 1] + 1
        while k < len(toks) and not (toks[k][0] == "p" and toks[k][1] in "{;("):
            k += 1
        if _g1_is(toks, k, "p", "{"):
            out.setdefault(toks[j][1], []).append((k, match[k]))
    return out


def _g1_is_role_control(name, role):
    return name in G1_ROLE_CONTROLS[role] or (role == "TAB_BAR" and "SegmentButton" in name)


def _g1_has_control(toks, lo, hi, role):
    return any(_g1_is_call(toks, i) and _g1_is_role_control(toks[i][1], role) for i in range(lo, hi))


def _g1_role_legal(toks, chain, role, builders):
    """组件本身是对应系统件，或子树 {…} 里有；子树里调了同文件 @Builder 就展开一层再判（只一层）。"""
    head, body, _ = chain
    if _g1_is_role_control(toks[head][1], role):
        return True
    if body is None:
        return False
    if _g1_has_control(toks, body[0], body[1], role):
        return True
    for i in range(body[0], body[1]):
        if toks[i][0] != "id" or toks[i][1] not in builders or not _g1_is(toks, i + 1, "p", "("):
            continue
        if _g1_is(toks, i - 1, "p", ".") and not _g1_is(toks, i - 2, "id", "this"):
            continue
        if any(_g1_has_control(toks, lo, hi, role) for lo, hi in builders[toks[i][1]]):
            return True
    return False


def _g1_roles(toks, op, cl):
    """.accessibilityRole(…) 参数里出现的受管角色（条件表达式的任一分支都算）。"""
    roles = []
    for i in range(op + 1, cl - 2):
        if (_g1_is(toks, i, "id", "AccessibilityRoleType") and not _g1_is(toks, i - 1, "p", ".") and _g1_is(toks, i + 1, "p", ".")
                and toks[i + 2][0] == "id" and toks[i + 2][1] in G1_ROLE_CONTROLS and toks[i + 2][1] not in roles):
            roles.append(toks[i + 2][1])
    return roles


def _g1_hides_title_bar(toks, match, op, cl):
    """第一个参数不是字面量 false 就算隐藏（变量、表达式也算，防止绕开）。"""
    j = op + 1
    while j < cl and not _g1_is(toks, j, "p", ","):
        j = match[j] + 1 if toks[j][0] == "p" and toks[j][1] in "([{" else j + 1
    return not (j == op + 2 and _g1_is(toks, op + 1, "id", "false"))


def g1_rules_for(rel):
    """这个相对路径要查哪些 G1 规则（空 = 不在范围内）。只看 .ets，与 LINT-STYLE 同口径。"""
    if not rel.endswith(".ets"):
        return ()
    if G1_PAGE_SCOPE_RE.match(rel):
        return G1_DETECTORS
    if G1_LIBRARY_SCOPE and rel.startswith(G1_LIBRARY_SCOPE):
        return (G1_EDGE,)
    return ()


def g1_scan(code, braces, rules):
    """四个 G1 检测器：code 是解析器去掉注释后的代码，braces 是解析器给出的代码花括号；返回按行排序的 [(规则, 行, 说明)]，
    每条规则的行号：S1 = .accessibilityRole(、S2 = .onClick(、S3 = EdgeEffect.None、S4 = .hideTitleBar( 所在行。切分不可靠抛 G1ScanError。"""
    toks = _g1_tokens(code)
    if G1_BRACE_CROSSCHECK and braces is not None:
        _g1_check_braces(code, toks, braces)
    match = _g1_match(toks)
    builders = _g1_builders(toks, match)
    hits = []
    for chain in _g1_chains(toks, match):
        head = toks[chain[0]][1]
        for attr, name_at, op, cl in chain[2]:
            line = line_of(code, toks[name_at][2])
            if attr == "accessibilityRole" and G1_SELF_DRAWN in rules and (G1_ROLE_HEADS is None or head in G1_ROLE_HEADS):
                bad = [r for r in _g1_roles(toks, op, cl) if not _g1_role_legal(toks, chain, r, builders)]
                if bad:
                    hits.append((G1_SELF_DRAWN, line, "%s 上的读屏角色 %s 没有对应的系统件；改用系统控件或组件库的薄封装（D10-827 ③）"
                                 % (head, " / ".join(bad))))
            elif (attr == "onClick" and G1_CLICK in rules and head in G1_CLICK_HEADS
                  and not any(a[0] in G1_CLICK_FEEDBACK for a in chain[2])):
                hits.append((G1_CLICK, line, "%s 上的 onClick 没有按压反馈；加 stateStyles / clickEffect 或改用 Button / ListItem（D10-827 ③）" % head))
            elif attr == "hideTitleBar" and G1_TITLE in rules and head in G1_TITLE_HEADS and _g1_hides_title_bar(toks, match, op, cl):
                hits.append((G1_TITLE, line, "NavDestination 隐藏了系统标题栏；用系统标题栏（D10-901 ②）"))
    if G1_EDGE in rules:
        for i in range(len(toks) - 2):
            if (_g1_is(toks, i, "id", "EdgeEffect") and not _g1_is(toks, i - 1, "p", ".") and _g1_is(toks, i + 1, "p", ".")
                    and _g1_is(toks, i + 2, "id", "None")):
                hits.append((G1_EDGE, line_of(code, toks[i][2]), "EdgeEffect.None 关掉了系统回弹；用默认 Spring，确需关闭写豁免注释并给理由（D10-901 ②）"))
    return sorted(hits, key=lambda h: (h[1], h[0]))


def lint(root, warnings=None):
    problems = []

    def report(rule, path, line, msg):
        problems.append("%s:%d: %s %s" % (os.path.relpath(path, root), line, rule, msg))

    # HM-LINT-10：entry/src/staging 下除 DebugFakeServer.ets 外的文件，一次交给 TypeScript 解析器（F-HM-33）。
    # 范围单独显式列举（FU-HM-0718 第 3 项）：列举失败、不支持的文件都进 incomplete（exit 4）。
    hm10_incomplete = []
    hm10_files = []
    for path in hm10_scope_files(root, hm10_incomplete):
        rel = os.path.relpath(path, root).replace(os.sep, "/")
        if rel != FAKE_FLAG_OWNER:
            text = read_source(path, root, hm10_incomplete)
            if text is not None:
                hm10_files.append((path, text))
    hm10_hits = {}
    hm10_toolchain()  # 没有要查的文件也先确认工具链可用：找不到就失败，不因目录里碰巧没有 staging 源码而放行
    if hm10_files:
        _, results = fake_flag_scan([(os.path.basename(p), text) for p, text in hm10_files])
        for (p, _), res in zip(hm10_files, results):
            hm10_hits[p] = res["hits"]
            if res["incomplete"]:
                # R3-01：未闭合记号吞掉了其后的源码，判不了有没有读取 → 该文件判失败（fail-closed），不只打印提示。
                hm10_incomplete.append("%s:%d: HM-LINT-10 有 %d 处语法诊断，退回扫描遇到%s，无法保证扫完全文；先修好语法错误"
                                       % (os.path.relpath(p, root), res["incomplete"]["line"], res["diagnostics"],
                                          res["incomplete"]["reason"]))
            elif res["diagnostics"]:
                print("lint.py：HM-LINT-10 提示：%s 有 %d 处语法诊断，按扫描器 + AST 可用部分判定"
                      % (os.path.relpath(p, root), res["diagnostics"]), file=sys.stderr)
    # 命中按 HM-LINT-10 自己的范围报（FU-HM-0718：不经 ets_files，SKIP_DIRS 里的 mock 等目录也报）。
    for path, _ in hm10_files:
        for h in hm10_hits.get(path, []):
            report("HM-LINT-10", path, h["line"],
                   "调试替身直接读了 DebugFakeServer.enabled；改用 DebugFakeServer.mockGate（含当前环境 MOCK_DATA 闸门，F-X-02）")

    # FU-HM-0723 第 2 轮修复：注释 / 字符串 / 正则 / 导入一律由 TypeScript 解析器决定（lex_scan → hm10-scan.js --lex），一次调用。
    sources = []
    for path in ets_files(root, hm10_incomplete):
        src = read_source(path, root, hm10_incomplete)
        if src is not None:
            sources.append((path, src))
    pkgs = []
    for feature in FEATURES:
        pkg = os.path.join(root, "features", feature, "oh-package.json5")
        if os.path.isfile(pkg):
            src = read_source(pkg, root, hm10_incomplete)
            if src is not None:
                pkgs.append((feature, pkg, src))
    lexed = lex_scan([(p, t) for p, t in sources] + [(p, t) for _, p, t in pkgs]) if (sources or pkgs) else []

    for (path, _), res in zip(sources, lexed):
        rel = os.path.relpath(path, root).replace(os.sep, "/")
        if res["incomplete"]:
            # 解析器报语法错误（或扫描器与语法树不一致）：这个文件判不了，lint 以 4 失败，不猜。
            hm10_incomplete.append("%s:%d: %s，无法保证扫完全文" % (rel, res["incomplete"]["line"], res["incomplete"]["reason"]))
            continue
        code = res["code"]
        strings = [(x["line"], x["quote"], x["value"]) for x in res["strings"]]
        imports = res["imports"]
        in_feature = rel.startswith("features/")
        # 末轮窄修 R3-03：import() / require() 的模块名折叠后仍确定不了（变量、函数调用等）——判不了它是不是禁用模块，lint 以 4 失败。
        for imp in imports:
            if imp.get("unresolved"):
                hm10_incomplete.append("%s:%d: 动态导入的模块名无法静态确定（%s），无法检查 HM-LINT-3 / 5" % (rel, imp["line"], imp["kind"]))

        if in_feature:
            # 字符串按解码后的值比较（'\u4e2d' 这样的转义也算中文）。
            for line, _, content in strings:
                if CJK.search(content):
                    report("HM-LINT-1", path, line, "features/ 的字符串字面量含中文，文案经字典取键（BR-TEXT-12）")

        for m in V1_RE.finditer(code):
            report("HM-LINT-2", path, line_of(code, m.start()), "V1 装饰器 @%s；只用状态管理 V2" % m.group(1))

        # HM-LINT-3：按解析器给出的导入声明（模块名解码后比较；含 type 导入、副作用导入、export … from、import()、require()、
        # import("…") 类型）。鸿蒙 SDK 解析器会把 @kit.ArkUI 的命名导入展开成底层模块（router → @ohos.router），两种形式都认。
        for imp in imports:
            if imp["module"] == "@ohos.router":
                report("HM-LINT-3", path, imp["line"], "使用 @ohos.router；导航只用 Navigation + NavPathStack")
            elif imp["module"] == "@kit.ArkUI" and any(n["name"] == "router" for n in imp["names"]):
                report("HM-LINT-3", path, imp["line"], "从 @kit.ArkUI 导入 router；导航只用 Navigation + NavPathStack")

        if os.path.basename(path) != "PrivacyGate.ets":
            allowed_sdks = SDK_INIT_FILE_ALLOW.get(rel, frozenset())
            for m in SDK_INIT_RE.finditer(code):
                if m.group(1) in allowed_sdks:
                    continue  # HM-17 单文件放行：只有这个完整路径、只有 Alibc（D10-3742 Q2）
                report("HM-LINT-4", path, line_of(code, m.start()),
                       "第三方 SDK 初始化 %s.%s 只能写在 PrivacyGate.onConsented()" % (m.group(1), m.group(2)))

        if os.path.basename(path) == "ExternalWebView.ets":
            for m in EXTERNAL_INJECTION_RE.finditer(code):
                report("HM-LINT-6", path, line_of(code, m.start()),
                       "ExternalWebView 不得注入脚本、样式或消息通道：%s（CSB-10）" % m.group(1))
        if rel not in WEB_CONTAINER_FILES:
            for m in WEB_COMPONENT_RE.finditer(code):
                report("HM-LINT-6", path, line_of(code, m.start()),
                       "Web 组件只能在 features/web 的 TrustedWebView / ExternalWebView 封装里创建（CSB-03）")

        if rel.startswith("features/web/") or rel.startswith("entry/src/main/ets/web/"):
            for m in EXTERNAL_LAUNCH_RE.finditer(code):
                report("HM-LINT-7", path, line_of(code, m.start()),
                       "WebView 容器与桥接线不得拉起外部应用或系统浏览器：%s（R1-09）" % m.group(1))

        if rel == "features/web/src/main/ets/TrustedWebView.ets":
            # FU-HM-0723 末轮窄修 R3-02 / R3-04：navBar() 的范围与禁用调用由解析器按语法树给出（不再用代码位置切片——两端位置单位曾不一致；
            # 百分比高度按解码后的参数值判）。范围无效以 4 失败。
            navbars = res["navbars"]
            if not navbars:
                report("HM-LINT-9", path, 1, "找不到标题栏 navBar() 构建函数，无法检查标题栏尺寸（R4-01）")
            for nb in navbars:
                if nb["invalid"]:
                    hm10_incomplete.append("%s:%d: HM-LINT-9 navBar() 的方法体范围无效，无法保证扫完" % (rel, nb["line"]))
                    continue
                # 末轮窄修三 RC-03：navBar 里 .height(x) 的 x 折叠不出值（同名绑定冲突等）——判不了，以 4 失败（不静默放行）。
                for u in nb.get("uncertain") or []:
                    hm10_incomplete.append("%s:%d: HM-LINT-9 navBar() 里的高度参数无法静态确定（%s），无法保证检查完" % (rel, u["line"], u["reason"]))
                for hit in nb["hits"]:
                    report("HM-LINT-9", path, hit["line"],
                           "标题栏 navBar() 里出现 %s：百分比高度或 Image 会把标题栏撑满整页、挤掉网页；背景图用 backgroundImage（R4-01）"
                           % hit["what"])

        if rel.startswith("entry/src/main/"):
            uses = len(WEB_CONTAINER_USE_RE.findall(code))
            backs = len(BACK_PRESSED_RE.findall(code))
            if uses > backs:
                report("HM-LINT-8", path, 1,
                       "承载 WebView 容器的页面要用 NavDestination.onBackPressed 把系统返回交给容器（%d 个容器、%d 处 onBackPressed，R1-11）"
                       % (uses, backs))

        g1_rules = g1_rules_for(rel) if warnings is not None else ()
        if g1_rules:
            try:
                for rule, line, msg in g1_scan(code, res.get("braces"), g1_rules):
                    warnings.append("%s:%d: [%s] %s" % (rel, line, rule, msg))
            except G1ScanError as e:
                hm10_incomplete.append("%s: G1 检测：%s，无法保证扫完" % (rel, e))

        if in_feature:
            own = rel.split("/")[1]
            for imp in imports:
                spec = imp["module"]
                pkg = spec.split("/")[0] if spec else None
                if pkg in FEATURES and pkg != own:
                    report("HM-LINT-5", path, imp["line"], "feature %s import 了 feature %s" % (own, pkg))

    for (feature, pkg, _), res in zip(pkgs, lexed[len(sources):]):
        if res["incomplete"]:
            hm10_incomplete.append("%s:%d: %s，无法保证扫完" % (os.path.relpath(pkg, root), res["incomplete"]["line"],
                                                      res["incomplete"]["reason"]))
            continue
        data = res["json"] if isinstance(res["json"], dict) else {}
        for section in ("dependencies", "devDependencies", "dynamicDependencies"):
            for dep, value in (data.get(section) or {}).items():
                target = str(value)
                hits = [f for f in FEATURES if f != feature and
                        (dep == f or re.search(r"(^|[/\\])features[/\\]%s([/\\]|$)" % re.escape(f), target))]
                for other in hits:
                    report("HM-LINT-5", pkg, 1, "feature %s 的 %s 依赖了 feature %s（%s）" % (feature, section, other, dep))
    return problems, hm10_incomplete


def theme_drift():
    """HM-LINT-11 theme-drift（DS-02）：designsystem 的浅 / 深颜色资源与主题数据必须与锁定快照一致（tools/codegen/gen_theme.py --check）。
    TOKENS-PIPE 起 gen.py --check 也纳入这些产物；这一检查照旧挂在 lint.py 检查仓库本身时（--root 的样例目录不查）。"""
    sys.path.insert(0, os.path.join(os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..")), "tools", "codegen"))
    try:
        import gen_theme
        drift = gen_theme.check()
    except Exception as e:  # 生成器自身出错（源缺失、格式不对）同样算违反
        return ["tools/codegen/gen_theme.py:1: HM-LINT-11 主题生成器失败：%s" % e]
    return ["%s:1: HM-LINT-11 与锁定快照不一致（运行 python3 tools/codegen/gen_theme.py）" % rel for rel in drift]


def main(argv):
    root = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
    args = argv[1:]
    if args == ["--self-test-hm10"]:
        return self_test_hm10()
    if args == ["--hm10-toolchain"]:
        try:
            print("HM-LINT-10 扫描器：" + describe_toolchain(fake_flag_scan([("Probe.ets", "")])[0]))
            return 0
        except HM10ToolchainError as e:
            print("HM-LINT-10 扫描器不可用：%s" % e, file=sys.stderr)
            return 3
    own_root = True
    if args[:1] == ["--root"] and len(args) == 2:
        root = os.path.abspath(args[1])
        own_root = False
    elif args:
        print("用法：lint.py [--root <目录>] | --self-test-hm10 | --hm10-toolchain", file=sys.stderr)
        return 2
    warnings = []
    try:
        problems, incomplete = lint(root, warnings)
    except HM10ToolchainError as e:
        # 1 留给「有违规」；工具链不可用是另一种失败（verify.sh 的 lint-fixtures 不会把它当成「拦下」）。
        print("lint.py：HM-LINT-10 的 TypeScript 扫描器不可用，lint 失败（不退化为手写词法启发式）：%s" % e, file=sys.stderr)
        return 3
    for w in warnings:
        print(w)
    if warnings:
        print("lint.py：%d 处 [couli-g1/*] 警告（不影响退出码；基线判定见 check_system_controls.py）" % len(warnings), file=sys.stderr)
    if own_root:
        problems.extend(theme_drift())
    for p in problems:
        print(p)
    if incomplete:
        for p in dict.fromkeys(incomplete):
            print(p)
        print("lint.py：有 %d 处无法保证扫完（语法错误的文件、无法列举的目录、读不出的文件或 HM-LINT-10 范围内不支持的文件），"
              "lint 失败（exit 4）；处理后重跑" % len(incomplete), file=sys.stderr)
        return 4
    if problems:
        print("lint.py：%d 处违反项目规则" % len(problems), file=sys.stderr)
        return 1
    print("lint.py：0 处违反（%s）" % root)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
