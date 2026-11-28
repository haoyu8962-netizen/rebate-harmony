#!/usr/bin/env python3
"""HM-17（TB-APP-AUTH-HM）宿主测试。依据 NATIVE/TB-APP-AUTH-HM/plan.md §4.8、§5、§7.1；D10-3742。
只用 Python 3 标准库；不联网、不跑 hvigor。git 只用只读的 ls-files（没有 .git 时跳过那一条）。

- SourceScan：只开 staging 的源码与仓库保证（§4.8「源码」「仓库」两行）
  s01 产品源码集里只有 entry/src/baichuan_sdk/** 可以出现 @ohos/alibc 和 Alibc.（注释不算；测试源码集、tools/ 不算产品）
  s02 仓库内任何 oh-package*.json5 都不得出现 @ohos/alibc（SDK 依赖只在带包镜像里加，D10-3742 Q3）
  s03 .gitignore 有 *.hsp、*.har、alibc*.tgz、/vendor/、**/yw_1222*.jpg
  s04 git ls-files 里没有 hsp / har / alibc tgz / 根 vendor/ / 安全图片
  s05 entry/src/baichuan_sdk 里 hilog 的参数不含令牌与 msg 原文（只许 .length）
  以上在现在的树上就该过（守卫）；ScannerSelfTest 用合成树证明这几条扫描有牙齿。
- ModuleSurface：tools/ci/hm17/check_module_surface.py 的合成正例与反例（合成 .hap，只放 module.json）。
  先红：骨架只打印不判，反例（期望退出 1 并报 Mx）在骨架上由断言变红；正例与用法错误在骨架上就绿。
插件判定逻辑另有 node 单测 tools/ci/hm17/baichuan-plugin-test.cjs（提交 1），不在这里重复。

用法：python3 tools/ci/hm17/test_hm17.py [-v]
"""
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
SDK_MARK_RE = re.compile(r'@ohos/alibc|\bAlibc\.')
GITIGNORE_LINES = ['*.hsp', '*.har', 'alibc*.tgz', '/vendor/', '**/yw_1222*.jpg']
TRACKED_FORBIDDEN_RE = re.compile(r'(\.hsp$|\.har$|(^|/)alibc[^/]*\.tgz$|^vendor/|(^|/)yw_1222[^/]*\.jpg$)')
HILOG_RE = re.compile(r'\bhilog\s*\.\s*\w+\s*\(')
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


def scan_sdk_marks(root):
    """s01：产品源码里 baichuan_sdk 以外出现 @ohos/alibc / Alibc. 的位置。"""
    hits = []
    for p in product_source_files(root):
        rel = p.relative_to(root).as_posix()
        if rel.startswith(SDK_DIR):
            continue
        text = p.read_text(encoding='utf-8', errors='replace')
        code = strip_comments(text) if p.suffix in ('.ets', '.ts', '.js') else text
        for no, line in enumerate(code.split('\n'), 1):
            if SDK_MARK_RE.search(line):
                hits.append('%s:%d' % (rel, no))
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
    return re.sub(r"'(?:\\.|[^'\\])*'|\"(?:\\.|[^\"\\])*\"|`(?:\\.|[^`\\])*`", "''", text)


def scan_hilog_secrets(root):
    """s05：baichuan_sdk 里 hilog 的实参里有令牌 / msg（标识符含 token，或是 msg / message），只许取 .length。"""
    hits = []
    base = root / SDK_DIR
    if not base.is_dir():
        return hits
    for p in walk(base):
        if p.suffix not in ('.ets', '.ts'):
            continue
        code = strip_comments(p.read_text(encoding='utf-8', errors='replace'))
        for m in HILOG_RE.finditer(code):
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
    names = [n for n in out.decode('utf-8', errors='replace').split('\0') if n]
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


ENTRY_HOME_SKILL = {'entities': ['entity.system.home'], 'actions': ['ohos.want.action.home']}
SEND_DATA_SKILL = {'actions': ['ohos.want.action.sendData'],
                   'uris': [{'scheme': 'file', 'utd': 'general.plain-text', 'maxFileSupported': 1},
                            {'scheme': 'file', 'utd': 'general.hyperlink', 'maxFileSupported': 1}]}
DEBUG_SKILL = {'actions': ['ohos.want.action.viewData'], 'uris': [{'scheme': 'couli-debug', 'host': 'r'}]}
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
