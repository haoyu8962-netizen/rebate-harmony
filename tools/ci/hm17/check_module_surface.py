#!/usr/bin/env python3
"""HM-17（TB-APP-AUTH-HM）制品的模组声明检查。依据 NATIVE/TB-APP-AUTH-HM/plan.md §5、§4.8；D10-3742 Q7 / Q8。
只用 Python 3 标准库；不调 git、不联网、不跑 hvigor。读 .hap（zip）根目录的 module.json，核 EntryAbility 的入站声明、
模块的 querySchemes 和 dependencies 与预期正好一致。

预期 = 基线 + 调用方给的生成项：
  - EntryAbility 的 uri scheme 集合 = 基线 {file}（系统分享 sendData）+ staging 另有 {couli-debug} + 每个 --skill-scheme；
  - 模块 querySchemes 集合 = 每个 --query-scheme（基线没有）；不得重复；
  - --sdk（带包 staging）：dependencies 里恰好一项 moduleName = alibc；不带 --sdk：dependencies 里不得出现 alibc。
  module.json5 里的 querySchemes / skills 生成器归契约线（D10-3742 Q7），生成物的形状定下来之前，生成项由调用方逐个传入。

检查项：
  M1 module.json 里有 EntryAbility
  M2 EntryAbility 的 uri scheme 集合与预期一致（多了、少了都报；鸿蒙不声明 http / https，CAP-X-03 前）
  M3 querySchemes 与预期一致、没有重复，不超过 50 项
  M4 dependencies：--sdk 时恰好一项 alibc；不带 --sdk 时没有 alibc
  M6 自有 scheme（couli、couli-debug）的声明逐字为一条 {scheme, host: 'r'}，动作只有 viewData；不限主机、多一项、写两遍都报
  M5 不带 --sdk 时不得出现百川的入站 / 查询声明（taobaooauth…、tbopen、tbaccount…），即使调用方把它们当成预期传进来

用法：
  check_module_surface.py --hap <hap> --product default|staging [--sdk] [--skill-scheme S]... [--query-scheme Q]...
退出码：0 一致；1 不一致（逐条打印 Mx 与差异）；2 用法错误或读不出 module.json。

比较口径（c2-handback 第 8 条）：只比 uri scheme 集合、querySchemes 集合、dependencies 里的 alibc；除自有 scheme（M6）外不比整条 skill；
scheme 按小写比。--sdk 只用于 staging（§4.8：default 永远是桩），--product default --sdk 按用法错误退出 2。
HM-17 提交 5 起为真实判定（提交 2 是只打印不判的先红骨架）。
"""
import argparse
import json
import sys
import zipfile

ENTRY_ABILITY = 'EntryAbility'
BASE_SCHEMES = ['file']
STAGING_SCHEMES = ['couli-debug']
OWN_SCHEMES = ('couli', 'couli-debug')
VIEW_ACTION = 'ohos.want.action.viewData'
SDK_MODULE = 'alibc'
SDK_SKILL_PREFIX = 'taobaooauth'
SDK_QUERY_PREFIXES = ('tbopen', 'tbaccount')
MAX_QUERY_SCHEMES = 50
FORBIDDEN_SCHEMES = ('http', 'https')


def read_module_json(hap):
    """读 hap 根目录的 module.json；读不出抛 ValueError。"""
    try:
        with zipfile.ZipFile(hap) as z:
            raw = z.read('module.json')
    except (OSError, KeyError, zipfile.BadZipFile) as e:
        raise ValueError('读不出 %s 里的 module.json：%s' % (hap, e))
    try:
        data = json.loads(raw.decode('utf-8'))
    except (UnicodeDecodeError, ValueError) as e:
        raise ValueError('module.json 不是合法 JSON：%s' % e)
    if not isinstance(data, dict) or not isinstance(data.get('module', {}), dict):
        raise ValueError('module.json 的顶层或 module 不是对象')
    return data


def surface(module_json):
    """抽出要核的三样：EntryAbility 的 uri scheme 列表（None 表示没有 EntryAbility）、querySchemes、dependencies。"""
    module = module_json.get('module') or {}
    schemes = None
    for ability in _objects(module.get('abilities')):
        if ability.get('name') == ENTRY_ABILITY:
            schemes = []
            for skill in _objects(ability.get('skills')):
                for uri in _objects(skill.get('uris')):
                    scheme = uri.get('scheme')
                    if isinstance(scheme, str):
                        schemes.append(scheme)
    return schemes, _list(module.get('querySchemes')), _list(module.get('dependencies'))


def own_declarations(module_json):
    """EntryAbility 里自有 scheme 的每条声明：(动作列表, uri)。"""
    found = []
    for ability in _objects((module_json.get('module') or {}).get('abilities')):
        if ability.get('name') == ENTRY_ABILITY:
            for skill in _objects(ability.get('skills')):
                for uri in _objects(skill.get('uris')):
                    if str(uri.get('scheme', '')).lower() in OWN_SCHEMES:
                        found.append((_list(skill.get('actions')), uri))
    return found


def _list(value):
    return list(value) if isinstance(value, list) else []


def _objects(value):
    return [v for v in _list(value) if isinstance(v, dict)]



def _fmt(items):
    return json.dumps(sorted(items), ensure_ascii=False)


def _is_sdk_skill(scheme):
    return scheme.startswith(SDK_SKILL_PREFIX)


def _is_sdk_query(scheme):
    return scheme.startswith(SDK_QUERY_PREFIXES)


def check(module_json, product, sdk, skill_schemes, query_schemes):
    """返回违规清单（每条以 Mx 开头）；空表示一致。"""
    violations = []
    schemes, queries, deps = surface(module_json)
    expected_skills = [s.lower() for s in skill_schemes]
    expected_queries = [q.lower() for q in query_schemes]

    # M1 EntryAbility
    if schemes is None:
        violations.append('M1 module.json 的 module.abilities 里没有 %s' % ENTRY_ABILITY)

    # M2 EntryAbility 的 uri scheme 集合
    if schemes is not None:
        actual = set(s.lower() for s in schemes)
        want = set(BASE_SCHEMES) | set(expected_skills)
        if product == 'staging':
            want |= set(STAGING_SCHEMES)
        extra = actual - want
        missing = want - actual
        if extra:
            violations.append('M2 %s 多了 uri scheme：%s（预期 %s）' % (ENTRY_ABILITY, _fmt(extra), _fmt(want)))
        if missing:
            violations.append('M2 %s 少了 uri scheme：%s（预期 %s）' % (ENTRY_ABILITY, _fmt(missing), _fmt(want)))
        bad = actual & set(FORBIDDEN_SCHEMES)
        if bad:
            violations.append('M2 %s 声明了 %s：鸿蒙在 CAP-X-03 前不声明 http / https' % (ENTRY_ABILITY, _fmt(bad)))

    # M6 自有 scheme 的声明范围
    seen = []
    for actions, uri in own_declarations(module_json):
        scheme = uri.get('scheme')
        if actions != [VIEW_ACTION] or uri != {'scheme': str(scheme).lower(), 'host': 'r'}:
            violations.append("M6 自有 scheme 的声明应只有 viewData + {scheme, host: 'r'}，实际 %s %s"
                              % (json.dumps(actions, ensure_ascii=False), json.dumps(uri, ensure_ascii=False)))
        if str(scheme).lower() in seen:
            violations.append('M6 自有 scheme 声明了两遍：%s' % scheme)
        seen.append(str(scheme).lower())

    # M3 querySchemes
    if not all(isinstance(q, str) for q in queries):
        violations.append('M3 querySchemes 里有非字符串项：%s' % json.dumps(queries, ensure_ascii=False))
    query_list = [q.lower() for q in queries if isinstance(q, str)]
    dups = sorted(set(q for q in query_list if query_list.count(q) > 1))
    if dups:
        violations.append('M3 querySchemes 有重复：%s' % _fmt(dups))
    if len(queries) > MAX_QUERY_SCHEMES:
        violations.append('M3 querySchemes 有 %d 项，超过 %d' % (len(queries), MAX_QUERY_SCHEMES))
    actual_q = set(query_list)
    want_q = set(expected_queries)
    if actual_q - want_q:
        violations.append('M3 querySchemes 多了：%s（预期 %s）' % (_fmt(actual_q - want_q), _fmt(want_q)))
    if want_q - actual_q:
        violations.append('M3 querySchemes 少了：%s（预期 %s）' % (_fmt(want_q - actual_q), _fmt(want_q)))

    # M4 dependencies 里的 alibc
    alibc = [d for d in deps if isinstance(d, dict) and d.get('moduleName') == SDK_MODULE]
    if sdk and len(alibc) != 1:
        violations.append('M4 带包构建的 dependencies 里应恰好一项 moduleName=%s，实际 %d 项：%s'
                          % (SDK_MODULE, len(alibc), json.dumps(deps, ensure_ascii=False)))
    if not sdk and alibc:
        violations.append('M4 桩构建的 dependencies 里不得有 %s：%s' % (SDK_MODULE, json.dumps(alibc, ensure_ascii=False)))

    # M5 桩构建不得出现百川声明（不管调用方是否当成预期传入）
    if not sdk:
        found_skills = set(s for s in (set(s.lower() for s in (schemes or [])) | set(expected_skills)) if _is_sdk_skill(s))
        found_queries = set(q for q in (actual_q | want_q) if _is_sdk_query(q))
        if found_skills:
            violations.append('M5 桩构建出现百川入站 scheme（声明或预期）：%s' % _fmt(found_skills))
        if found_queries:
            violations.append('M5 桩构建出现百川查询 scheme（声明或预期）：%s' % _fmt(found_queries))
    return violations


def parse_args(argv):
    p = argparse.ArgumentParser(description='HM-17 制品模组声明检查')
    p.add_argument('--hap', required=True)
    p.add_argument('--product', required=True, choices=['default', 'staging'])
    p.add_argument('--sdk', action='store_true')
    p.add_argument('--skill-scheme', action='append', default=[])
    p.add_argument('--query-scheme', action='append', default=[])
    args = p.parse_args(argv)
    if args.sdk and args.product != 'staging':
        p.error('--sdk 只用于 --product staging（plan.md §4.8：default 永远是桩）')
    return args


def main(argv):
    try:
        args = parse_args(argv)
    except SystemExit as e:
        return 2 if e.code else 0
    try:
        module_json = read_module_json(args.hap)
    except ValueError as e:
        print('HM17_MODULE_SURFACE_ERROR ' + str(e))
        return 2
    schemes, queries, deps = surface(module_json)
    print('EntryAbility uri schemes：%s' % json.dumps(schemes, ensure_ascii=False))
    print('querySchemes：%s' % json.dumps(queries, ensure_ascii=False))
    print('dependencies：%s' % json.dumps(deps, ensure_ascii=False))
    violations = check(module_json, args.product, args.sdk, args.skill_scheme, args.query_scheme)
    for v in violations:
        print(v)
    if violations:
        print('HM17_MODULE_SURFACE_FAIL %d 处' % len(violations))
        return 1
    print('HM17_MODULE_SURFACE_OK')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
