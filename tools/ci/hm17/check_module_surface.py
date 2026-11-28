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
  M5 不带 --sdk 时不得出现百川的入站 / 查询声明（taobaooauth…、tbopen、tbaccount…），即使调用方把它们当成预期传进来

用法：
  check_module_surface.py --hap <hap> --product default|staging [--sdk] [--skill-scheme S]... [--query-scheme Q]...
退出码：0 一致；1 不一致（逐条打印 Mx 与差异）；2 用法错误或读不出 module.json。

先红骨架（HM-17 提交 2）：只打印读到的声明，不判，恒退出 0（读不出时退出 2）；判定在提交 5（与契约线的生成器同批）。
"""
import argparse
import json
import sys
import zipfile

ENTRY_ABILITY = 'EntryAbility'
BASE_SCHEMES = ['file']
STAGING_SCHEMES = ['couli-debug']
SDK_MODULE = 'alibc'
SDK_SKILL_PREFIX = 'taobaooauth'
SDK_QUERY_PREFIXES = ('tbopen', 'tbaccount')
MAX_QUERY_SCHEMES = 50


def read_module_json(hap):
    """读 hap 根目录的 module.json；读不出抛 ValueError。"""
    try:
        with zipfile.ZipFile(hap) as z:
            raw = z.read('module.json')
    except (OSError, KeyError, zipfile.BadZipFile) as e:
        raise ValueError('读不出 %s 里的 module.json：%s' % (hap, e))
    try:
        return json.loads(raw.decode('utf-8'))
    except (UnicodeDecodeError, ValueError) as e:
        raise ValueError('module.json 不是合法 JSON：%s' % e)


def surface(module_json):
    """抽出要核的三样：EntryAbility 的 uri scheme 列表（None 表示没有 EntryAbility）、querySchemes、dependencies。"""
    module = module_json.get('module') or {}
    schemes = None
    for ability in module.get('abilities') or []:
        if ability.get('name') == ENTRY_ABILITY:
            schemes = []
            for skill in ability.get('skills') or []:
                for uri in skill.get('uris') or []:
                    scheme = uri.get('scheme')
                    if isinstance(scheme, str):
                        schemes.append(scheme)
    return schemes, list(module.get('querySchemes') or []), list(module.get('dependencies') or [])


def check(module_json, product, sdk, skill_schemes, query_schemes):
    """返回违规清单（每条以 Mx 开头）。先红骨架：不判，恒为空。"""
    return []


def parse_args(argv):
    p = argparse.ArgumentParser(description='HM-17 制品模组声明检查')
    p.add_argument('--hap', required=True)
    p.add_argument('--product', required=True, choices=['default', 'staging'])
    p.add_argument('--sdk', action='store_true')
    p.add_argument('--skill-scheme', action='append', default=[])
    p.add_argument('--query-scheme', action='append', default=[])
    return p.parse_args(argv)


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
