#!/usr/bin/env python3
"""HM-17（TB-APP-AUTH-HM）宿主测试。依据 NATIVE/TB-APP-AUTH-HM/plan.md §4.5、§4.8、§5、§7.1；D10-3742（Q2）。
只用 Python 3 标准库；不联网、不跑 hvigor。git 只用只读的 ls-files（没有 .git 时跳过那一条）。
LintHmLint4 与 Wiring 两组另用 tools/ci/lint.py 的解析链（node + 鸿蒙 SDK 的 ohos-typescript，与 lint.py 同一条；找不到时这两组失败，不跳过）。

- SourceScan：只开 staging 的源码与仓库保证（§4.8「源码」「仓库」两行）
  s01 产品源码集里只有 entry/src/baichuan_sdk/** 可以出现 @ohos/alibc 和 Alibc.（注释不算；测试源码集、tools/ 不算产品）；
      评审 r1 F7 起另扫各模块根目录的 .ets（Index.ets，designsystem 根下的 Brand.ets 等，都会进 Release；hvigorfile.ts 是构建脚本，不算）
  s02 仓库内任何 oh-package*.json5 都不得出现 @ohos/alibc（SDK 依赖只在带包镜像里加，D10-3742 Q3）
  s03 .gitignore 有 *.hsp、*.har、alibc*.tgz、/vendor/、**/yw_1222*.jpg
  s04 git ls-files 里没有 hsp / har / alibc tgz / 根 vendor/ / 安全图片 yw_1222*（不分大小写；提交 6 起 yw_1222* 不限 .jpg）
  s05 entry/src/baichuan_sdk 里 hilog 与 console 的参数不含令牌与 msg 原文（只许 .length；模板串里的 ${…} 也看，评审 r2 N7）；
      先赋给别的名字再打不认，靠评审
  以上在现在的树上就该过（守卫）；ScannerSelfTest 用合成树证明这几条扫描有牙齿（提交 6 起 s01 按全文找、认空白与 ?.，s04 有反例；
  t06 是模块根 Index.ets 的反例；t07 是 s05 的 console 与模板串反例）。
- StagingAbcCheck（评审 r1 F8）：tools/vendor/hm-baichuan-staging.sh「核产物」那段 Python 原样取出，对合成 hap 跑：modules.abc 里没有
  entry/src/baichuan_sdk/ 的记录必须判失败（不再只打 WARN）。
- LintHmLint4（提交 6，D10-3742 Q2）：lint.py HM-LINT-4 补上 Alibc、只放行 entry/src/baichuan_sdk/ets/variant/BaichuanVariant.ets 一个完整路径。
  lint-fixtures/HM-LINT-4 的报告逐条对文件与行号；放行样例单独成树以 0 退出；同名文件换目录、同目录换文件名、路径后缀相同都照报；
  放行文件里别的 SDK 照报；新正则保住旧正则的全部命中（不放宽）；真实绑定文件只靠这条放行才不报（挪到桩目录就报它的那一处 Alibc.init）。
- Wiring（提交 6，D10-3742 Q2 接线测试）：真绑定里的 Alibc.init 只在同意之后可达——
  W1 Alibc.init 与 import('@ohos/alibc') 只在 AlibcSdkPort.load，load 只由 AlibcSdkPort.init 调，本文件不自己调端口 init，端口类不导出；
  W2 core 适配层只在 startInit 调 port.init，startInit 只由 initialize / retryInitIfFailed 调，两处都先看撤回，重试只在失败过之后，
     失败状态只在 startInit 里置位（所以重试不会是第一次初始化）；
  W3 产品源码里 .initialize 只出现在 AppTrade.initializeUnionSdk 与 InitiatorBaichuan.initialize（照转）；
  W4 initializeUnionSdk 只有一处引用：AppPrivacy 里 registerInitStep(PrivacyInitSteps.UNION, (): void => AppTrade.shared.initializeUnionSdk())；
  W5 PrivacyGate 的步骤表私有，只在 onConsented 里按名执行（设备注册另走 DEVICE_REGISTER），onConsented 第一句就是「没同意当前版本就返回」。
  W6（评审 r2 N5，D10-3738 Q1 乙）AppTrade 的晚到令牌转发：InitiatorBaichuan.authorize 整段必须把 this.lateSink 交给 authorizeFor（D10-3952 起连同发起页的许可 permitted，原样转、不另造）；接收方缺省与
     release 后恒 false；购买页的包装必须交给 PurchaseDeps、接到 controller.onLateSdkToken，页面出栈时 release；
  W7（评审 r2 N2）真绑定在撤回同意之后不碰 SDK：wanted 只由 init 存下、缺省 false；动态导入回来先问再 Alibc.init；initSucceeded、applyStage
     第一句先问；setWindowStage 只在 applyStage 调。
  W8（D10-3927）前后台转发：EntryAbility.onForeground / onBackground 无条件各调一次 AppTrade.onAppForeground / onAppBackground，那两处无条件调
     baichuanForeground(true / false)，baichuanForeground 整段转给 SdkBaichuanAdapter（断了超时兜底、「在后台不拉起」都静默失效）；
  W9（D10-3927）会话结束三根线：EntryAbility.onCreate → AppTrade.start → composeBaichuan 整段（切环境清理项、撤回同意、AppLogin 会话结束通知），
     BaichuanSessionCleaner.clean → onSessionReset，AppLogin 的 SessionEndNotifyingHost 真的在用、会转给 AppLogin.sessionEnded；
  W10（D10-3927）EntryAbility：onNewWant 第一句先问 BaichuanVariant.onNewWant、别处不调（冷启动回跳不交 SDK，D10-3742 Q5）；
     onWindowStageCreate 无条件先把 windowStage 交给 BaichuanVariant 再装首页。
  W11（D10-3946 之后补，安卓 r3 R3-2 对到鸿蒙）真绑定的 logout 失败去向与回调映射：AlibcSdkPort.logout / authorize / init 整段逐字比（没初始化的
     logout 抛错、onComplete 只在 SDK 回调里；没初始化就授权、没有 context 都回报）；Alibc.logout / authorize 只在 load，load 里那两个调用与 init 的
     onSuccess / onFailure 两段逐字、各恰一处；AlibcCalls 只原样存四个调用。
  W12（评审 r3 R3-1 / R3-2，D10-3952 ③）W11 的交接处：按记号比（tokens），含义会因换行改变的地方（return / throw / 修饰符之后、++ / -- / as 之前等）
     换行算数，别的换行、缩进、尾逗号、注释都不算。
     W12a 真绑定整个文件逐记号等于 SDK_FILE_PIN（load、initSucceeded、applyStage、windowReady、onNewWant、adapter、形参表、常量、import、
          没有 extends……），改这个文件就要跟着改钉值；
     W12b AppTrade 里 BaichuanVariant.adapter(…) 的实参、InitiatorBaichuan 整个类逐记号，BaichuanVariant 只有 import 与这一处、不改名（EntryAbility 的 import 也不改名）；
     W12c 产品源码里 BaichuanSdkPort 只有真绑定一个实现，BaichuanAdapter 只有三个实现，没有继承、改名导入、类型别名，适配层、它的依赖、端口、
          AlibcCalls 各只 new 一次（都在真绑定）；baichuan_sdk 目录只有这一个文件。
  WiringSelfTest 把这 7 个真实文件抄进临时树，逐条做变异（提前 init、静态 import、别处调 load / startInit / port.init、去掉守卫、挂错步骤…），
  每个变异都必须报出对应的 Wn；不变异时 0 条。
- ModuleSurface：tools/ci/hm17/check_module_surface.py 的合成正例与反例（合成 .hap，只放 module.json）。
  先红：骨架只打印不判，反例（期望退出 1 并报 Mx）在骨架上由断言变红；正例与用法错误在骨架上就绿。
插件判定逻辑另有 node 单测 tools/ci/hm17/baichuan-plugin-test.cjs（提交 1），不在这里重复。

用法：python3 tools/ci/hm17/test_hm17.py [-v]
"""
import importlib.util
import json
import os
import re
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SURFACE = ROOT / 'tools/ci/hm17/check_module_surface.py'
SDK_DIR = 'entry/src/baichuan_sdk/'
SKIP_DIRS = {'.git', 'build', 'oh_modules', 'node_modules', '.hvigor', '.preview', '.idea', '__pycache__'}
NON_PRODUCT_SETS = {'test', 'ohosTest'}
CODE_SUFFIXES = {'.ets', '.ts', '.js', '.json5', '.json'}
# 提交 6 收紧：Alibc 与点之间的空白、可选链 Alibc?.、跨行写法也算（按全文找，不再逐行）。
SDK_MARK_RE = re.compile(r'@ohos/alibc|\bAlibc\s*(?:\?\s*)?\.')
GITIGNORE_LINES = ['*.hsp', '*.har', 'alibc*.tgz', '/vendor/', '**/yw_1222*.jpg']
# 提交 6 收紧：不分大小写；安全图片 yw_1222* 不限扩展名（任务书 c6 第 5 条）。tools/vendor/ 不是根 vendor/，不算。
TRACKED_FORBIDDEN_RE = re.compile(r'(\.hsp$|\.har$|(^|/)alibc[^/]*\.tgz$|^vendor/|(^|/)yw_1222[^/]*$)', re.IGNORECASE)
LOG_CALL_RE = re.compile(r'\b(?:hilog|console)\s*(?:\?\s*)?\.\s*\w+\s*\(')
SECRET_IDENT_RE = re.compile(r'\b([A-Za-z_$][\w$]*)\b(\s*\.\s*length\b)?')


def strip_comments(text):
    """去掉 // 与 /* */ 注释，字符串字面量（' " `）原样保留。"""
    out = []
    i, n = 0, len(text)
    quote = None
    while i < n:
        c = text[i]
        if quote is not None:
            out.append(c)
            if c == '\\' and i + 1 < n:
                out.append(text[i + 1])
                i += 2
                continue
            if c == quote:
                quote = None
            i += 1
            continue
        if c in '\'"`':
            quote = c
            out.append(c)
            i += 1
            continue
        if text.startswith('//', i):
            j = text.find('\n', i)
            i = n if j < 0 else j
            continue
        if text.startswith('/*', i):
            j = text.find('*/', i + 2)
            seg = text[i:n if j < 0 else j + 2]
            out.append('\n' * seg.count('\n'))
            i = n if j < 0 else j + 2
            continue
        out.append(c)
        i += 1
    return ''.join(out)


def walk(root):
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = sorted(d for d in dirnames if d not in SKIP_DIRS)
        for name in sorted(filenames):
            yield Path(dirpath) / name


def product_source_files(root):
    """产品源码集：entry/src、common/*/src、features/*/src 下除 test / ohosTest 以外的源码集，以及 AppScope。"""
    bases = [root / 'entry/src']
    for top in ('common', 'features'):
        d = root / top
        if d.is_dir():
            bases += sorted(p / 'src' for p in d.iterdir() if (p / 'src').is_dir())
    for base in bases:
        if not base.is_dir():
            continue
        for source_set in sorted(base.iterdir()):
            if not source_set.is_dir() or source_set.name in NON_PRODUCT_SETS:
                continue
            for p in walk(source_set):
                if p.suffix in CODE_SUFFIXES:
                    yield p
    scope = root / 'AppScope'
    if scope.is_dir():
        for p in walk(scope):
            if p.suffix in CODE_SUFFIXES:
                yield p


def module_root_sources(root):
    """各模块根目录下的 .ets（entry、common/*、features/*；Index.ets 等会进 Release，评审 r1 F7）。hvigorfile.ts 等构建脚本不算。"""
    modules = [root / 'entry']
    for top in ('common', 'features'):
        d = root / top
        if d.is_dir():
            modules += sorted(p for p in d.iterdir() if p.is_dir())
    for m in modules:
        if not m.is_dir():
            continue
        for p in sorted(m.iterdir()):
            if p.is_file() and p.suffix == '.ets':
                yield p


def scan_sdk_marks(root):
    """s01：产品源码（含模块根目录的 .ets）里 baichuan_sdk 以外出现 @ohos/alibc / Alibc. 的位置。"""
    hits = []
    for p in list(product_source_files(root)) + list(module_root_sources(root)):
        rel = p.relative_to(root).as_posix()
        if rel.startswith(SDK_DIR):
            continue
        text = p.read_text(encoding='utf-8', errors='replace')
        code = strip_comments(text) if p.suffix in ('.ets', '.ts', '.js') else text
        lines = sorted({code.count('\n', 0, m.start()) + 1 for m in SDK_MARK_RE.finditer(code)})
        hits += ['%s:%d' % (rel, no) for no in lines]
    return hits


def scan_oh_packages(root):
    """s02：任何 oh-package*.json5 里出现 @ohos/alibc。"""
    hits = []
    for p in walk(root):
        if p.name.startswith('oh-package') and p.name.endswith('.json5'):
            if '@ohos/alibc' in p.read_text(encoding='utf-8', errors='replace'):
                hits.append(p.relative_to(root).as_posix())
    return hits


def call_args(code, start):
    """从 start（左括号之后）取到配对的右括号为止的实参原文（字符串字面量内的括号不算）。"""
    depth, i, quote = 1, start, None
    while i < len(code):
        c = code[i]
        if quote is not None:
            if c == '\\':
                i += 2
                continue
            if c == quote:
                quote = None
        elif c in '\'"`':
            quote = c
        elif c == '(':
            depth += 1
        elif c == ')':
            depth -= 1
            if depth == 0:
                return code[start:i]
        i += 1
    return code[start:]


def drop_string_literals(text):
    """字符串字面量换成 ''；模板串里的 ${…} 是代码，留下来照看。"""
    def drop(m):
        s = m.group(0)
        return "''" + (' '.join([''] + re.findall(r'\$\{([^}]*)\}', s)) if s[0] == '`' else '')
    return re.sub(r"'(?:\\.|[^'\\])*'|\"(?:\\.|[^\"\\])*\"|`(?:\\.|[^`\\])*`", drop, text)


def scan_hilog_secrets(root):
    """s05：baichuan_sdk 里 hilog / console 的实参里有令牌 / msg（标识符含 token，或是 msg / message），只许取 .length。"""
    hits = []
    base = root / SDK_DIR
    if not base.is_dir():
        return hits
    for p in walk(base):
        if p.suffix not in ('.ets', '.ts'):
            continue
        code = strip_comments(p.read_text(encoding='utf-8', errors='replace'))
        for m in LOG_CALL_RE.finditer(code):
            args = drop_string_literals(call_args(code, m.end()))
            for ident in SECRET_IDENT_RE.finditer(args):
                name, length = ident.group(1), ident.group(2)
                if length:
                    continue
                lower = name.lower()
                if 'token' in lower or lower in ('msg', 'message'):
                    line = code.count('\n', 0, m.start()) + 1
                    hits.append('%s:%d %s' % (p.relative_to(root).as_posix(), line, name))
    return hits


def tracked_forbidden(root):
    """s04：git ls-files 里的 SDK 文件；没有 .git 返回 None。"""
    if not (root / '.git').exists():
        return None
    out = subprocess.run(['git', '-C', str(root), 'ls-files', '-z'], capture_output=True, check=True).stdout
    return forbidden_names(n for n in out.decode('utf-8', errors='replace').split('\0') if n)


def forbidden_names(names):
    """s04 的判定：仓库相对路径里不许入库的 SDK 文件。"""
    return [n for n in names if TRACKED_FORBIDDEN_RE.search(n)]


class SourceScan(unittest.TestCase):
    def test_s01_sdk_marks_only_in_baichuan_sdk(self):
        self.assertEqual(scan_sdk_marks(ROOT), [])

    def test_s02_no_oh_package_depends_on_alibc(self):
        self.assertEqual(scan_oh_packages(ROOT), [])

    def test_s03_gitignore_keeps_sdk_out(self):
        lines = [l.strip() for l in (ROOT / '.gitignore').read_text(encoding='utf-8').split('\n')]
        for want in GITIGNORE_LINES:
            self.assertIn(want, lines)

    def test_s04_no_sdk_files_tracked(self):
        found = tracked_forbidden(ROOT)
        if found is None:
            self.skipTest('没有 .git（镜像里跑），这一条以工作树为准')
        self.assertEqual(found, [])

    def test_s05_no_token_or_msg_in_baichuan_sdk_hilog(self):
        self.assertEqual(scan_hilog_secrets(ROOT), [])


class ScannerSelfTest(unittest.TestCase):
    """合成树：证明上面几条扫描能抓到违规、也不误报。"""

    def tree(self, files):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        for rel, text in files.items():
            p = root / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(text, encoding='utf-8')
        return root

    def test_t01_sdk_marks(self):
        root = self.tree({
            'entry/src/baichuan_sdk/ets/variant/BaichuanVariant.ets':
                "const m = await import('@ohos/alibc');\nm.Alibc.init(o);\n",
            'entry/src/main/ets/a/Ok.ets': "// 注释里写 Alibc.init 不算\n/* '@ohos/alibc' */\nconst u: string = 'https://x';\n",
            'entry/src/test/T.test.ets': "const s: string = '@ohos/alibc';\n",
            'common/core/src/main/ets/Bad.ets': "import { Alibc } from '@ohos/alibc';\n",
            'features/trade/src/release/ets/Bad2.ets': "export function f(): void {\n  Alibc.logout({});\n}\n",
            'common/core/src/main/ets/Words.ets': "const x: number = MyAlibc.y;\n",
        })
        self.assertEqual(scan_sdk_marks(root), ['common/core/src/main/ets/Bad.ets:1', 'features/trade/src/release/ets/Bad2.ets:2'])

    def test_t02_oh_packages(self):
        root = self.tree({
            'oh-package.json5': '{ "devDependencies": { "@ohos/hypium": "1.0.24" } }\n',
            'entry/oh-package.json5': '{ "dependencies": { "@ohos/alibc": "file:../vendor/x.tgz" } }\n',
            'entry/oh_modules/x/oh-package.json5': '{ "name": "@ohos/alibc" }\n',
        })
        self.assertEqual(scan_oh_packages(root), ['entry/oh-package.json5'])

    def test_t03_hilog_secrets(self):
        root = self.tree({'entry/src/baichuan_sdk/ets/variant/BaichuanVariant.ets': (
            "hilog.info(D, T, 'auth ok len=%{public}d', r.accessToken.length);\n"
            "hilog.info(D, T, 'token %{public}s', accessToken);\n"
            "hilog.warn(D, T, 'fail %{public}s %{public}s', code, msg);\n"
            "hilog.error(D, T, 'x %{public}s', JSON.stringify(result.token));\n"
            "hilog.info(D, T, 'msg and token in text only %{public}s', code);\n"
            "// hilog.info(D, T, '%{public}s', accessToken);\n")})
        found = scan_hilog_secrets(root)
        self.assertEqual([h.split(' ')[1] for h in found], ['accessToken', 'msg', 'token'])
        self.assertEqual([h.split(' ')[0].rsplit(':', 1)[1] for h in found], ['2', '3', '4'])

    def test_t04_tracked_forbidden_names(self):
        names = ['entry/libs/alibc.hsp', 'x/Foo.HAR', 'alibc-1.0.1.tgz', 'tools/vendor/alibc-harmony.tgz', 'vendor/README.md',
                 'entry/src/main/resources/base/media/yw_1222_abc.jpg', 'AppScope/resources/yw_1222.PNG', 'YW_1222x.bin',
                 # 不该报的
                 'tools/vendor/hm-baichuan-staging.sh', 'tools/vendor/baichuan-harmony-1.0.1.sha256', 'docs/vendor/x.md',
                 'entry/src/main/ets/har/Readme.ets', 'notalibc.tgz.md', 'myyw_1222.jpg', 'entry/oh-package.json5']
        self.assertEqual(forbidden_names(names), names[:8])

    def test_t05_sdk_marks_spacing_optional_chain_multiline(self):
        root = self.tree({
            'entry/src/main/ets/a/A.ets': "x.Alibc .logout({});\n",
            'entry/src/main/ets/a/B.ets': "const a: number = 1;\nns.Alibc?.authorize({});\n",
            'entry/src/main/ets/a/C.ets': "const a: number = 1;\n\nns.Alibc\n  .init({});\n",
            'entry/src/main/ets/a/D.ets': "const s: string = 'Alibcx.y';\nconst t: number = AlibcSdkPortLike.z;\n",
        })
        self.assertEqual(scan_sdk_marks(root), ['entry/src/main/ets/a/A.ets:1', 'entry/src/main/ets/a/B.ets:2',
                                                'entry/src/main/ets/a/C.ets:3'])

    def test_t06_sdk_marks_in_module_root_files(self):
        # 评审 r1 F7：模块根目录的 Index.ets 等不在 src 下，也会进 Release；构建脚本 hvigorfile.ts、注释照旧不算。
        root = self.tree({
            'common/core/Index.ets': "export { X } from './src/main/ets/X';\nexport { Alibc } from '@ohos/alibc';\n",
            'features/home/Index.ets': "export function f(): void {\n  ns.Alibc.init({});\n}\n",
            'common/designsystem/Brand.ets': "const a: number = 1;\nimport('@ohos/alibc');\n",
            'entry/Index.ets': "// 注释里写 Alibc.init 不算\nexport const e: number = 1;\n",
            'entry/hvigorfile.ts': "const dep: string = '@ohos/alibc';\n",
            'features/home/oh-package.json5': '{ "name": "home" }\n',
        })
        self.assertEqual(scan_sdk_marks(root), ['common/core/Index.ets:2', 'common/designsystem/Brand.ets:2',
                                                'features/home/Index.ets:2'])

    def test_t07_console_and_template_secrets(self):
        # 评审 r2 N7：console 打令牌 / msg 也算；模板串里的 ${…} 也看；只打长度、只在字面文字里提到、注释里的不算。
        root = self.tree({'entry/src/baichuan_sdk/ets/variant/BaichuanVariant.ets': (
            "console.info('auth ok ' + accessToken);\n"
            "console.error(`fail ${code} ${msg}`);\n"
            "hilog.info(D, T, `token ${r.accessToken}`);\n"
            "console\n  .log(JSON.stringify(result.token));\n"
            "console.info('token and msg in text only', accessToken.length, code);\n"
            "console.info(`token len ${accessToken.length}`);\n"
            "// console.info(accessToken);\n"
            "myconsole.info(accessToken);\n")})
        self.assertEqual(scan_hilog_secrets(root), [SDK_DIR + 'ets/variant/BaichuanVariant.ets:%d %s' % h for h in (
            (1, 'accessToken'), (2, 'msg'), (3, 'accessToken'), (4, 'token'))])


# ---------------------------------------------------------------------------------------------------- 评审 r1 F8：带包脚本核产物

STAGING_SCRIPT = ROOT / 'tools/vendor/hm-baichuan-staging.sh'
STAGING_CHECK_HEAD = 'python3 -I - "$OUT_DIR/Staging-bcsdk.hap" <<\'PY\' || die "产物核对不过"\n'


def staging_artifact_check(script_text):
    """带包脚本「核产物」那段 Python（heredoc）原文；找不到或不唯一就抛错（锚点变了要跟着改，不静默变空）。"""
    if script_text.count(STAGING_CHECK_HEAD) != 1:
        raise ValueError('带包脚本里「核产物」的 heredoc 开头不唯一或不在了')
    body = script_text.split(STAGING_CHECK_HEAD, 1)[1]
    if '\nPY\n' not in body:
        raise ValueError('带包脚本里「核产物」的 heredoc 没有结尾')
    return body.split('\nPY\n', 1)[0] + '\n'


class StagingAbcCheck(unittest.TestCase):
    """D10-3882 F8：modules.abc 里找不到 entry/src/baichuan_sdk/ 的记录必须判失败（不再只打 WARN）。合成 hap，只放 module.json 与 abc。"""
    ALIBC = [{'bundleName': 'com.couli.hm', 'moduleName': 'alibc', 'versionCode': 1000001}]

    def run_check(self, abc, deps):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        hap = Path(tmp.name) / 'Staging-bcsdk.hap'
        with zipfile.ZipFile(hap, 'w') as z:
            z.writestr('module.json', json.dumps({'app': {'bundleName': 'com.couli.hm'},
                                                  'module': {'name': 'entry', 'dependencies': deps}}))
            z.writestr('ets/modules.abc', abc)
        code = staging_artifact_check(STAGING_SCRIPT.read_text(encoding='utf-8'))
        r = subprocess.run([sys.executable, '-I', '-', str(hap)], input=code, capture_output=True, text=True)
        return r.returncode, r.stdout + r.stderr

    def test_g01_sdk_record_and_alibc_dependency_pass(self):
        code, out = self.run_check(b'&entry/src/baichuan_sdk/ets/variant/BaichuanVariant&\0&entry/src/main/ets/X&', self.ALIBC)
        self.assertEqual(code, 0, out)

    def test_g02_no_sdk_record_fails(self):
        code, out = self.run_check(b'&entry/src/main/ets/trade/AppTrade&\0', self.ALIBC)
        self.assertEqual(code, 1, out)
        self.assertIn('没有 entry/src/baichuan_sdk/ 的记录', out)
        self.assertNotIn('WARN', out)

    def test_g03_stub_record_fails(self):
        code, out = self.run_check(b'&entry/src/baichuan_stub/ets/variant/BaichuanVariant&\0', self.ALIBC)
        self.assertEqual(code, 1, out)

    def test_g04_no_alibc_dependency_fails(self):
        code, out = self.run_check(b'&entry/src/baichuan_sdk/ets/variant/BaichuanVariant&\0', [])
        self.assertEqual(code, 1, out)


# ---------------------------------------------------------------------------------------------------- 提交 6：HM-LINT-4

LINT_PY = ROOT / 'tools/ci/lint.py'
LINT_FIXTURE = ROOT / 'tools/ci/lint-fixtures/HM-LINT-4'
ALLOWED_INIT_FILE = 'entry/src/baichuan_sdk/ets/variant/BaichuanVariant.ets'
LINT_HIT_RE = re.compile(r'(?m)^(?P<path>[^\n:]+):(?P<line>\d+): (?P<rule>HM-LINT-\d+) ')
# 改之前（600e553）的 SDK_INIT_RE，原样抄写：新正则必须保住它的每一处命中（同一位置、同一分组）——证明没有放宽。
OLD_SDK_INIT_RE = re.compile(
    r"\b(MobPush\w*|AGConnect\w*|WXApi\w*|AlibcTrade\w*|Alibc\w*Sdk|Sentry\w*|JPush\w*|UMConfigure|UMeng\w*)"
    r"\s*\.\s*(init\w*|register\w*|setup\w*|start\w*|asyncInit\w*|configure\w*)\s*\(")
_LINT_MODULE = []


def lint_module():
    """tools/ci/lint.py 当模块用（取 SDK_INIT_RE、lex_scan；同 system-controls/frozen_deps.py 的取法）。"""
    if not _LINT_MODULE:
        spec = importlib.util.spec_from_file_location('couli_lint_for_hm17', str(LINT_PY))
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        _LINT_MODULE.append(module)
    return _LINT_MODULE[0]


def run_lint(root):
    r = subprocess.run([sys.executable, str(LINT_PY), '--root', str(root)], capture_output=True, text=True)
    return r.returncode, r.stdout + r.stderr


def lint_hits(out, rule=None):
    return sorted((m.group('path'), int(m.group('line'))) for m in LINT_HIT_RE.finditer(out)
                  if rule is None or m.group('rule') == rule)


class LintHmLint4(unittest.TestCase):
    """HM-LINT-4 补 Alibc + 单文件放行（D10-3742 Q2）。"""

    def tree(self, files):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        for rel, text in files.items():
            p = root / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(text, encoding='utf-8')
        return root

    def fixture(self, rel):
        return (LINT_FIXTURE / rel).read_text(encoding='utf-8')

    def test_l01_fixture_reports_exact_files_and_lines(self):
        # verify.sh 的 lint-fixtures 步只看「以 1 退出且含 HM-LINT-4」；这里逐条对文件与行号，并证明放行样例不在报告里。
        code, out = run_lint(LINT_FIXTURE)
        self.assertEqual(code, 1, out)
        self.assertEqual(lint_hits(out), [
            ('common/core/src/main/ets/EarlyInit.ets', 7),                     # 原有样例（MobPush）
            ('entry/src/baichuan_stub/ets/variant/BaichuanVariant.ets', 12),  # 反例 2：同名文件、别的目录
            ('entry/src/main/ets/trade/EarlyAlibc.ets', 12),                  # 反例 1：别处裸写 Alibc.init(
            ('entry/src/main/ets/trade/EarlyAlibc.ets', 16),                  # 反例 1：别处 ns.Alibc.init(
        ], out)
        for path, line in lint_hits(out):
            text = (LINT_FIXTURE / path).read_text(encoding='utf-8').split('\n')[line - 1]
            self.assertRegex(text, r'\.init\(', '%s:%d 不是 init 那一行' % (path, line))
        self.assertTrue((LINT_FIXTURE / ALLOWED_INIT_FILE).is_file())
        self.assertEqual(len(re.findall(r'Alibc\.init\(', self.fixture(ALLOWED_INIT_FILE))), 2)

    def test_l02_allowed_sample_alone_passes(self):
        root = self.tree({ALLOWED_INIT_FILE: self.fixture(ALLOWED_INIT_FILE)})
        code, out = run_lint(root)
        self.assertEqual(code, 0, out)
        self.assertEqual(lint_hits(out), [], out)

    def test_l03_same_content_elsewhere_is_reported(self):
        # 放行按完整仓库相对路径：同名换目录、同目录换名、上一级、路径后缀相同（嵌在别的目录下）都照报。
        text = self.fixture(ALLOWED_INIT_FILE)
        for rel in ['entry/src/baichuan_stub/ets/variant/BaichuanVariant.ets',
                    'entry/src/main/ets/variant/BaichuanVariant.ets',
                    'common/core/src/main/ets/variant/BaichuanVariant.ets',
                    'entry/src/baichuan_sdk/ets/variant/Other.ets',
                    'entry/src/baichuan_sdk/ets/BaichuanVariant.ets',
                    'entry/src/baichuan_sdk/ets/variant/sub/BaichuanVariant.ets',
                    'features/web/src/main/ets/entry/src/baichuan_sdk/ets/variant/BaichuanVariant.ets']:
            with self.subTest(rel=rel):
                code, out = run_lint(self.tree({rel: text}))
                self.assertEqual(code, 1, out)
                self.assertEqual(lint_hits(out), [(rel, 12), (rel, 16)], out)

    def test_l04_other_sdks_in_allowed_file_still_reported(self):
        # 放行只认 Alibc 这一个名字：同一文件里别的 SDK（含 AlibcTrade* / Alibc*Sdk）照旧报。
        text = ("declare class MobPush {\n  static init(k: string): void;\n}\n"
                "declare class AlibcTradeSdk {\n  static asyncInit(): void;\n}\n"
                "declare class AlibcSdk {\n  static init(): void;\n}\n"
                "export function f(): void {\n"
                "  MobPush.init('k');\n"        # 11
                "  AlibcTradeSdk.asyncInit();\n"  # 12
                "  AlibcSdk.init();\n"          # 13
                "}\n")
        code, out = run_lint(self.tree({ALLOWED_INIT_FILE: text}))
        self.assertEqual(code, 1, out)
        self.assertEqual(lint_hits(out), [(ALLOWED_INIT_FILE, 11), (ALLOWED_INIT_FILE, 12), (ALLOWED_INIT_FILE, 13)], out)

    def test_l05_regex_alibc_whole_word(self):
        rx = lint_module().SDK_INIT_RE
        for src in ['Alibc.init({})', 'ns.Alibc.init({})', 'await ns.Alibc.init({', 'Alibc . init (', 'Alibc.asyncInit()',
                    'Alibc.initialize()', 'Alibc.register(x)', 'Alibc.setup()', 'Alibc.start()', 'Alibc.configure()',
                    'x.y.Alibc.init(', '$Alibc.init(']:
            with self.subTest(hit=src):
                m = rx.search(src)
                self.assertIsNotNone(m, src)
        for src in ['MyAlibc.init(', 'Alibcx.init(', 'my_Alibc.init(', 'Alibc.authorize({', 'Alibc.setAuthorizeWindowStage(w)',
                    'Alibc.logout({', 'Alibc.onNewWant(want)', 'Alibc.init', 'AlibcCalls.init(']:
            with self.subTest(miss=src):
                self.assertIsNone(rx.search(src), src)
        self.assertEqual(rx.search('ns.Alibc.init(').group(1), 'Alibc')
        self.assertEqual(lint_module().SDK_INIT_FILE_ALLOW, {ALLOWED_INIT_FILE: frozenset({'Alibc'})})

    def test_l06_new_regex_keeps_every_old_hit(self):
        corpus = [
            'MobPush.init(k); AGConnectInstance.start(); WXApi.registerApp(a); AlibcTradeSdk.asyncInit(); AlibcSdk.init();',
            'SentryX.init(); JPushInterface.setup(); UMConfigure.init(); UMengAnalytics.configure(); Alibc.init(); x.Alibc.start()',
            'AlibcTrade.init( ns.AlibcTradeX . register ( AlibcFooSdk.init(',
        ]
        for base in [ROOT / 'entry', ROOT / 'common', ROOT / 'features', ROOT / 'tools/ci/lint-fixtures']:
            for p in walk(base):
                if p.suffix in ('.ets', '.ts'):
                    corpus.append(p.read_text(encoding='utf-8', errors='replace'))
        new = lint_module().SDK_INIT_RE
        old_total = 0
        for text in corpus:
            got = {(m.start(), m.end(), m.groups()) for m in new.finditer(text)}
            for m in OLD_SDK_INIT_RE.finditer(text):
                old_total += 1
                self.assertIn((m.start(), m.end(), m.groups()), got, text[max(0, m.start() - 40):m.end() + 40])
        self.assertGreaterEqual(old_total, 10)

    def test_l07_real_binding_relies_on_the_allowance(self):
        # 真实绑定文件：在放行路径上不报；原样挪到桩目录就报出它的那一处 Alibc.init。
        real = (ROOT / ALLOWED_INIT_FILE).read_text(encoding='utf-8')
        want = sorted({real.count('\n', 0, m.start()) + 1 for m in re.finditer(r'\bAlibc\s*\.\s*init\s*\(', real)})
        self.assertEqual(len(want), 1, want)
        code, out = run_lint(self.tree({ALLOWED_INIT_FILE: real}))
        self.assertEqual(code, 0, out)
        moved = 'entry/src/baichuan_stub/ets/variant/BaichuanVariant.ets'
        code, out = run_lint(self.tree({moved: real}))
        self.assertEqual(code, 1, out)
        self.assertEqual(lint_hits(out), [(moved, want[0])], out)


# ---------------------------------------------------------------------------------------------------- 提交 6：接线（Q2）

F_SDK = ALLOWED_INIT_FILE
F_ADAPTER = 'common/core/src/main/ets/tradejump/SdkBaichuanAdapter.ets'
F_TRADE = 'entry/src/main/ets/trade/AppTrade.ets'
F_PRIVACY = 'entry/src/main/ets/privacy/AppPrivacy.ets'
F_GATE = 'common/core/src/main/ets/privacy/PrivacyGate.ets'
F_ABILITY = 'entry/src/main/ets/entryability/EntryAbility.ets'
F_LOGIN = 'entry/src/main/ets/login/AppLogin.ets'
WIRING_FILES = [F_SDK, F_ADAPTER, F_TRADE, F_PRIVACY, F_GATE, F_ABILITY, F_LOGIN]
_IDENT = r'[A-Za-z_$][\w$]*'
CLASS_RE = re.compile(r'\bclass\s+(' + _IDENT + r')')
METHOD_RE = re.compile(r'(?m)^[ \t]*(?:(?:export|private|public|protected|static|async|readonly|override|get|set)\s+)*'
                       r'(' + _IDENT + r')\s*(?:<[^<>()]*>)?\s*\(')
NOT_METHOD = {'if', 'for', 'while', 'switch', 'catch', 'return', 'new', 'await', 'typeof', 'super', 'this', 'function', 'do',
              'else', 'throw', 'void', 'delete', 'yield', 'import', 'export'}
AFTER_PARAMS_RE = re.compile(r'\s*(?::\s*[^;{}()]*?)?\s*\{')
# 产品源码里要按解析链细看的文件（先按原文粗筛，免得整仓库都过一遍解析器）。
WIRING_PREFILTER_RE = re.compile(r'\.\s*initialize\b|\binitializeUnionSdk\b|\bport\s*\??\.\s*init\s*\(')
UNION_REGISTRATION_RE = re.compile(r'registerInitStep\s*\(\s*PrivacyInitSteps\s*\.\s*UNION\s*,\s*\(\s*\)\s*:\s*void\s*=>\s*'
                                   r'AppTrade\s*\.\s*shared\s*\.\s*initializeUnionSdk\s*\(\s*\)\s*\)')
WITHDRAWN_GUARD = r'if\s*\(\s*this\.withdrawn\s*\)\s*\{\s*return\s+false\s*;\s*\}'
FAILED_GUARD = (r'if\s*\(\s*this\.initState\s*!==\s*SdkBaichuanAdapter\.INIT_FAILED\s*\|\|\s*this\.retried\s*\)\s*\{\s*'
                r'return\s+false\s*;\s*\}')
# W6 / W7 / W8 / W9 / W11 的整段钉值（去空白后逐字比；注释不算）。
LATE_FORWARD_BODY = ('constinner:BaichuanAdapter=this.inner;if(innerinstanceofSdkBaichuanAdapter){'
                     'return(innerasSdkBaichuanAdapter).authorizeFor(appKey,alive,permitted,'
                     '(token:BaichuanAuthResult):boolean=>this.lateSink(token));}returninner.authorize(appKey,alive,permitted);')
NO_SINK = '(_t:BaichuanAuthResult):boolean=>false;'
APPLY_STAGE_HEAD = 'if(!this.wanted()){return;}try{calls.setWindowStage(windowStage);this.windowSet=true;}catch(e){'
INIT_SUCCEEDED_HEAD = 'if(!this.wanted()){return;}this.calls=calls;'
FOREGROUND_BODY = ('constcore:BaichuanAdapter=this.baichuan;if(!(coreinstanceofSdkBaichuanAdapter)){return;}'
                   'constsdk:SdkBaichuanAdapter=coreasSdkBaichuanAdapter;'
                   'if(foreground){sdk.onAppForeground();}else{sdk.onAppBackground();}')
COMPOSE_BODY = ('if(this.baichuanComposed){return;}this.baichuanComposed=true;'
                'AppConfig.cleaners.register(newBaichuanSessionCleaner(this.baichuan));'
                "AppConfig.cleaners.setOnWithdrawal('baichuan_consent',():void=>this.baichuan.onConsentWithdrawn());"
                'AppLogin.sessionEnded=():void=>this.baichuan.onSessionReset();')
SESSION_ENDED_HEAD = 'super.sessionEnded();try{AppLogin.sessionEnded();}catch(e){'
LOAD_HEAD = ("constns=awaitimport('@ohos/alibc');if(!this.wanted()){"
             "hilog.info(DOMAIN,TAG,'%{public}s','initskipped:consentwithdrawn');return;}")
PORT_LOGOUT_BODY = ("constcalls:AlibcCalls|null=this.calls;if(calls===null){thrownewError('baichuansdknotinitialized');}"
                    "calls.logout(():void=>{hilog.info(DOMAIN,TAG,'%{public}s','logoutcomplete');onComplete();});")
PORT_AUTHORIZE_BODY = (
    "constcalls:AlibcCalls|null=this.calls;if(calls===null){"
    "hilog.warn(DOMAIN,TAG,'authorizebeforeinitcode=%{public}s',AUTH_NOT_INIT);onFailure(AUTH_NOT_INIT,'');return;}"
    "hilog.info(DOMAIN,TAG,'authorizestartkey_len=%{public}d',appKey.length);"
    "calls.authorize(appKey,(accessToken:string,expireTime:string):void=>{"
    "hilog.info(DOMAIN,TAG,'authorizesuccesstoken_len=%{public}dexpire=%{public}s',accessToken.length,expireFormat(expireTime));"
    "onSuccess(accessToken,expireTime);},(code:string,msg:string):void=>{"
    "hilog.info(DOMAIN,TAG,'authorizefailurecode=%{public}smsg_len=%{public}d',code,msg.length);onFailure(code,msg);});")
PORT_INIT_BODY = (
    "this.wanted=wanted;constcontext:common.UIAbilityContext|null=this.context();if(context===null){"
    "hilog.warn(DOMAIN,TAG,'initnocontextcode=%{public}d',INIT_NO_CONTEXT);onFailure(INIT_NO_CONTEXT,'');return;}"
    "this.load(context,onSuccess,onFailure,onResolved).catch(():void=>{"
    "hilog.warn(DOMAIN,TAG,'initimportorcallfailedcode=%{public}d',INIT_IMPORT_FAILED);onFailure(INIT_IMPORT_FAILED,'');});")
CALLS_CTOR_BODY = 'this.setWindowStage=setWindowStage;this.authorize=authorize;this.logout=logout;this.onNewWant=onNewWant;'
LOAD_SEGMENTS = [
    ('logout 的调用', '(onComplete:()=>void):void=>ns.Alibc.logout({onComplete:onComplete}),'),
    ('授权的 onSuccess / onFailure 映射', "appKey:appKey,onSuccess:(params):void=>ok(params.accessToken,params.expireTime),"
                                "onFailure:(code:string,msg:string):void=>fail(code,msg)});},"),
    ('init 的 onSuccess / onFailure', "context:context,onSuccess:():void=>{succeed();"
                                    "hilog.info(DOMAIN,TAG,'initsuccesswindow=%{public}s',String(this.windowSet));onSuccess();},"
                                    "onFailure:(code:number,msg:string):void=>{"
                                    "hilog.warn(DOMAIN,TAG,'initfailurecode=%{public}dmsg_len=%{public}d',code,msg.length);"
                                    "onFailure(code,msg);}});"),
]
CONSENT_GUARD = (r'\s*if\s*\(\s*this\.effectiveDecision\(\)\s*!==\s*PrivacyDecision\.CONSENTED\s*\|\|\s*'
                 r'this\.stage\s*!==\s*PrivacyPromptStage\.NONE\s*\)\s*\{\s*return\s*;\s*\}')


# W12 的钉值：去掉注释的源码，按 tokens 比（排版随便）。真绑定整个文件、AppTrade 的 InitiatorBaichuan 与装配那一句。
SDK_FILE_PIN = r'''
import { common, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import {
  BaichuanAdapter, BaichuanAuthResult, BaichuanSdkPort, BaichuanWant, SdkBaichuanAdapter, SdkBaichuanDeps
} from 'core';
const DOMAIN: number = 0x0000;
const TAG: string = 'TBAPPAUTH';
const AUTH_BACK_SCHEME_PREFIX: string = 'taobaooauth';
const APP_NAME: string = '凑狸';
const INIT_NO_CONTEXT: number = -1;
const INIT_IMPORT_FAILED: number = -2;
const AUTH_NOT_INIT: string = 'AUTH_NOT_INIT';
function expireFormat(expireTime: string): string {
  return (/^[0-9]+$/.test(expireTime) ? 'digits:' : 'other:') + expireTime.length;
}
class AlibcCalls {
  readonly setWindowStage: (windowStage: window.WindowStage) => void;
  readonly authorize: (appKey: string, onSuccess: (accessToken: string, expireTime: string) => void,
    onFailure: (code: string, msg: string) => void) => void;
  readonly logout: (onComplete: () => void) => void;
  readonly onNewWant: (want: Want) => boolean;
  constructor(setWindowStage: (windowStage: window.WindowStage) => void,
    authorize: (appKey: string, onSuccess: (accessToken: string, expireTime: string) => void,
      onFailure: (code: string, msg: string) => void) => void,
    logout: (onComplete: () => void) => void, onNewWant: (want: Want) => boolean) {
    this.setWindowStage = setWindowStage;
    this.authorize = authorize;
    this.logout = logout;
    this.onNewWant = onNewWant;
  }
}
class AlibcSdkPort implements BaichuanSdkPort {
  private readonly context: () => common.UIAbilityContext | null;
  private readonly stage: () => window.WindowStage | null;
  private calls: AlibcCalls | null = null;
  private windowSet: boolean = false;
  private wanted: () => boolean = (): boolean => false;
  constructor(context: () => common.UIAbilityContext | null, stage: () => window.WindowStage | null) {
    this.context = context;
    this.stage = stage;
  }
  init(onSuccess: () => void, onFailure: (code: number, msg: string) => void, onResolved: (started: boolean) => void,
    wanted: () => boolean): void {
    this.wanted = wanted;
    const context: common.UIAbilityContext | null = this.context();
    if (context === null) {
      hilog.warn(DOMAIN, TAG, 'init no context code=%{public}d', INIT_NO_CONTEXT);
      onFailure(INIT_NO_CONTEXT, '');
      return;
    }
    this.load(context, onSuccess, onFailure, onResolved).catch((): void => {
      hilog.warn(DOMAIN, TAG, 'init import or call failed code=%{public}d', INIT_IMPORT_FAILED);
      onFailure(INIT_IMPORT_FAILED, '');
    });
  }
  authorize(appKey: string, onSuccess: (accessToken: string, expireTime: string) => void,
    onFailure: (code: string, msg: string) => void): void {
    const calls: AlibcCalls | null = this.calls;
    if (calls === null) {
      hilog.warn(DOMAIN, TAG, 'authorize before init code=%{public}s', AUTH_NOT_INIT);
      onFailure(AUTH_NOT_INIT, '');
      return;
    }
    hilog.info(DOMAIN, TAG, 'authorize start key_len=%{public}d', appKey.length);
    calls.authorize(appKey, (accessToken: string, expireTime: string): void => {
      hilog.info(DOMAIN, TAG, 'authorize success token_len=%{public}d expire=%{public}s', accessToken.length,
        expireFormat(expireTime));
      onSuccess(accessToken, expireTime);
    }, (code: string, msg: string): void => {
      hilog.info(DOMAIN, TAG, 'authorize failure code=%{public}s msg_len=%{public}d', code, msg.length);
      onFailure(code, msg);
    });
  }
  logout(onComplete: () => void): void {
    const calls: AlibcCalls | null = this.calls;
    if (calls === null) {
      throw new Error('baichuan sdk not initialized');
    }
    calls.logout((): void => {
      hilog.info(DOMAIN, TAG, '%{public}s', 'logout complete');
      onComplete();
    });
  }
  windowReady(): boolean {
    return this.windowSet;
  }
  windowStageChanged(windowStage: window.WindowStage): void {
    const calls: AlibcCalls | null = this.calls;
    if (calls !== null) {
      this.applyStage(calls, windowStage);
    }
  }
  onNewWant(want: Want): boolean {
    const calls: AlibcCalls | null = this.calls;
    if (calls === null) {
      return false;
    }
    try {
      return calls.onNewWant(want);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, '%{public}s', 'onNewWant threw');
      return false;
    }
  }
  private async load(context: common.UIAbilityContext, onSuccess: () => void,
    onFailure: (code: number, msg: string) => void, onResolved: (started: boolean) => void): Promise<void> {
    const ns = await import('@ohos/alibc');
    if (!this.wanted()) {
      hilog.info(DOMAIN, TAG, '%{public}s', 'init skipped: consent withdrawn');
      return;
    }
    const calls: AlibcCalls = new AlibcCalls(
      (windowStage: window.WindowStage): void => ns.Alibc.setAuthorizeWindowStage(windowStage),
      (appKey: string, ok: (accessToken: string, expireTime: string) => void,
        fail: (code: string, msg: string) => void): void => {
        ns.Alibc.authorize({
          appName: APP_NAME,
          appLogoSrc: $r('app.media.startIcon'),
          appKey: appKey,
          onSuccess: (params): void => ok(params.accessToken, params.expireTime),
          onFailure: (code: string, msg: string): void => fail(code, msg)
        });
      },
      (onComplete: () => void): void => ns.Alibc.logout({ onComplete: onComplete }),
      (want: Want): boolean => ns.Alibc.onNewWant(want));
    let succeeded: boolean = false;
    const succeed: () => void = (): void => {
      if (!succeeded) {
        succeeded = true;
        this.initSucceeded(calls);
      }
    };
    const started: boolean = await ns.Alibc.init({
      context: context,
      onSuccess: (): void => {
        succeed();
        hilog.info(DOMAIN, TAG, 'init success window=%{public}s', String(this.windowSet));
        onSuccess();
      },
      onFailure: (code: number, msg: string): void => {
        hilog.warn(DOMAIN, TAG, 'init failure code=%{public}d msg_len=%{public}d', code, msg.length);
        onFailure(code, msg);
      }
    });
    hilog.info(DOMAIN, TAG, 'init resolved=%{public}s', String(started));
    if (started) {
      succeed();
    }
    onResolved(started);
  }
  private initSucceeded(calls: AlibcCalls): void {
    if (!this.wanted()) {
      return;
    }
    this.calls = calls;
    const windowStage: window.WindowStage | null = this.stage();
    if (windowStage !== null) {
      this.applyStage(calls, windowStage);
    }
  }
  private applyStage(calls: AlibcCalls, windowStage: window.WindowStage): void {
    if (!this.wanted()) {
      return;
    }
    try {
      calls.setWindowStage(windowStage);
      this.windowSet = true;
    } catch (e) {
      this.windowSet = false;
      hilog.warn(DOMAIN, TAG, '%{public}s', 'setAuthorizeWindowStage threw');
    }
  }
}
export class BaichuanVariant {
  private static windowStage: window.WindowStage | null = null;
  private static port: AlibcSdkPort | null = null;
  private static logic: SdkBaichuanAdapter | null = null;
  static linked(): boolean {
    return true;
  }
  static adapter(context: () => common.UIAbilityContext | null, account: () => string | null, onInitFailed: () => void,
    lateToken: (token: BaichuanAuthResult) => boolean): BaichuanAdapter {
    const existing: SdkBaichuanAdapter | null = BaichuanVariant.logic;
    if (existing !== null) {
      return existing;
    }
    const port: AlibcSdkPort = new AlibcSdkPort(context, (): window.WindowStage | null => BaichuanVariant.windowStage);
    const deps: SdkBaichuanDeps = new SdkBaichuanDeps(port, account);
    deps.onInitFailed = onInitFailed;
    deps.lateToken = lateToken;
    deps.diagnostics = (line: string): void => {
      hilog.info(DOMAIN, TAG, '%{public}s', line);
    };
    const logic: SdkBaichuanAdapter = new SdkBaichuanAdapter(deps);
    BaichuanVariant.port = port;
    BaichuanVariant.logic = logic;
    return logic;
  }
  static setWindowStage(windowStage: window.WindowStage): void {
    BaichuanVariant.windowStage = windowStage;
    BaichuanVariant.port?.windowStageChanged(windowStage);
  }
  static onNewWant(want: Want): boolean {
    const logic: SdkBaichuanAdapter | null = BaichuanVariant.logic;
    const port: AlibcSdkPort | null = BaichuanVariant.port;
    if (logic === null || port === null
      || !BaichuanWant.forwardToSdk(want.uri, AUTH_BACK_SCHEME_PREFIX, false, logic.isReady())) {
      return false;
    }
    const handled: boolean = port.onNewWant(want);
    hilog.info(DOMAIN, TAG, 'onNewWant auth back handled=%{public}s', String(handled));
    return handled;
  }
}
'''
INITIATOR_PIN = r'''
class InitiatorBaichuan implements BaichuanAdapter {
  private readonly inner: BaichuanAdapter;
  lateSink: (token: BaichuanAuthResult) => boolean = (_t: BaichuanAuthResult): boolean => false;
  constructor(inner: BaichuanAdapter) {
    this.inner = inner;
  }
  release(): void {
    this.lateSink = (_t: BaichuanAuthResult): boolean => false;
  }
  isReady(): boolean {
    return this.inner.isReady();
  }
  initialize(): boolean {
    return this.inner.initialize();
  }
  retryInitIfFailed(): boolean {
    return this.inner.retryInitIfFailed();
  }
  open(value: string): Promise<string> {
    return this.inner.open(value);
  }
  supportsSdkToken(): boolean {
    return this.inner.supportsSdkToken();
  }
  authorize(appKey: string, alive: () => boolean, permitted: () => boolean): Promise<BaichuanAuthResult> {
    const inner: BaichuanAdapter = this.inner;
    if (inner instanceof SdkBaichuanAdapter) {
      return (inner as SdkBaichuanAdapter).authorizeFor(appKey, alive, permitted,
        (token: BaichuanAuthResult): boolean => this.lateSink(token));
    }
    return inner.authorize(appKey, alive, permitted);
  }
  onSessionReset(): void {
    this.inner.onSessionReset();
  }
  onConsentWithdrawn(): void {
    this.inner.onConsentWithdrawn();
  }
}
'''
ASSEMBLY_PIN = r'''
  readonly baichuan: BaichuanAdapter = BaichuanVariant.adapter((): common.UIAbilityContext | null => this.abilityContext,
    (): string | null => AppNetwork.client?.sessionAccount() ?? null,
    (): void => this.executor.reportStartupInitFailed(),
    (_token: BaichuanAuthResult): boolean => false);
'''
VARIANT_IMPORT_PIN = "import { BaichuanVariant } from 'entry/ets/variant/BaichuanVariant';"
TOKEN_RE = re.compile(r"'(?:\\.|[^'\\\n])*'|\"(?:\\.|[^\"\\\n])*\"|`(?:\\.|[^`\\])*`|\s+|[\w$]+|"
                      r"\.\.\.|=>|===|!==|==|!=|<=|>=|&&|\|\||\?\?|\?\.|\+\+|--|.", re.DOTALL)
REGEX_LITERAL_RE = re.compile(r'/(?:\\.|\[(?:\\.|[^\]\\\n])*\]|[^/\\\n*\[])(?:\\.|\[(?:\\.|[^\]\\\n])*\]|[^/\\\n\[])*/[a-z]*')
REGEX_AFTER = {'(', '[', '{', '}', ',', ';', ':', '=', '=>', '!', '?', '&&', '||', '??', 'return', None}
WORD_RE = re.compile(r'[\w$]+$')
# 这些之后换行，后面就不再是它的一部分（自动分号、修饰符变成字段名）
NEWLINE_AFTER = {'return', 'throw', 'break', 'continue', 'yield', 'async', 'get', 'set', 'static', 'private', 'public', 'protected',
                 'readonly', 'abstract', 'override', 'declare', 'type', 'namespace', 'module'}
# 这些之前换行，前面那句就断开了
NEWLINE_BEFORE = {'++', '--', '!', '=>', 'as', 'satisfies', 'is'}
# 两个词之间换行含义不变的：前一个是这些，或后一个是这些
WORD_BREAK_OK_AFTER = {'const', 'let', 'var', 'await', 'new', 'class', 'interface', 'enum', 'function', 'typeof', 'void', 'delete', 'in', 'of',
                       'instanceof', 'extends', 'implements', 'case', 'else', 'do', 'try', 'finally', 'export', 'import', 'from', 'default',
                       'as'}
WORD_BREAK_OK_BEFORE = {'in', 'of', 'instanceof', 'extends', 'implements', 'from'}
NEWLINE = '\u00b6'


def tokens(code):
    """code（注释已去掉、注释里的换行还在）的记号列表：排版换行、缩进、尾逗号不算，含义会变的换行是一个 NEWLINE 记号。"""
    out, prev, broke, i = [], None, False, 0
    while i < len(code):
        m = REGEX_LITERAL_RE.match(code, i) if code[i] == '/' and prev in REGEX_AFTER else TOKEN_RE.match(code, i)
        tok, i = m.group(0), m.end()
        if tok.isspace():
            broke = broke or '\n' in tok or '\r' in tok or '\u2028' in tok or '\u2029' in tok
            continue
        if tok in (')', ']', '}') and len(out) > 1 and out[-1] == ',' and out[-2] not in ('[', ','):
            out.pop()
        if broke and prev is not None:
            words = bool(WORD_RE.match(prev)) and bool(WORD_RE.match(tok) or tok[0] in '\'"`')
            operand = bool(WORD_RE.match(prev)) or prev in (')', ']') or prev[0] in '\'"`'
            member = len(out) > 1 and out[-2] in ('.', '?.')
            if (prev in NEWLINE_AFTER and not member) or (tok in NEWLINE_BEFORE and operand) \
                    or (words and prev not in WORD_BREAK_OK_AFTER and tok not in WORD_BREAK_OK_BEFORE):
                out.append(NEWLINE)
        out.append(tok)
        prev, broke = tok, False
    return out


def joined(code):
    return ' ' + ' '.join(tokens(code)) + ' '


class Lexed:
    """一个源码文件经 lint.lex_scan（解析器）后的代码与类 / 方法范围；位置都在 code 坐标里（注释已换成空格）。"""

    def __init__(self, rel, result):
        self.rel = rel
        self.code = result['code']
        self.imports = result['imports']
        pairs, stack = {}, []
        for pos, ch in result['braces']:
            if ch == '{':
                stack.append(pos)
            elif not stack:
                raise ValueError('%s: 花括号配不上' % rel)
            else:
                pairs[stack.pop()] = pos
        if stack:
            raise ValueError('%s: 花括号配不上' % rel)
        self.pairs = pairs
        self.scopes = []  # (kind, name, name_pos, open, close)
        code = self.code
        for m in CLASS_RE.finditer(code):
            opens = [o for o in pairs if o > m.end()]
            if opens:
                o = min(opens)
                self.scopes.append(('class', m.group(1), m.start(1), o, pairs[o]))
        for m in METHOD_RE.finditer(code):
            if m.group(1) in NOT_METHOD:
                continue
            close = self.close_paren(m.end() - 1)
            if close is None:
                continue
            after = AFTER_PARAMS_RE.match(code, close + 1)
            if after and (after.end() - 1) in pairs:
                o = after.end() - 1
                self.scopes.append(('method', m.group(1), m.start(1), o, pairs[o]))

    def close_paren(self, i):
        depth = 0
        for j in range(i, len(self.code)):
            c = self.code[j]
            if c == '(':
                depth += 1
            elif c == ')':
                depth -= 1
                if depth == 0:
                    return j
        return None

    def line(self, pos):
        return self.code.count('\n', 0, pos) + 1

    def where(self, pos):
        """pos 所在的（最内层类名，最内层方法名）；不在任何类 / 方法里为 None。"""
        inner = {'class': None, 'method': None}
        for kind, name, _, o, c in self.scopes:
            if o < pos < c and (inner[kind] is None or o > inner[kind][1]):
                inner[kind] = (name, o)
        return tuple(inner[k][0] if inner[k] else None for k in ('class', 'method'))

    def bodies(self, cls, method):
        out = []
        for kind, name, _, o, c in self.scopes:
            if kind == 'method' and name == method and self.where(o)[0] == cls:
                out.append((o, c))
        return out

    def unconditional(self, body, pattern):
        """body（开、闭花括号位置）的最外层语句里 pattern 出现的位置：不在内层花括号里，也不是 if (…) / else / => 的单句，之前没有 return / throw
        （嵌套的箭头函数体里的不算）。"""
        out = []
        o, c = body
        for m in re.finditer(pattern, self.code[o + 1:c]):
            pos = o + 1 + m.start()
            inner = max(x for x, y in self.pairs.items() if x < pos < y)
            before = self.code[o + 1:pos]
            leaves = [o + 1 + r.start() for r in re.finditer(r'\b(?:return|throw)\b', before)]
            leaves = [r for r in leaves if not any(o < x < r < y and self.code[:x].rstrip().endswith('=>')
                                                   for x, y in self.pairs.items())]
            if inner == o and (not before.strip() or before.rstrip()[-1] in ';{}') and not leaves:
                out.append(pos)
        return out

    def definition_starts(self, name):
        return {p for kind, n, p, _, _ in self.scopes if kind == 'method' and n == name}


def lex_files(root, rels):
    rels = list(rels)
    texts = [(root / rel).read_text(encoding='utf-8') for rel in rels]
    results = lint_module().lex_scan(list(zip(rels, texts)))
    out, bad = {}, []
    for rel, res in zip(rels, results):
        if res.get('incomplete'):
            bad.append('W0 %s 解析不完整：%s' % (rel, res['incomplete']))
            continue
        try:
            out[rel] = Lexed(rel, res)
        except ValueError as e:
            bad.append('W0 %s' % e)
    return out, bad


def wiring_violations(root):
    """D10-3742 Q2：真绑定里的 Alibc.init 只在隐私同意之后、经「联盟」步骤可达。返回违规（空 = 接线成立）。"""
    v = []
    missing = [rel for rel in WIRING_FILES if not (root / rel).is_file()]
    if missing:
        return ['W0 缺文件 %s' % rel for rel in missing]
    product = []
    for p in product_source_files(root):
        rel = p.relative_to(root).as_posix()
        if p.suffix in ('.ets', '.ts') and rel not in WIRING_FILES \
                and WIRING_PREFILTER_RE.search(p.read_text(encoding='utf-8', errors='replace')):
            product.append(rel)
    lexed, bad = lex_files(root, WIRING_FILES + product)
    if bad:
        return bad
    sdk, adapter, trade, privacy, gate, ability, login = (lexed[r] for r in WIRING_FILES)

    def only_in(src, pattern, allowed, code, what, need=1):
        n = 0
        for m in re.finditer(pattern, src.code):
            n += 1
            at = src.where(m.start())
            if at not in allowed:
                v.append('%s %s:%d %s 出现在 %s（只许 %s）' % (code, src.rel, src.line(m.start()), what,
                                                            '.'.join(x or '?' for x in at), allowed))
        if n < need:
            v.append('%s %s 找不到 %s（接线测试没东西可证）' % (code, src.rel, what))

    load = {('AlibcSdkPort', 'load')}
    # W1 真绑定
    only_in(sdk, lint_module().SDK_INIT_RE.pattern, load, 'W1a', 'SDK 初始化调用')
    alibc_imports = [imp for imp in sdk.imports if imp.get('module') == '@ohos/alibc']
    load_bodies = sdk.bodies('AlibcSdkPort', 'load')
    load_lines = [(sdk.line(o), sdk.line(c)) for o, c in load_bodies]
    if not alibc_imports:
        v.append('W1b %s 找不到 @ohos/alibc 的动态导入' % sdk.rel)
    for imp in alibc_imports:
        if imp.get('kind') != 'dynamic' or not any(lo <= imp['line'] <= hi for lo, hi in load_lines):
            v.append('W1b %s:%d @ohos/alibc 是 %s 导入、不在 AlibcSdkPort.load 里（只许 load 里的动态导入）'
                     % (sdk.rel, imp['line'], imp.get('kind')))
    only_in(sdk, r'\.\s*load\s*\(', {('AlibcSdkPort', 'init')}, 'W1c', '对 load 的调用')
    if not any(re.match(r'[ \t]*private\s+async\s+load\b', sdk.code[sdk.code.rfind('\n', 0, p) + 1:])
               for p in sdk.definition_starts('load')):
        v.append('W1c %s AlibcSdkPort.load 不是 private async' % sdk.rel)
    only_in(sdk, r'\.\s*init\s*\(', load, 'W1d', '.init( 调用（本文件不得自己调端口 init）')
    if re.search(r'\bexport\s+(?:default\s+)?class\s+AlibcSdkPort\b', sdk.code):
        v.append('W1e %s 导出了 AlibcSdkPort（端口只许本文件 adapter() 交给 core 适配层）' % sdk.rel)
    only_in(sdk, r'\bnew\s+AlibcSdkPort\s*\(', {('BaichuanVariant', 'adapter')}, 'W1e', 'new AlibcSdkPort')

    # W2 core 适配层
    start_init = {('SdkBaichuanAdapter', 'startInit')}
    only_in(adapter, r'\bport\s*\??\.\s*init\s*\(', start_init, 'W2a', 'port.init 调用')
    for rel in product:
        only_in(lexed[rel], r'\bport\s*\??\.\s*init\s*\(', set(), 'W2a', 'port.init 调用', need=0)
    for src in (sdk, trade, privacy, gate, ability, login):
        only_in(src, r'\bport\s*\??\.\s*init\s*\(', set(), 'W2a', 'port.init 调用', need=0)
    only_in(adapter, r'\.\s*startInit\s*\(', {('SdkBaichuanAdapter', 'initialize'), ('SdkBaichuanAdapter', 'retryInitIfFailed')},
            'W2b', '对 startInit 的调用', need=2)
    if not any(re.match(r'[ \t]*private\s+startInit\b', adapter.code[adapter.code.rfind('\n', 0, p) + 1:])
               for p in adapter.definition_starts('startInit')):
        v.append('W2b %s startInit 不是 private' % adapter.rel)
    for method, guards in (('initialize', [WITHDRAWN_GUARD]), ('retryInitIfFailed', [WITHDRAWN_GUARD, FAILED_GUARD])):
        bodies = adapter.bodies('SdkBaichuanAdapter', method)
        if len(bodies) != 1:
            v.append('W2c %s SdkBaichuanAdapter.%s 有 %d 个定义' % (adapter.rel, method, len(bodies)))
            continue
        body = adapter.code[bodies[0][0]:bodies[0][1]]
        call = re.search(r'\.\s*startInit\s*\(', body)
        for guard in guards:
            g = re.search(guard, body)
            if call is None or g is None or g.start() > call.start():
                v.append('W2c %s SdkBaichuanAdapter.%s 调 startInit 之前缺守卫 %s' % (adapter.rel, method, guard[:40]))
    only_in(adapter, r'\binitState\s*=(?!=)\s*SdkBaichuanAdapter\s*\.\s*INIT_FAILED\b', start_init, 'W2d',
            '置 INIT_FAILED')
    if not re.search(r'private\s+initState\s*:\s*number\s*=\s*SdkBaichuanAdapter\.INIT_IDLE\s*;', adapter.code):
        v.append('W2d %s initState 不是 private、初值不是 INIT_IDLE' % adapter.rel)

    # W3 .initialize 只在两处
    init_allowed = {('AppTrade', 'initializeUnionSdk'), ('InitiatorBaichuan', 'initialize')}
    only_in(trade, r'\.\s*initialize\b', init_allowed, 'W3', '.initialize', need=2)
    for src in [sdk, adapter, privacy, gate, ability, login] + [lexed[r] for r in product]:
        only_in(src, r'\.\s*initialize\b', set(), 'W3', '.initialize', need=0)
    if not any(re.search(r'this\.baichuan\.initialize\(\)', trade.code[o:c]) for o, c in trade.bodies('AppTrade', 'initializeUnionSdk')):
        v.append('W3 %s AppTrade.initializeUnionSdk 里没有 this.baichuan.initialize()' % trade.rel)

    # W4 initializeUnionSdk 只挂在「联盟」步骤
    defs = trade.definition_starts('initializeUnionSdk')
    if len(defs) != 1 or trade.where(min(defs))[0] != 'AppTrade':
        v.append('W4 %s AppTrade.initializeUnionSdk 应恰有 1 个定义' % trade.rel)
    regs = [(m.start(), m.end()) for m in UNION_REGISTRATION_RE.finditer(privacy.code)]
    if len(regs) != 1:
        v.append('W4 %s 应恰有 1 处 registerInitStep(PrivacyInitSteps.UNION, (): void => AppTrade.shared.initializeUnionSdk())，实有 %d'
                 % (privacy.rel, len(regs)))
    for src in [sdk, adapter, trade, privacy, gate, ability, login] + [lexed[r] for r in product]:
        for m in re.finditer(r'\binitializeUnionSdk\b', src.code):
            if src is trade and m.start() in defs:
                continue
            if src is privacy and any(a <= m.start() < b for a, b in regs):
                continue
            v.append('W4 %s:%d initializeUnionSdk 的引用不在「联盟」步骤的登记里' % (src.rel, src.line(m.start())))

    # W5 PrivacyGate：步骤只在 onConsented 里执行，onConsented 先看同意
    if not re.search(r'private\s+readonly\s+steps\s*:', gate.code):
        v.append('W5 %s steps 不是 private readonly' % gate.rel)
    for m in re.finditer(r'\bthis\s*\.\s*steps\b', gate.code):
        rest = gate.code[m.end():]
        at = gate.where(m.start())
        if re.match(r'\s*\.\s*set\s*\(', rest) and at == ('PrivacyGate', 'registerInitStep'):
            continue
        if re.match(r'\s*\.\s*get\s*\(', rest) and (at == ('PrivacyGate', 'onConsented')
                                                   or re.match(r'\s*\.\s*get\s*\(\s*PrivacyInitSteps\s*\.\s*DEVICE_REGISTER\s*\)', rest)):
            continue
        v.append('W5 %s:%d 步骤表在 onConsented 以外被取用（%s）' % (gate.rel, gate.line(m.start()), '.'.join(x or '?' for x in at)))
    bodies = gate.bodies('PrivacyGate', 'onConsented')
    if len(bodies) != 1 or not re.match(CONSENT_GUARD, gate.code[bodies[0][0] + 1:bodies[0][1]]):
        v.append('W5 %s PrivacyGate.onConsented 第一句不是「没同意当前版本或还有弹窗就返回」' % gate.rel)
    elif not re.search(r'this\.steps\.get\(\s*name\s*\)', gate.code[bodies[0][0]:bodies[0][1]]):
        v.append('W5 %s PrivacyGate.onConsented 里没有按名执行步骤' % gate.rel)

    def squeeze(text):
        return re.sub(r'\s+', '', text)

    def body_of(src, cls, method, code):
        found = src.bodies(cls, method)
        if len(found) != 1:
            v.append('%s %s %s.%s 应恰有 1 个定义，实有 %d' % (code, src.rel, cls, method, len(found)))
            return ''
        return squeeze(src.code[found[0][0] + 1:found[0][1]])

    # W6 晚到令牌转发（AppTrade）
    if body_of(trade, 'InitiatorBaichuan', 'authorize', 'W6') != LATE_FORWARD_BODY:
        v.append('W6 %s InitiatorBaichuan.authorize 不是「把 this.lateSink 交给 authorizeFor」那一段' % trade.rel)
    if squeeze(trade.code).count('authorize(appKey:string,alive:()=>boolean,permitted:()=>boolean):Promise<BaichuanAuthResult>{'
                                 + LATE_FORWARD_BODY + '}') != 1:
        v.append('W6 %s InitiatorBaichuan.authorize 的参数不是 (appKey, alive, permitted)' % trade.rel)
    if body_of(trade, 'InitiatorBaichuan', 'constructor', 'W6') != 'this.inner=inner;':
        v.append('W6 %s InitiatorBaichuan 的构造函数不只是存 inner' % trade.rel)
    if body_of(trade, 'InitiatorBaichuan', 'release', 'W6') != 'this.lateSink=' + NO_SINK:
        v.append('W6 %s InitiatorBaichuan.release 没把接收方恢复成恒 false' % trade.rel)
    if squeeze(trade.code).count('lateSink:(token:BaichuanAuthResult)=>boolean=' + NO_SINK) != 1:
        v.append('W6 %s InitiatorBaichuan.lateSink 的初值不是恒 false' % trade.rel)
    if body_of(trade, 'AppTrade', 'initiatorBaichuan', 'W6') != 'returnnewInitiatorBaichuan(this.baichuan);':
        v.append('W6 %s initiatorBaichuan 不是每次新建一份包装' % trade.rel)
    only_in(trade, r'\bnew\s+InitiatorBaichuan\s*\(', {('AppTrade', 'initiatorBaichuan')}, 'W6', 'new InitiatorBaichuan')
    only_in(trade, r'\.\s*lateSink\s*=(?!=)', {('InitiatorBaichuan', 'release'), ('AppTrade', 'purchaseController'),
                                              ('AppTrade', 'authManageController')}, 'W6', '改接收方', need=3)
    purchase = body_of(trade, 'AppTrade', 'purchaseController', 'W6')
    for want in ('constbaichuan:InitiatorBaichuan=this.initiatorBaichuan();',
                 'this.tips,BuildVariant.webCodeAuthorizer(),baichuan);',
                 'constcontroller:OpenPurchaseController=newOpenPurchaseController(deps);'
                 'baichuan.lateSink=(token:BaichuanAuthResult):boolean=>controller.onLateSdkToken(token);'
                 'this.live.push(newLiveController(controller,baichuan));'):
        if want not in purchase:
            v.append('W6 %s purchaseController 里没有 %s' % (trade.rel, want))
    if len(re.findall(r'\blateSink\b', purchase)) != 1:
        v.append('W6 %s purchaseController 里 lateSink 应恰出现 1 次' % trade.rel)
    if 'if(l.controller===controller){l.baichuan.release();}' not in body_of(trade, 'AppTrade', 'release', 'W6'):
        v.append('W6 %s 购买页出栈时没有 release 它的包装' % trade.rel)

    # W7 撤回同意之后真绑定不碰 SDK
    if not body_of(sdk, 'AlibcSdkPort', 'load', 'W7').startswith(LOAD_HEAD):
        v.append('W7 %s load 动态导入回来没有先问 wanted 再往下走' % sdk.rel)
    if not body_of(sdk, 'AlibcSdkPort', 'initSucceeded', 'W7').startswith(INIT_SUCCEEDED_HEAD):
        v.append('W7 %s initSucceeded 第一句没有先问 wanted' % sdk.rel)
    if not body_of(sdk, 'AlibcSdkPort', 'applyStage', 'W7').startswith(APPLY_STAGE_HEAD):
        v.append('W7 %s applyStage 第一句没有先问 wanted' % sdk.rel)
    if not body_of(sdk, 'AlibcSdkPort', 'init', 'W7').startswith('this.wanted=wanted;'):
        v.append('W7 %s init 第一句没有存下 wanted' % sdk.rel)
    if 'privatewanted:()=>boolean=():boolean=>false;' not in squeeze(sdk.code):
        v.append('W7 %s wanted 的初值不是恒 false' % sdk.rel)
    only_in(sdk, r'\.\s*wanted\s*=(?!=)', {('AlibcSdkPort', 'init')}, 'W7', '改 wanted')
    only_in(sdk, r'\.\s*calls\s*=(?!=)', {('AlibcSdkPort', 'initSucceeded'), ('AlibcCalls', 'constructor')}, 'W7', '改 calls')
    only_in(sdk, r'\.\s*setWindowStage\s*\(', {('AlibcSdkPort', 'applyStage')}, 'W7', '交 windowStage')
    only_in(sdk, r'\.\s*setAuthorizeWindowStage\b', load, 'W7', 'setAuthorizeWindowStage')

    def always(src, cls, method, pattern, code, what):
        found = src.bodies(cls, method)
        if len(found) != 1 or len(src.unconditional(found[0], pattern)) != 1:
            v.append('%s %s %s.%s 里没有恰好一处无条件的 %s' % (code, src.rel, cls, method, what))

    # W8 前后台转发
    always(ability, 'EntryAbility', 'onForeground', r'AppTrade\.shared\.onAppForeground\(\);', 'W8', 'AppTrade.shared.onAppForeground()')
    always(ability, 'EntryAbility', 'onBackground', r'AppTrade\.shared\.onAppBackground\(\);', 'W8', 'AppTrade.shared.onAppBackground()')
    only_in(ability, r'\bAppTrade\s*\.\s*shared\s*\.\s*onAppForeground\b', {('EntryAbility', 'onForeground')}, 'W8', 'onAppForeground')
    only_in(ability, r'\bAppTrade\s*\.\s*shared\s*\.\s*onAppBackground\b', {('EntryAbility', 'onBackground')}, 'W8', 'onAppBackground')
    always(trade, 'AppTrade', 'onAppForeground', r'this\.baichuanForeground\(true\);', 'W8', 'baichuanForeground(true)')
    always(trade, 'AppTrade', 'onAppBackground', r'this\.baichuanForeground\(false\);', 'W8', 'baichuanForeground(false)')
    if len(re.findall(r'\.\s*baichuanForeground\b', trade.code)) != 2:
        v.append('W8 %s baichuanForeground 应恰有 2 处调用' % trade.rel)
    if body_of(trade, 'AppTrade', 'baichuanForeground', 'W8') != FOREGROUND_BODY:
        v.append('W8 %s baichuanForeground 不是「前台 onAppForeground、后台 onAppBackground」那一段' % trade.rel)

    # W9 会话结束三根线
    always(ability, 'EntryAbility', 'onCreate', r'AppTrade\.shared\.start\(this\.context\);', 'W9', 'AppTrade.shared.start(this.context)')
    always(trade, 'AppTrade', 'start', r'this\.composeBaichuan\(\);', 'W9', 'composeBaichuan()')
    if body_of(trade, 'AppTrade', 'composeBaichuan', 'W9') != COMPOSE_BODY:
        v.append('W9 %s composeBaichuan 不是「清理项、撤回同意、会话结束」那一段' % trade.rel)
    if 'privatebaichuanComposed:boolean=false;' not in squeeze(trade.code):
        v.append('W9 %s baichuanComposed 的初值不是 false' % trade.rel)
    only_in(trade, r'\bbaichuanComposed\s*=(?!=)', {('AppTrade', 'composeBaichuan')}, 'W9', '置 baichuanComposed')
    if body_of(trade, 'BaichuanSessionCleaner', 'clean', 'W9') != 'this.adapter.onSessionReset();returnPromise.resolve();':
        v.append('W9 %s BaichuanSessionCleaner.clean 没有转 onSessionReset' % trade.rel)
    if body_of(trade, 'BaichuanSessionCleaner', 'constructor', 'W9') != 'this.adapter=adapter;':
        v.append('W9 %s BaichuanSessionCleaner 的构造函数不只是存 adapter' % trade.rel)
    if not body_of(login, 'SessionEndNotifyingHost', 'sessionEnded', 'W9').startswith(SESSION_ENDED_HEAD):
        v.append('W9 %s SessionEndNotifyingHost.sessionEnded 没有转给 AppLogin.sessionEnded' % login.rel)
    if len(re.findall(r'\bthis\.hostInstance\s*=\s*new\s+SessionEndNotifyingHost\s*\(', login.code)) != 1 \
            or re.search(r'\bnew\s+RouterLoginHost\s*\(', login.code):
        v.append('W9 %s LoginService 的出口不是 SessionEndNotifyingHost' % login.rel)
    for src in (login, ability, privacy):
        only_in(src, r'\bAppLogin\s*\.\s*sessionEnded\s*=(?!=)', set(), 'W9', '改 AppLogin.sessionEnded', need=0)

    # W10 EntryAbility 的回跳与 windowStage
    if not body_of(ability, 'EntryAbility', 'onNewWant', 'W10').startswith('if(BaichuanVariant.onNewWant(want)){return;}'):
        v.append('W10 %s onNewWant 第一句不是先问 BaichuanVariant.onNewWant' % ability.rel)
    only_in(ability, r'\bBaichuanVariant\s*\.\s*onNewWant\b', {('EntryAbility', 'onNewWant')}, 'W10', 'BaichuanVariant.onNewWant')
    always(ability, 'EntryAbility', 'onWindowStageCreate', r'BaichuanVariant\.setWindowStage\(windowStage\);(?=\s*this\.loadRoot\(windowStage\);)',
           'W10', 'BaichuanVariant.setWindowStage(windowStage)（后面紧跟 loadRoot）')
    only_in(ability, r'\bBaichuanVariant\s*\.\s*setWindowStage\b', {('EntryAbility', 'onWindowStageCreate')}, 'W10', 'BaichuanVariant.setWindowStage')

    # W11 真绑定的 logout 失败去向与回调映射
    for method, pinned in (('logout', PORT_LOGOUT_BODY), ('authorize', PORT_AUTHORIZE_BODY), ('init', PORT_INIT_BODY)):
        if body_of(sdk, 'AlibcSdkPort', method, 'W11') != pinned:
            v.append('W11 %s AlibcSdkPort.%s 不是钉住的那一段' % (sdk.rel, method))
    if body_of(sdk, 'AlibcCalls', 'constructor', 'W11') != CALLS_CTOR_BODY:
        v.append('W11 %s AlibcCalls 的构造函数不只是原样存四个调用' % sdk.rel)
    load_body = body_of(sdk, 'AlibcSdkPort', 'load', 'W11')
    for what, pinned in LOAD_SEGMENTS:
        if load_body.count(pinned) != 1:
            v.append('W11 %s load 里 %s 应恰有 1 处钉住的写法，实有 %d' % (sdk.rel, what, load_body.count(pinned)))
    only_in(sdk, r'\bAlibc\s*(?:\?\s*)?\.\s*logout\b', load, 'W11', 'Alibc.logout')
    only_in(sdk, r'\bAlibc\s*(?:\?\s*)?\.\s*authorize\b', load, 'W11', 'Alibc.authorize')

    # W12a 真绑定整个文件
    got, want = tokens(sdk.code), tokens(SDK_FILE_PIN)
    if got != want:
        at = next((k for k, (x, y) in enumerate(zip(got, want)) if x != y), min(len(got), len(want)))
        v.append('W12a %s 与 SDK_FILE_PIN 不同，第一处：…%s… 钉的是 …%s…' % (
            sdk.rel, ' '.join(got[max(0, at - 6):at + 8]), ' '.join(want[max(0, at - 6):at + 8])))
    # W12b AppTrade 的装配与转发
    trade_text = joined(trade.code)
    for what, pinned in (('BaichuanVariant.adapter(…) 那一句', ASSEMBLY_PIN), ('InitiatorBaichuan 整个类', INITIATOR_PIN),
                         ('BaichuanVariant 的 import', VARIANT_IMPORT_PIN)):
        if trade_text.count(joined(pinned)) != 1:
            v.append('W12b %s 里 %s 应恰有 1 处钉住的写法' % (trade.rel, what))
    if tokens(trade.code).count('BaichuanVariant') != 2:
        v.append('W12b %s 里 BaichuanVariant 应只有 import 与装配两处' % trade.rel)
    if joined(ability.code).count(joined(VARIANT_IMPORT_PIN)) != 1:
        v.append('W12b %s 里 BaichuanVariant 的 import 应恰有 1 处钉住的写法' % ability.rel)
    # W12c 产品源码里的实现、继承、改名、new
    names = 'BaichuanAdapter|BaichuanSdkPort|SdkBaichuanAdapter|SdkBaichuanDeps|AlibcSdkPort|AlibcCalls|UnavailableBaichuan|InitiatorBaichuan|BaichuanVariant'
    adapters = {'common/core/src/main/ets/tradejump/Baichuan.ets', F_ADAPTER, F_TRADE}
    news = {'SdkBaichuanAdapter': [], 'SdkBaichuanDeps': [], 'AlibcSdkPort': [], 'AlibcCalls': []}
    ports, impls = [], []
    for p in sorted(set(product_source_files(root)) | set(module_root_sources(root))):
        if p.suffix not in ('.ets', '.ts'):
            continue
        rel = p.relative_to(root).as_posix()
        if rel.startswith(SDK_DIR) and rel != F_SDK:
            v.append('W12c %s 不该有（%s 只许一个文件）' % (rel, SDK_DIR))
        text = p.read_text(encoding='utf-8', errors='replace')
        if not re.search(r'\b(?:%s)\b' % names, text):
            continue
        code = strip_comments(text)
        ports += [rel] * len(re.findall(r'\bimplements\b[^{]*\bBaichuanSdkPort\b', code))
        impls += [rel] * len(re.findall(r'\bimplements\b[^{]*\bBaichuanAdapter\b', code))
        for m in re.finditer(r'\bextends\s+(?:\w+\s*\.\s*)*(?:%s)\b|\b(?:%s)\s+as\s+\w|\btype\s+\w+[^=;{}()]*=[^;{}]*\b(?:%s)\b'
                             % (names, names, names), code):
            v.append('W12c %s:%d 继承、改名或别名：%s' % (rel, code.count('\n', 0, m.start()) + 1, ' '.join(m.group(0).split())))
        for name in news:
            news[name] += [rel] * len(re.findall(r'\bnew\s+(?:\w+\s*\.\s*)*%s\b' % name, code))
    if ports != [F_SDK]:
        v.append('W12c BaichuanSdkPort 的实现应只有真绑定一处，实有 %s' % ports)
    if len(impls) != len(set(impls)) or not set(impls) <= adapters:
        v.append('W12c BaichuanAdapter 的实现应只有 %s 各一处，实有 %s' % (sorted(adapters), impls))
    for name, where in news.items():
        if where != [F_SDK]:
            v.append('W12c new %s 应只有真绑定一处，实有 %s' % (name, where))
    return v


class Wiring(unittest.TestCase):
    def test_w00_alibc_init_reachable_only_after_consent(self):
        self.assertEqual(wiring_violations(ROOT), [])


class TokensSelfTest(unittest.TestCase):
    """W12 的比法：含义会变的换行算数，排版换行不误红。"""

    def test_k01_meaningful_newlines_are_kept_and_formatting_ones_are_not(self):
        same = [('f(\n  a,\n  b,\n)', 'f(a, b)'), ('x\n  .y()\n  ?.z()', 'x.y()?.z()'), ('const a =\n  b;', 'const a = b;'),
                ('a &&\n  b', 'a && b'), ('a\n  && b', 'a && b'), ('a\n  ?? b', 'a ?? b'), ('(x): void =>\n  g(x)', '(x): void => g(x)'),
                ('}\nelse {', '} else {'), ('if (a)\n  return;', 'if (a) return;'), ('class A\n  implements B {', 'class A implements B {'),
                ('a;\n\n\nb;', 'a; b;'), ('f(g\n(x))', 'f(g(x))'), ('x.get\n(y)', 'x.get(y)'), ('[\n  a,\n]', '[a]')]
        for left, right in same:
            self.assertEqual(tokens(left), tokens(right), '只差排版：%s' % left)
        different = [('return\nx;', 'return x;'), ('return   \n  x;', 'return x;'), ('throw\nnew E();', 'throw new E();'),
                     ('a\n++b', 'a++b'), ('a\nas B', 'a as B'), ('a\n!.b', 'a!.b'), ('private\nx', 'private x'), ('static\nx', 'static x'),
                     ('async\nload()', 'async load()'), ('return\n(x)', 'return (x)'), ('a\nb', 'a b'), ('a;b', 'a b'),
                     ("'a b'", "'ab'"), ('/^[0-9] +$/', '/^[0-9]+$/'), ('+ +a', '++a'), ('[,]', '[]')]
        for left, right in different:
            self.assertNotEqual(tokens(left), tokens(right), '含义不同：%s' % left)

    def test_k02_reformatting_the_real_files_changes_nothing(self):
        lexed, bad = lex_files(ROOT, [F_SDK, F_TRADE])
        self.assertEqual(bad, [])
        literal = re.compile(r"('(?:\\.|[^'\\\n])*'|`(?:\\.|[^`\\])*`|(?<=\()/\^[^\n]*?\$/(?=\.))")

        def outside(code, change):
            return ''.join(part if k % 2 else change(part) for k, part in enumerate(literal.split(code)))

        def spread(part):
            part = re.sub(r'([({\[,])', r'\1\n      ', part)
            part = re.sub(r'([)\]}])', r'\n    \1', part)
            return re.sub(r'(=>|&&|\|\||(?<![=!<>])=(?![=>]))', r'\1\n        ', part)

        for rel in (F_SDK, F_TRADE):
            code = lexed[rel].code
            want = tokens(code)
            self.assertEqual(tokens(outside(code, spread)), want, rel)
            self.assertEqual(tokens(outside(code, lambda x: x.replace('\n', '\n\n          '))), want, rel)
            self.assertEqual(tokens(outside(code, lambda x: x.replace('\n', '\r\n'))), want, rel)
            self.assertEqual(tokens(outside(code, lambda x: re.sub(r'\(\s+', '(', re.sub(r',\s*\n\s*', ', ', x)))), want, rel)


class WiringSelfTest(unittest.TestCase):
    """把 7 个真实文件抄进临时树，逐条变异：每个变异都必须报出对应的 Wn（证明接线测试会拦）；不变异时 0 条。"""
    NOOP2 = '(): void => {}, (_c: number, _m: string): void => {}'
    SWAP = ("""    CALLS = new AlibcCalls(calls.setWindowStage, calls.authorize, (done: () => void): void => {
      try {
        calls.logout(done);
      } catch (e) {
        done();
      }
    }, calls.onNewWant);
""")
    SUB_PORT = """class QuietPort extends AlibcSdkPort {
  logout(onComplete: () => void): void {
    try {
      super.logout(onComplete);
    } catch (e) {
      onComplete();
    }
  }
}

"""
    SUB_ADAPTER = """class OpenAdapter extends SdkBaichuanAdapter {
  authorizeFor(appKey: string, alive: () => boolean, _permitted: () => boolean,
    lateSink: ((token: BaichuanAuthResult) => boolean) | null): Promise<BaichuanAuthResult> {
    return super.authorizeFor(appKey, alive, (): boolean => true, lateSink);
  }
}

"""
    MUTANTS = [
        ('adapter() 里就 init', 'W1a', F_SDK, '    const port: AlibcSdkPort = new AlibcSdkPort(',
         "    void import('@ohos/alibc').then((m) => m.Alibc.init({}));\n    const port: AlibcSdkPort = new AlibcSdkPort("),
        ('模块顶层静态 import', 'W1b', F_SDK, "import { hilog } from '@kit.PerformanceAnalysisKit';\n",
         "import { hilog } from '@kit.PerformanceAnalysisKit';\nimport { Alibc } from '@ohos/alibc';\n"),
        ('别的方法也调 load', 'W1c', F_SDK, '  windowStageChanged(windowStage: window.WindowStage): void {\n',
         '  windowStageChanged(windowStage: window.WindowStage): void {\n    void this.load(this.context()!, ' + NOOP2 + ');\n'),
        ('入口直接调端口 init', 'W1d', F_SDK, '    BaichuanVariant.windowStage = windowStage;\n',
         '    BaichuanVariant.windowStage = windowStage;\n    BaichuanVariant.port?.init(' + NOOP2 + ');\n'),
        ('导出端口类', 'W1e', F_SDK, 'class AlibcSdkPort implements', 'export class AlibcSdkPort implements'),
        ('适配层别处调 port.init', 'W2a', F_ADAPTER, '  supportsSdkToken(): boolean {\n',
         '  supportsSdkToken(): boolean {\n    this.deps.port.init(' + NOOP2 + ');\n'),
        ('别处起 startInit', 'W2b', F_ADAPTER, '  isReady(): boolean {\n', '  isReady(): boolean {\n    this.startInit(true);\n'),
        ('重试不看失败状态', 'W2c', F_ADAPTER, 'this.initState !== SdkBaichuanAdapter.INIT_FAILED || this.retried', 'this.retried'),
        ('initialize 不看撤回', 'W2c', F_ADAPTER, '  initialize(): boolean {\n    if (this.withdrawn) {\n      return false;\n    }\n',
         '  initialize(): boolean {\n'),
        ('失败状态在别处置位', 'W2d', F_ADAPTER, '    this.deps = deps;\n',
         '    this.deps = deps;\n    this.initState = SdkBaichuanAdapter.INIT_FAILED;\n'),
        ('start 里就 initialize', 'W3', F_TRADE, '    this.composeBaichuan();\n  }\n',
         '    this.composeBaichuan();\n    this.baichuan.initialize();\n  }\n'),
        ('别的文件调 initializeUnionSdk', 'W4', 'entry/src/main/ets/entryability/Early.ets', None,
         "import { AppTrade } from '../trade/AppTrade';\n\nexport function early(): void {\n  AppTrade.shared.initializeUnionSdk();\n}\n"),
        ('挂到推送步骤', 'W4', F_PRIVACY, 'registerInitStep(PrivacyInitSteps.UNION, (): void => AppTrade.shared.initializeUnionSdk())',
         'registerInitStep(PrivacyInitSteps.PUSH, (): void => AppTrade.shared.initializeUnionSdk())'),
        ('组合时直接调', 'W4', F_PRIVACY,
         'gate.registerInitStep(PrivacyInitSteps.UNION, (): void => AppTrade.shared.initializeUnionSdk());',
         'AppTrade.shared.initializeUnionSdk();'),
        ('onConsented 不看同意', 'W5', F_GATE,
         '    if (this.effectiveDecision() !== PrivacyDecision.CONSENTED || this.stage !== PrivacyPromptStage.NONE) {\n      return;\n    }\n'
         '    // 撤回写入还没落盘', '    // 撤回写入还没落盘'),
        ('别处执行联盟步骤', 'W5', F_GATE, '  now(): number {\n',
         '  now(): number {\n    this.steps.get(PrivacyInitSteps.UNION)?.();\n'),
        ('遍历步骤表', 'W5', F_GATE, '  now(): number {\n',
         '  now(): number {\n    this.steps.forEach((a: () => void): void => a());\n'),
        # 评审 r2 N5：晚到令牌转发
        ('不带接收方授权', 'W6', F_TRADE, """      return (inner as SdkBaichuanAdapter).authorizeFor(appKey, alive, permitted,
        (token: BaichuanAuthResult): boolean => this.lateSink(token));""", '      return inner.authorize(appKey, alive, permitted);'),
        # D10-3952：发起页的外跳许可原样转给适配层
        ('许可漏转', 'W6', F_TRADE, 'authorizeFor(appKey, alive, permitted,', 'authorizeFor(appKey, alive,'),
        ('许可转成恒真', 'W6', F_TRADE, 'authorizeFor(appKey, alive, permitted,', 'authorizeFor(appKey, alive, (): boolean => true,'),
        ('许可转成 alive', 'W6', F_TRADE, 'authorizeFor(appKey, alive, permitted,', 'authorizeFor(appKey, alive, alive,'),
        ('桩那一路漏转许可', 'W6', F_TRADE, 'return inner.authorize(appKey, alive, permitted);', 'return inner.authorize(appKey, alive);'),
        ('转发不收许可', 'W6', F_TRADE, 'authorize(appKey: string, alive: () => boolean, permitted: () => boolean)',
         'authorize(appKey: string, alive: () => boolean, _p: () => boolean, permitted: () => boolean = (): boolean => true)'),
        ('接收方写成恒 false', 'W6', F_TRADE, 'boolean => this.lateSink(token));', 'boolean => false);'),
        ('接收方传 null', 'W6', F_TRADE, '(token: BaichuanAuthResult): boolean => this.lateSink(token));', 'null);'),
        ('条件反写', 'W6', F_TRADE, 'if (inner instanceof SdkBaichuanAdapter) {', 'if (!(inner instanceof SdkBaichuanAdapter)) {'),
        ('购买页不接接收方', 'W6', F_TRADE,
         '    baichuan.lateSink = (token: BaichuanAuthResult): boolean => controller.onLateSdkToken(token);\n', ''),
        ('购买页接收方接成恒 false', 'W6', F_TRADE,
         'boolean => controller.onLateSdkToken(token);', 'boolean => false;'),
        ('购买页不用自己的包装', 'W6', F_TRADE, 'this.tips, BuildVariant.webCodeAuthorizer(), baichuan);',
         'this.tips, BuildVariant.webCodeAuthorizer(), this.baichuan);'),
        ('共用一份包装', 'W6', F_TRADE, '    return new InitiatorBaichuan(this.baichuan);',
         '    this.authManageBaichuan = this.authManageBaichuan ?? new InitiatorBaichuan(this.baichuan);\n'
         '    return this.authManageBaichuan;'),
        ('release 不恢复', 'W6', F_TRADE, """  release(): void {
    this.lateSink = (_t: BaichuanAuthResult): boolean => false;
""", '  release(): void {\n'),
        ('购买页出栈不 release', 'W6', F_TRADE, '        l.baichuan.release();\n', ''),
        ('接完马上 release', 'W6', F_TRADE, '    baichuan.lateSink = (token: BaichuanAuthResult): boolean => controller.onLateSdkToken(token);\n',
         '    baichuan.lateSink = (token: BaichuanAuthResult): boolean => controller.onLateSdkToken(token);\n    baichuan.release();\n'),
        # 评审 r2 N2：撤回之后不碰 SDK
        ('导入回来不问 wanted', 'W7', F_SDK, """    if (!this.wanted()) {
      // 导入期间撤回了同意""", """    if (false) {
      // 导入期间撤回了同意"""),
        ('initSucceeded 不问 wanted', 'W7', F_SDK, """  private initSucceeded(calls: AlibcCalls): void {
    if (!this.wanted()) {
      return;
    }
""", '  private initSucceeded(calls: AlibcCalls): void {\n'),
        ('applyStage 不问 wanted', 'W7', F_SDK, """  private applyStage(calls: AlibcCalls, windowStage: window.WindowStage): void {
    if (!this.wanted()) {
      return;
    }
""", '  private applyStage(calls: AlibcCalls, windowStage: window.WindowStage): void {\n'),
        ('不存 wanted', 'W7', F_SDK, '    this.wanted = wanted;\n', ''),
        ('wanted 缺省为真', 'W7', F_SDK, 'private wanted: () => boolean = (): boolean => false;',
         'private wanted: () => boolean = (): boolean => true;'),
        ('别处改 wanted', 'W7', F_SDK, '  windowStageChanged(windowStage: window.WindowStage): void {\n',
         '  windowStageChanged(windowStage: window.WindowStage): void {\n    this.wanted = (): boolean => true;\n'),
        ('绕过 applyStage 交 windowStage', 'W7', F_SDK, '      this.applyStage(calls, windowStage);\n    }\n  }\n\n  onNewWant',
         '      calls.setWindowStage(windowStage);\n    }\n  }\n\n  onNewWant'),
        # D10-3927：前后台转发
        ('Ability 回前台不转', 'W8', F_ABILITY, '    AppTrade.shared.onAppForeground();\n', ''),
        ('Ability 进后台不转', 'W8', F_ABILITY, '    AppTrade.shared.onAppBackground();\n', ''),
        ('Ability 回前台有条件才转', 'W8', F_ABILITY, '    AppTrade.shared.onAppForeground();\n',
         '    if (this.environmentReady !== null) AppTrade.shared.onAppForeground();\n'),
        ('Ability 进后台提前返回', 'W8', F_ABILITY, '    AppTrade.shared.onAppBackground();\n',
         '    if (this.environmentReady === null) {\n      return;\n    }\n    AppTrade.shared.onAppBackground();\n'),
        ('Ability 前后台接反', 'W8', F_ABILITY, 'AppTrade.shared.onAppForeground();', 'AppTrade.shared.onAppBackground();'),
        ('AppTrade 回前台不转', 'W8', F_TRADE, '    this.baichuanForeground(true);\n', ''),
        ('AppTrade 进后台传反', 'W8', F_TRADE, 'this.baichuanForeground(false);', 'this.baichuanForeground(true);'),
        ('baichuanForeground 分支接反', 'W8', F_TRADE, '    if (foreground) {', '    if (!foreground) {'),
        ('baichuanForeground 条件反写', 'W8', F_TRADE, 'if (!(core instanceof SdkBaichuanAdapter)) {', 'if (core instanceof SdkBaichuanAdapter) {'),
        # D10-3927：会话结束三根线
        ('切环境不登记清理项', 'W9', F_TRADE, '    AppConfig.cleaners.register(new BaichuanSessionCleaner(this.baichuan));\n', ''),
        ('撤回同意不接', 'W9', F_TRADE,
         "    AppConfig.cleaners.setOnWithdrawal('baichuan_consent', (): void => this.baichuan.onConsentWithdrawn());\n", ''),
        ('撤回同意接成会话结束', 'W9', F_TRADE, '(): void => this.baichuan.onConsentWithdrawn());', '(): void => this.baichuan.onSessionReset());'),
        ('退出登录不接', 'W9', F_TRADE, '    AppLogin.sessionEnded = (): void => this.baichuan.onSessionReset();\n', ''),
        ('start 不组合', 'W9', F_TRADE, '    this.abilityContext = context;\n    this.composeBaichuan();\n', '    this.abilityContext = context;\n'),
        ('组合标记缺省为真', 'W9', F_TRADE, 'private baichuanComposed: boolean = false;', 'private baichuanComposed: boolean = true;'),
        ('清理项什么都不做', 'W9', F_TRADE, '    this.adapter.onSessionReset();\n', ''),
        ('Ability 不 start', 'W9', F_ABILITY, '    AppTrade.shared.start(this.context);\n', ''),
        ('登录出口不通知', 'W9', F_LOGIN, '      AppLogin.sessionEnded();\n', ''),
        ('登录出口换回 RouterLoginHost', 'W9', F_LOGIN, 'this.hostInstance = new SessionEndNotifyingHost(', 'this.hostInstance = new RouterLoginHost('),
        # D10-3927：EntryAbility 的回跳与 windowStage
        ('热启动不问 SDK', 'W10', F_ABILITY, '    if (BaichuanVariant.onNewWant(want)) {\n      return;\n    }\n', ''),
        ('SDK 认了还往下走', 'W10', F_ABILITY, '    if (BaichuanVariant.onNewWant(want)) {\n      return;\n    }\n', '    BaichuanVariant.onNewWant(want);\n'),
        ('条件反写就返回', 'W10', F_ABILITY, 'if (BaichuanVariant.onNewWant(want)) {', 'if (!BaichuanVariant.onNewWant(want)) {'),
        ('冷启动也交 SDK', 'W10', F_ABILITY, '    AppRouting.shared.handleWant(want);\n',
         '    BaichuanVariant.onNewWant(want);\n    AppRouting.shared.handleWant(want);\n'),
        ('不交 windowStage', 'W10', F_ABILITY, '    BaichuanVariant.setWindowStage(windowStage);\n', ''),
        ('装完首页才交 windowStage', 'W10', F_ABILITY, '    BaichuanVariant.setWindowStage(windowStage);\n    this.loadRoot(windowStage);\n',
         '    this.loadRoot(windowStage);\n    BaichuanVariant.setWindowStage(windowStage);\n'),
        ('有条件才交 windowStage', 'W10', F_ABILITY, '    BaichuanVariant.setWindowStage(windowStage);\n',
         '    if (BaichuanVariant.linked()) {\n      BaichuanVariant.setWindowStage(windowStage);\n    }\n'),
        # 安卓 r3 R3-2 对到鸿蒙：真绑定的 logout 失败去向与回调映射（L1–L8 是 fix-r3-handback.md 里实测没人拦的 8 处）
        ('L1 没初始化的 logout 回 onComplete', 'W11', F_SDK, "      throw new Error('baichuan sdk not initialized');",
         '      onComplete();\n      return;'),
        ('L2 logout 抛错吞掉并回 onComplete', 'W11', F_SDK, """    calls.logout((): void => {
      hilog.info(DOMAIN, TAG, '%{public}s', 'logout complete');
      onComplete();
    });
""", """    try {
      calls.logout((): void => {
        hilog.info(DOMAIN, TAG, '%{public}s', 'logout complete');
        onComplete();
      });
    } catch (e) {
      onComplete();
    }
"""),
        ('L3 不等 SDK 就回 onComplete', 'W11', F_SDK, """'logout complete');
      onComplete();
    });
""", """'logout complete');
    });
    onComplete();
"""),
        ('L4 不调 Alibc.logout', 'W11', F_SDK, 'ns.Alibc.logout({ onComplete: onComplete }),', 'onComplete(),'),
        ('L5 授权失败交成成功', 'W11', F_SDK, '      onFailure(code, msg);\n    });\n  }\n\n  logout',
         "      onSuccess('x', '7200');\n    });\n  }\n\n  logout"),
        ('L6 没初始化时授权不回报', 'W11', F_SDK, "      onFailure(AUTH_NOT_INIT, '');\n", ''),
        ('L7 没有 context 不回报', 'W11', F_SDK, "      onFailure(INIT_NO_CONTEXT, '');\n", ''),
        ('L8 init 失败不回报', 'W11', F_SDK, '        onFailure(code, msg);\n      }\n    });\n    // Promise',
         '      }\n    });\n    // Promise'),
        ('load 里的授权失败映射成成功', 'W11', F_SDK, 'onFailure: (code: string, msg: string): void => fail(code, msg)',
         'onFailure: (code: string, msg: string): void => ok(code, msg)'),
        ('init 成功不回报', 'W11', F_SDK, 'String(this.windowSet));\n        onSuccess();\n', 'String(this.windowSet));\n'),
        ('AlibcCalls 换掉 logout', 'W11', F_SDK, '    this.logout = logout;\n',
         '    this.logout = (onComplete: () => void): void => onComplete();\n'),
        # 评审 r3 R3-1：W11 的交接处（①–⑥，⑥ 两处）。old 是列表时逐对替换（每个锚点都要恰好一处）
        ('① initSucceeded 存下之后再换', 'W12a', F_SDK, '    this.calls = calls;\n',
         '    this.calls = calls;\n' + SWAP.replace('CALLS', 'this.calls')),
        ('② load 交出去之前换成不调 logout 的', 'W12a', F_SDK, '        this.initSucceeded(calls);\n',
         '        this.initSucceeded(new AlibcCalls(calls.setWindowStage, calls.authorize,\n'
         '          (done: () => void): void => done(), calls.onNewWant));\n'),
        ('③ 钉住的那行留作死代码', 'W12a', F_SDK, [
            ('    const calls: AlibcCalls = new AlibcCalls(\n', '    const kept: ((onComplete: () => void) => void)[] = [\n'),
            ('      (windowStage: window.WindowStage): void => ns.Alibc.setAuthorizeWindowStage(windowStage),\n', ''),
            ('ns.Alibc.logout({ onComplete: onComplete }),\n', 'ns.Alibc.logout({ onComplete: onComplete }),\n    ];\n'
             '    const calls: AlibcCalls = new AlibcCalls((w: window.WindowStage): void => ns.Alibc.setAuthorizeWindowStage(w),\n'
             '      (k: string, o: (a: string, b: string) => void, f: (c: string, m: string) => void): void => {\n      },\n'
             '      (done: () => void): void => done(),\n')], None),
        ('④ 端口的子类吞掉 logout', 'W12a', F_SDK, [
            ('export class BaichuanVariant {', SUB_PORT + 'export class BaichuanVariant {'),
            ('    const port: AlibcSdkPort = new AlibcSdkPort(context, ',
             '    const kept: AlibcSdkPort = new AlibcSdkPort(context, (): window.WindowStage | null => null);\n'
             '    const port: AlibcSdkPort = new QuietPort(context, ')], None),
        ('⑤ 适配层的子类不核许可', 'W12c', F_SDK, [
            ('export class BaichuanVariant {', SUB_ADAPTER + 'export class BaichuanVariant {'),
            ('new SdkBaichuanAdapter(deps)', 'new OpenAdapter(deps)')], None),
        ('⑥ 真绑定里账号写成常量', 'W12a', F_SDK, 'new SdkBaichuanDeps(port, account);', "new SdkBaichuanDeps(port, (): string | null => 'x');"),
        ('⑥ AppTrade 里账号写成常量', 'W12b', F_TRADE, '(): string | null => AppNetwork.client?.sessionAccount() ?? null,',
         "(): string | null => 'x',"),
        # 等价写法：改名导入、继承、代理对象、先存后换、类型别名
        ('改名导入再继承', 'W12c', F_SDK, [
            ('SdkBaichuanAdapter, SdkBaichuanDeps\n', 'SdkBaichuanAdapter, SdkBaichuanAdapter as Base, SdkBaichuanDeps\n'),
            ('export class BaichuanVariant {', SUB_ADAPTER.replace('extends SdkBaichuanAdapter', 'extends Base') + 'export class BaichuanVariant {'),
            ('new SdkBaichuanAdapter(deps)', 'new OpenAdapter(deps)')], None),
        ('别的文件改名再导出', 'W12c', 'entry/src/main/ets/trade/Alias.ets', None, "export { SdkBaichuanAdapter as Base } from 'core';\n"),
        ('类型别名', 'W12c', 'entry/src/main/ets/trade/Alias.ets', None,
         "import { BaichuanAdapter } from 'core';\n\nexport type Base = BaichuanAdapter;\n"),
        ('别的文件继承适配层', 'W12c', 'entry/src/main/ets/trade/Open.ets', None,
         "import { SdkBaichuanAdapter } from 'core';\n\nexport class Open extends SdkBaichuanAdapter {\n}\n"),
        ('别的文件经命名空间另 new 一个', 'W12c', 'entry/src/main/ets/trade/Open.ets', None,
         "import * as core from 'core';\n\nexport const other: core.BaichuanAdapter = new core.SdkBaichuanAdapter(null!);\n"),
        ('别的文件写适配层的代理', 'W12c', 'entry/src/main/ets/trade/Proxy.ets', None,
         "import { BaichuanAdapter } from 'core';\n\nexport abstract class Proxy implements BaichuanAdapter {\n}\n"),
        ('AppTrade 把适配层包一层', 'W12b', F_TRADE, [
            ('readonly baichuan: BaichuanAdapter = BaichuanVariant.adapter(', 'readonly baichuan: BaichuanAdapter = wrap(BaichuanVariant.adapter('),
            ('    (_token: BaichuanAuthResult): boolean => false);', '    (_token: BaichuanAuthResult): boolean => false));')], None),
        ('AppTrade 先存后换', 'W12b', F_TRADE, [
            ('readonly baichuan: BaichuanAdapter = BaichuanVariant.adapter(', 'readonly raw: BaichuanAdapter = BaichuanVariant.adapter('),
            ('    (_token: BaichuanAuthResult): boolean => false);',
             '    (_token: BaichuanAuthResult): boolean => false);\n  readonly baichuan: BaichuanAdapter = wrap(this.raw);')], None),
        ('AppTrade 改名导入', 'W12b', F_TRADE, 'import { BaichuanVariant } from', 'import { Other as BaichuanVariant } from'),
        ('EntryAbility 改名导入', 'W12b', F_ABILITY, 'import { BaichuanVariant } from', 'import { Other as BaichuanVariant } from'),
        ('转发类的 supportsSdkToken 恒真', 'W12b', F_TRADE, '    return this.inner.supportsSdkToken();', '    return true;'),
        ('端口文件里写端口的代理', 'W12c', F_SDK, 'export class BaichuanVariant {',
         'abstract class QuietPort implements BaichuanSdkPort {\n}\n\nexport class BaichuanVariant {'),
        ('adapter() 里返回代理', 'W12a', F_SDK, '    BaichuanVariant.logic = logic;\n    return logic;', '    BaichuanVariant.logic = logic;\n    return quiet(logic);'),
        ('adapter() 里先存后换 logic', 'W12a', F_SDK, '    BaichuanVariant.logic = logic;\n',
         '    BaichuanVariant.logic = logic;\n    BaichuanVariant.logic = BaichuanVariant.swap(logic);\n'),
        ('windowStageChanged 里换 calls', 'W12a', F_SDK, '      this.applyStage(calls, windowStage);\n    }\n  }\n\n  onNewWant',
         '      this.applyStage(calls, windowStage);\n      this.swap();\n    }\n  }\n\n  onNewWant'),
        ('SDK 目录多一个文件', 'W12c', 'entry/src/baichuan_sdk/ets/variant/Extra.ets', None, 'export const extra: number = 1;\n'),
        # 评审 r3 R3-2
        ('R3-2① load 里 ok / fail 形参名对调', 'W12a', F_SDK, [
            ('(appKey: string, ok: (accessToken', '(appKey: string, fail: (accessToken'),
            ('        fail: (code: string, msg: string) => void): void => {', '        ok: (code: string, msg: string) => void): void => {')], None),
        ('R3-2② authorize 两个回调形参名对调', 'W12a', F_SDK,
         '  authorize(appKey: string, onSuccess: (accessToken: string, expireTime: string) => void,\n    onFailure: (code: string, msg: string) => void): void {',
         '  authorize(appKey: string, onFailure: (accessToken: string, expireTime: string) => void,\n    onSuccess: (code: string, msg: string) => void): void {'),
        ('R3-2③ onNewWant 不看就绪', 'W12a', F_SDK, 'false, logic.isReady())', 'false, true)'),
        ('R3-2④ windowReady 恒真', 'W12a', F_SDK, '    return this.windowSet;', '    return true;'),
        ('R3-2④ 没有 windowStage 也算好了', 'W12a', F_SDK, '    if (windowStage !== null) {\n      this.applyStage(calls, windowStage);\n    }',
         '    if (windowStage !== null) {\n      this.applyStage(calls, windowStage);\n    }\n    this.windowSet = true;'),
        ('没初始化的授权码换字面量', 'W12a', F_SDK, "'AUTH_NOT_INIT';", "'AUTH_USER_CANCEL';"),
        # 含义会因换行改变的写法
        ('return 换行', 'W12a', F_SDK, '    return this.windowSet;', '    return\n    this.windowSet;'),
        ('return 后面是带换行的块注释', 'W12a', F_SDK, '    return this.windowSet;', '    return /*\n    */ this.windowSet;'),
        ('throw 换行', 'W12a', F_SDK, "      throw new Error(", "      throw\n      new Error("),
        ('修饰符换行', 'W12a', F_SDK, '  private windowSet: boolean = false;', '  private\n  windowSet: boolean = false;'),
        ('async 换行', 'W12a', F_SDK, '  private async load(', '  private async\n  load('),
        ('AppTrade 转发类 return 换行', 'W12b', F_TRADE, '    return inner.authorize(appKey, alive, permitted);',
         '    return\n    inner.authorize(appKey, alive, permitted);'),
        ('别处另调 Alibc.logout', 'W11', F_SDK, '    this.calls = calls;\n    const windowStage',
         "    this.calls = calls;\n    void import('@ohos/alibc').then((m) => m.Alibc.logout({}));\n    const windowStage"),
    ]

    def copy_tree(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        for rel in WIRING_FILES:
            (root / rel).parent.mkdir(parents=True, exist_ok=True)
            (root / rel).write_text((ROOT / rel).read_text(encoding='utf-8'), encoding='utf-8')
        return root

    def test_x00_unmutated_copy_is_clean(self):
        self.assertEqual(wiring_violations(self.copy_tree()), [])

    def test_x01_each_mutant_is_caught(self):
        for label, code, rel, old, new in self.MUTANTS:
            with self.subTest(mutant=label):
                root = self.copy_tree()
                path = root / rel
                if old is None:
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_text(new, encoding='utf-8')
                elif isinstance(old, list):
                    # 一个变异含多处替换（评审 r3 R3-1）
                    text = path.read_text(encoding='utf-8')
                    for a, b in old:
                        self.assertEqual(text.count(a), 1, '变异锚点不唯一或不在了：%s' % a[:60])
                        text = text.replace(a, b)
                    path.write_text(text, encoding='utf-8')
                else:
                    text = path.read_text(encoding='utf-8')
                    self.assertEqual(text.count(old), 1, '变异锚点不唯一或不在了：%s' % old[:60])
                    path.write_text(text.replace(old, new), encoding='utf-8')
                found = wiring_violations(root)
                codes = {f.split(' ', 1)[0] for f in found}
                self.assertIn(code, codes, '%s 没报 %s：%s' % (label, code, found))
                self.assertNotIn('W0', codes, found)


ENTRY_HOME_SKILL = {'entities': ['entity.system.home'], 'actions': ['ohos.want.action.home']}
SEND_DATA_SKILL = {'actions': ['ohos.want.action.sendData'],
                   'uris': [{'scheme': 'file', 'utd': 'general.plain-text', 'maxFileSupported': 1},
                            {'scheme': 'file', 'utd': 'general.hyperlink', 'maxFileSupported': 1}]}
DEBUG_SKILL = {'actions': ['ohos.want.action.viewData'], 'uris': [{'scheme': 'couli-debug', 'host': 'r'}]}
OWN_SKILL = {'actions': ['ohos.want.action.viewData'], 'uris': [{'scheme': 'couli', 'host': 'r'}]}
ALIBC_DEP = {'moduleName': 'alibc', 'versionCode': 1000000}


def module_json(extra_skills=(), queries=None, deps=None, ability='EntryAbility', base_skills=True):
    skills = ([ENTRY_HOME_SKILL, SEND_DATA_SKILL] if base_skills else []) + list(extra_skills)
    module = {'name': 'entry', 'type': 'entry', 'abilities': [{'name': ability, 'skills': skills}]}
    if queries is not None:
        module['querySchemes'] = queries
    if deps is not None:
        module['dependencies'] = deps
    return {'app': {'bundleName': 'com.couli.hm'}, 'module': module}


def scheme_skill(scheme):
    return {'actions': ['ohos.want.action.viewData'], 'uris': [{'scheme': scheme}]}


class ModuleSurface(unittest.TestCase):
    def hap(self, content):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        path = Path(tmp.name) / 'entry-default-signed.hap'
        with zipfile.ZipFile(path, 'w') as z:
            z.writestr('module.json', content if isinstance(content, str) else json.dumps(content))
            z.writestr('ets/modules.abc', b'\0')
        return str(path)

    def run_surface(self, content, product, *extra):
        r = subprocess.run([sys.executable, '-I', str(SURFACE), '--hap', self.hap(content), '--product', product] + list(extra),
                           capture_output=True, text=True)
        return r.returncode, r.stdout + r.stderr

    def assertPass(self, content, product, *extra):
        rc, out = self.run_surface(content, product, *extra)
        self.assertEqual(rc, 0, out)

    def assertViolation(self, code, content, product, *extra):
        rc, out = self.run_surface(content, product, *extra)
        self.assertEqual(rc, 1, out)
        self.assertRegex(out, r'(?m)^' + code + r'\b', out)

    # ---- 正例（骨架上就绿）
    def test_p01_release_baseline(self):
        self.assertPass(module_json(), 'default')

    def test_p02_staging_baseline_with_debug_scheme(self):
        self.assertPass(module_json([DEBUG_SKILL]), 'staging')

    def test_p03_sdk_staging_with_generated_declarations(self):
        self.assertPass(module_json([DEBUG_SKILL, scheme_skill('taobaooauth12345678')], ['tbopen', 'tbaccount34692017'],
                                    [ALIBC_DEP]),
                        'staging', '--sdk', '--skill-scheme', 'taobaooauth12345678',
                        '--query-scheme', 'tbopen', '--query-scheme', 'tbaccount34692017')

    def test_p04_sdk_staging_before_generator(self):
        # 契约线的生成器还没落地：带包 staging 只多一项 alibc 依赖
        self.assertPass(module_json([DEBUG_SKILL], None, [ALIBC_DEP]), 'staging', '--sdk')

    def test_e01_unreadable_hap_is_usage_error(self):
        rc, out = self.run_surface('{not json', 'default')
        self.assertEqual(rc, 2, out)

    # ---- 反例（骨架上由断言变红）
    def test_n01_no_entry_ability(self):
        self.assertViolation('M1', module_json(ability='OtherAbility'), 'default')

    def test_n02_release_with_debug_scheme(self):
        self.assertViolation('M2', module_json([DEBUG_SKILL]), 'default')

    def test_n03_staging_without_debug_scheme(self):
        self.assertViolation('M2', module_json(), 'staging')

    def test_n04_unexpected_scheme(self):
        self.assertViolation('M2', module_json([scheme_skill('https')]), 'default')
        self.assertViolation('M2', module_json([DEBUG_SKILL, scheme_skill('couli')]), 'staging')

    def test_p05_release_with_own_scheme(self):
        self.assertPass(module_json([OWN_SKILL]), 'default', '--skill-scheme', 'couli')

    def test_n12_own_scheme_scope_is_exact(self):
        def own(uri, actions=('ohos.want.action.viewData',)):
            return {'actions': list(actions), 'uris': [uri]}
        for bad in ([scheme_skill('couli')], [OWN_SKILL, OWN_SKILL], [OWN_SKILL, scheme_skill('couli')],
                    [OWN_SKILL, own({'scheme': 'COULI', 'host': 'r'})],
                    [own({'scheme': 'couli', 'host': '*'})], [own({'scheme': 'couli', 'host': 'r', 'pathStartWith': 'x'})],
                    [own({'scheme': 'couli', 'host': 'r'}, ('ohos.want.action.viewData', 'ohos.want.action.sendData'))]):
            self.assertViolation('M6', module_json(bad), 'default', '--skill-scheme', 'couli')
        self.assertViolation('M6', module_json([scheme_skill('couli-debug')]), 'staging')
        self.assertViolation('M2', module_json(), 'default', '--skill-scheme', 'couli')

    def test_n05_expected_scheme_missing(self):
        self.assertViolation('M2', module_json([DEBUG_SKILL], None, [ALIBC_DEP]), 'staging', '--sdk',
                             '--skill-scheme', 'taobaooauth12345678')

    def test_n06_send_data_file_scheme_missing(self):
        self.assertViolation('M2', module_json([ENTRY_HOME_SKILL], base_skills=False), 'default')

    def test_n07_query_schemes_mismatch(self):
        self.assertViolation('M3', module_json([DEBUG_SKILL], ['tbopen'], [ALIBC_DEP]), 'staging', '--sdk')
        self.assertViolation('M3', module_json([DEBUG_SKILL], [], [ALIBC_DEP]), 'staging', '--sdk', '--query-scheme', 'tbopen')
        self.assertViolation('M3', module_json([DEBUG_SKILL], ['tbopen', 'tbopen'], [ALIBC_DEP]), 'staging', '--sdk',
                             '--query-scheme', 'tbopen')

    def test_n08_too_many_query_schemes(self):
        many = ['q%02d' % i for i in range(51)]
        args = []
        for q in many:
            args += ['--query-scheme', q]
        self.assertViolation('M3', module_json([DEBUG_SKILL], many, [ALIBC_DEP]), 'staging', '--sdk', *args)

    def test_n09_sdk_build_without_alibc_dependency(self):
        self.assertViolation('M4', module_json([DEBUG_SKILL], None, []), 'staging', '--sdk')
        self.assertViolation('M4', module_json([DEBUG_SKILL], None, [ALIBC_DEP, ALIBC_DEP]), 'staging', '--sdk')

    def test_n10_stub_build_with_alibc_dependency(self):
        self.assertViolation('M4', module_json([], None, [ALIBC_DEP]), 'default')
        self.assertViolation('M4', module_json([DEBUG_SKILL], None, [ALIBC_DEP]), 'staging')

    def test_n11_stub_build_with_sdk_declarations_even_if_expected(self):
        self.assertViolation('M5', module_json([DEBUG_SKILL, scheme_skill('taobaooauth12345678')]), 'staging',
                             '--skill-scheme', 'taobaooauth12345678')
        self.assertViolation('M5', module_json([], ['tbopen']), 'default', '--query-scheme', 'tbopen')
        self.assertViolation('M5', module_json([], ['tbaccount34692017']), 'default', '--query-scheme', 'tbaccount34692017')


if __name__ == '__main__':
    unittest.main()
