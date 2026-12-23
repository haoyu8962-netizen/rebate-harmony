"""Inspect the actual HAP, the checked-in app registry and the release parser configuration."""
import argparse
import json
from pathlib import Path
import re
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[2]
REGISTRY = ROOT / 'contracts/snapshot/contracts/apps.json'
RELEASE = ROOT / 'entry/src/release/ets/variant/BuildVariant.ets'
LINK_HOST = 'l.couliapp.com'  # Q-A5, QA only. Never used to activate the app.
PATHS = ('/i/', '/r/')


def check(manifest, inbound, variant, debug=False):
    errors = []
    entries = [a for a in manifest['module']['abilities'] if a.get('name') == 'EntryAbility']
    if len(entries) != 1 or entries[0].get('exported') is not True:
        return ['EntryAbility 缺失、重复或未导出']
    schemes, links = set(), set()
    for skill in entries[0].get('skills', []):
        if 'ohos.want.action.viewData' not in skill.get('actions', []):
            continue
        for uri in skill.get('uris', []):
            scheme, host = uri.get('scheme'), uri.get('host')
            if scheme == 'http' or (scheme == 'https' and host != LINK_HOST):
                errors.append('HAP 含明文、通配或未登记的网页入口')
            elif scheme == 'https':
                if 'entity.system.browsable' not in skill.get('entities', []) or skill.get('domainVerify') is not True:
                    errors.append('HTTPS 入口未开启域名校验或缺少 browsable')
                else:
                    links.add(uri.get('pathStartWith') or '')
            elif scheme in ('couli', 'couli-debug') and host != 'r':
                errors.append('自有 scheme 缺少 r 主机限定')
            elif host == 'r':
                schemes.add(scheme)
    if debug:
        if 'couli-debug' not in schemes:
            errors.append('HAP 缺少测试 scheme')
        if 'couli' in schemes or links:
            errors.append('测试包接管正式链接')
        return errors
    ours = [record for record in inbound if record.get('source_sdk', '') is None
            and 'harmony' in record.get('platforms', [])]
    if not any(x['kind'] == 'custom_scheme' and x.get('scheme') == 'couli' for x in ours):
        errors.append('契约未登记鸿蒙自有 scheme')
    if 'couli' not in schemes:
        errors.append('正式 HAP 缺少 couli://r/ 入口')
    if 'couli-debug' in schemes:
        errors.append('正式 HAP 含测试 scheme')
    prefixes = {x['path_prefix'] for x in ours if x['kind'] == 'verified_link'
                and x.get('verified') is True and x.get('host') == LINK_HOST
                and isinstance(x.get('path_prefix'), str)
                and re.fullmatch(r'/(?:[A-Za-z0-9_-]+/)+', x['path_prefix'])}
    for path in PATHS:
        if path not in prefixes:
            errors.append('契约未验证 ' + LINK_HOST + path)
        if path not in links:
            errors.append('正式 HAP 缺少已校验的 ' + LINK_HOST + path + ' 入口')
    if links - prefixes:
        errors.append('正式 HAP 存在未经契约登记的 HTTPS 路径前缀')
    # A declarations-only change must not result in a false green. Revisit for generated policies.
    clean = re.sub(r'/\*.*?\*/|//[^\n]*', '', variant, flags=re.S)
    method = re.search(r'static\s+deepLinkConfig\s*\([^)]*\)[^{]*\{([^}]*)\}', clean)
    body = method.group(1) if method else ''
    if not re.fullmatch(r'''\s*return\s+new\s+DeepLinkConfig\(\s*\[\s*['"]couli['"]\s*\]\s*,\s*
                         \[\s*['"]l\.couliapp\.com['"]\s*\]\s*\)\s*;\s*''', body, flags=re.X):
        errors.append('Release 解析配置未启用自有 scheme 与正式域名，或配置形状待核验')
    return errors


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('--hap', required=True, type=Path)
    cli.add_argument('--debug', action='store_true', help='test custom scheme only in Debug or Staging')
    args = cli.parse_args()
    try:
        with zipfile.ZipFile(args.hap) as archive:
            if archive.namelist().count('module.json') != 1:
                raise ValueError('module.json')
            manifest = json.loads(archive.read('module.json'))
        errors = check(manifest, json.loads(REGISTRY.read_text())['inbound'], RELEASE.read_text(), args.debug)
    except (ValueError, OSError, KeyError, AttributeError, TypeError, zipfile.BadZipFile) as error:
        sys.exit('BLOCKED 无法读取链接配置或 HAP ' + type(error).__name__)
    for error in errors:
        print('BLOCKED ' + error, file=sys.stderr)
    if errors:
        return 1
    print('PASS 测试 scheme' if args.debug else 'PASS 正式入站静态核验，仍需真机验证系统唤起')
    return 0


if __name__ == '__main__':
    sys.exit(main())
