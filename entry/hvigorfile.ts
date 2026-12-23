import { hapTasks, OhosAppContext, OhosHapContext, OhosPluginId } from '@ohos/hvigor-ohos-plugin';
import { hvigor, HvigorNode, HvigorPlugin } from '@ohos/hvigor';
import { createHash } from 'crypto';
import * as fs from 'fs';
import * as path from 'path';

/**
 * 深链 scheme 的系统声明：给 EntryAbility 加一条 skills，只收 <scheme>://r/…。
 * - product=staging（Debug / Staging）：测试 scheme couli-debug（APP-02a），不进正式包（tools/ci/release-scan.sh 把它列为
 *   Release 禁止项、Debug / Staging 必须命中），也不占正式 scheme。
 * - product=default（Release）：契约 apps.json 入站回调里登记给鸿蒙的自有 scheme（03 §4.5「声明只由它生成」），这里不写取值；
 *   一条都没有就让构建失败。https 链接等域名校验与真机核对（CAP-X-03）之后再声明。
 * module.json5 本身不按 target 区分，所以在这里构建期改写本模块的 module.json 选项，不改源文件。
 * App 侧只认的 scheme 在各自的 variant/BuildVariant.ets（DeepLinkConfig），取值要一致（tools/ci/stghosts/check_staging_hosts.py）。
 */
const DEBUG_DEEP_LINK_SCHEME: string = 'couli-debug';
const DEBUG_PRODUCT: string = 'staging';
const ENTRY_ABILITY: string = 'EntryAbility';
const APPS_CONTRACT: string = 'contracts/snapshot/contracts/apps.json';

interface InboundEntry {
  kind: string;
  source_sdk?: string | null;
  platforms?: string[];
  scheme?: string;
}

/** 契约登记给鸿蒙的自有 scheme（来源 SDK 为空的 custom_scheme）。 */
function ownSchemes(projectRoot: string): string[] {
  const file = path.join(projectRoot, APPS_CONTRACT);
  const inbound: InboundEntry[] = JSON.parse(fs.readFileSync(file, 'utf-8')).inbound ?? [];
  const schemes = inbound
    .filter((e) => e.kind === 'custom_scheme' && e.source_sdk === null && (e.platforms ?? []).includes('harmony'))
    .map((e) => e.scheme ?? '');
  if (schemes.length === 0 || schemes.some((s) => !/^[a-z][a-z0-9+.-]*$/.test(s) || s === 'http' || s === 'https')) {
    throw new Error(APPS_CONTRACT + ' 的 inbound 里没有登记给鸿蒙的自有 scheme，或取值不合法：' + JSON.stringify(schemes));
  }
  return schemes;
}

function deepLinkPlugin(): HvigorPlugin {
  return {
    pluginId: 'couliDeepLinkPlugin',
    apply(node: HvigorNode): void {
      hvigor.nodesEvaluated(() => {
        const appContext = hvigor.getRootNode().getContext(OhosPluginId.OHOS_APP_PLUGIN) as OhosAppContext;
        const wanted = appContext.getCurrentProduct().getProductName() === DEBUG_PRODUCT ?
          [DEBUG_DEEP_LINK_SCHEME] : ownSchemes(hvigor.getRootNode().getNodePath());
        const hapContext = node.getContext(OhosPluginId.OHOS_HAP_PLUGIN) as OhosHapContext;
        const moduleJson = hapContext.getModuleJsonOpt();
        const ability = (moduleJson.module.abilities ?? []).find((a) => a.name === ENTRY_ABILITY);
        if (ability === undefined) {
          throw new Error('module.json5 里找不到 ' + ENTRY_ABILITY + '，无法声明深链 scheme');
        }
        const skills = ability.skills ?? [];
        // 源文件里手写了自有 scheme（范围、环境都可能不对）就让构建失败，声明只从这里来。
        const written = skills.reduce((all: string[], s) => all.concat((s.uris ?? []).map((u) => String(u.scheme ?? ''))), [])
          .filter((s) => /^couli/i.test(s) || wanted.includes(s));
        if (written.length > 0) {
          throw new Error('entry/src/main/module.json5 里不得手写自有深链 scheme：' + written.join(', '));
        }
        skills.push({
          actions: ['ohos.want.action.viewData'],
          uris: wanted.map((scheme) => ({ scheme: scheme, host: 'r' }))
        });
        ability.skills = skills;
        hapContext.setModuleJsonOpt(moduleJson);
      });
    }
  };
}

/**
 * 百川鸿蒙 SDK 构建注入（HM-17，NATIVE/TB-APP-AUTH-HM/plan.md §3；D10-3742 Q3 / Q4 / Q8 / Q10）。
 * SDK 不进公开仓库，仓库内任何 oh-package.json5 都不写它的依赖。entry 的三个 target 静态挂 src/baichuan_stub（桩，SDK 不可用）；
 * 只有下面三件同时满足才把 staging target 的 src/baichuan_stub 换成 src/baichuan_sdk（真绑定），否则一律编桩：
 *   1. product=staging（product=default 即 Release 永远是桩，不读环境变量、不碰任何路径）；
 *   2. hvigor 参数 -p couliBaichuan=on（只由 tools/vendor/hm-baichuan-staging.sh 在它自己的镜像里传）；
 *   3. 环境变量 COULI_BAICHUAN_HM_DIR 指向的 SDK 目录按 tools/vendor/baichuan-harmony-1.0.1.sha256 逐个核对通过。
 * 参数开了但任何一条核对不过就让构建失败（写明缺哪个、哪个摘要不符），不悄悄退回桩。
 * 每次构建打一行 `COULI baichuan sdk: on (…)` 或 `COULI baichuan sdk: off (原因)`。判定逻辑的单测：tools/ci/hm17/baichuan-plugin-test.cjs。
 */
const BAICHUAN_PRODUCT: string = 'staging';
const BAICHUAN_TARGET: string = 'staging';
const BAICHUAN_PARAM: string = 'couliBaichuan';
const BAICHUAN_ENV: string = 'COULI_BAICHUAN_HM_DIR';
const BAICHUAN_VERSION: string = '1.0.1';
const BAICHUAN_MANIFEST: string = 'tools/vendor/baichuan-harmony-1.0.1.sha256';
const BAICHUAN_STUB_ROOT: string = './src/baichuan_stub';
const BAICHUAN_SDK_ROOT: string = './src/baichuan_sdk';
const BAICHUAN_DEPENDENCY: string = '@ohos/alibc';
// 安全图片：可以还没放（没放时 SDK 初始化失败，正好验失败路径）；放了就必须在 SDK 目录的仓库外清单里有摘要且对得上（Q10）。
const BAICHUAN_SECURITY_IMAGE: string = 'resources/base/media/yw_1222.jpg';
const BAICHUAN_PRIVATE_MANIFEST: string = 'MANIFEST.sha256';
const BAICHUAN_LOG_PREFIX: string = 'COULI baichuan sdk: ';
const SHA256_RE: RegExp = /^[0-9a-f]{64}$/;
const MANIFEST_NAME_RE: RegExp = /^[A-Za-z0-9._-]+(\/[A-Za-z0-9._-]+)*$/;
const ASCII_PATH_RE: RegExp = /^[\x20-\x7e]+$/;

interface BaichuanManifestEntry {
  digest: string;
  name: string;
}

interface BaichuanSdkDecision {
  on: boolean;
  reason: string;
  /** on 且安全图片已放时，追加到 staging target 资源目录的 <SDK 目录>/resources；否则为空串。 */
  resourceDir: string;
}

function sha256OfFile(file: string): string {
  return createHash('sha256').update(fs.readFileSync(file)).digest('hex');
}

/** 「<摘要>  <文件名>[  说明…]」，# 开头与空行跳过。格式不对直接失败。 */
function parseBaichuanManifest(text: string, label: string): BaichuanManifestEntry[] {
  const entries: BaichuanManifestEntry[] = [];
  text.split(/\r?\n/).forEach((raw: string, index: number) => {
    const line = raw.trim();
    if (line === '' || line.startsWith('#')) {
      return;
    }
    const m = /^(\S+)\s+(\S+)(?:\s+.*)?$/.exec(line);
    if (m === null || (m[1] !== 'pending' && !SHA256_RE.test(m[1])) || !MANIFEST_NAME_RE.test(m[2]) ||
      m[2].split('/').indexOf('..') >= 0) {
      throw new Error(BAICHUAN_LOG_PREFIX + label + ' 第 ' + (index + 1) + ' 行格式不对：' + line);
    }
    entries.push({ digest: m[1], name: m[2] });
  });
  return entries;
}

function decideBaichuanSdk(product: string, param: string | undefined, sdkDir: string | undefined,
  projectRoot: string): BaichuanSdkDecision {
  const off = (reason: string): BaichuanSdkDecision => ({ on: false, reason: reason, resourceDir: '' });
  if (param !== undefined && param !== '' && param !== 'on' && param !== 'off') {
    throw new Error(BAICHUAN_LOG_PREFIX + '-p ' + BAICHUAN_PARAM + ' 只能是 on 或 off，实际是 ' + param);
  }
  if (product !== BAICHUAN_PRODUCT) {
    return off('product=' + product + ' 一律编桩');
  }
  if (param !== 'on') {
    return off('没有 -p ' + BAICHUAN_PARAM + '=on');
  }
  const fail = (why: string): Error => new Error(BAICHUAN_LOG_PREFIX + '要求 on，但' + why + '，构建失败');
  if (sdkDir === undefined || sdkDir === '') {
    throw fail('没有设环境变量 ' + BAICHUAN_ENV);
  }
  if (!path.isAbsolute(sdkDir) || !ASCII_PATH_RE.test(sdkDir)) {
    throw fail(BAICHUAN_ENV + ' 必须是只含 ASCII 的绝对路径：' + sdkDir);
  }
  if (!fs.existsSync(sdkDir) || !fs.statSync(sdkDir).isDirectory()) {
    throw fail(BAICHUAN_ENV + ' 指向的目录不存在：' + sdkDir);
  }
  const manifestFile = path.join(projectRoot, BAICHUAN_MANIFEST);
  if (!fs.existsSync(manifestFile)) {
    throw fail('找不到摘要清单 ' + BAICHUAN_MANIFEST);
  }
  const manifestText = fs.readFileSync(manifestFile, 'utf-8');
  const entries = parseBaichuanManifest(manifestText, BAICHUAN_MANIFEST);
  if (entries.length === 0) {
    throw fail(BAICHUAN_MANIFEST + ' 里没有任何文件');
  }
  const problems: string[] = [];
  const check = (entry: BaichuanManifestEntry, label: string): void => {
    const file = path.join(sdkDir, entry.name);
    if (entry.digest === 'pending') {
      problems.push(label + ' 里 ' + entry.name + ' 的摘要还是 pending');
    } else if (!fs.existsSync(file) || !fs.statSync(file).isFile()) {
      problems.push('缺 ' + entry.name);
    } else if (sha256OfFile(file) !== entry.digest) {
      problems.push(entry.name + ' 的摘要和 ' + label + ' 不符');
    }
  };
  entries.forEach((entry: BaichuanManifestEntry) => check(entry, BAICHUAN_MANIFEST));
  const image = path.join(sdkDir, BAICHUAN_SECURITY_IMAGE);
  const hasImage = fs.existsSync(image);
  if (hasImage) {
    const privateFile = path.join(sdkDir, BAICHUAN_PRIVATE_MANIFEST);
    const privateEntries = fs.existsSync(privateFile) ?
      parseBaichuanManifest(fs.readFileSync(privateFile, 'utf-8'), BAICHUAN_PRIVATE_MANIFEST) : [];
    const imageEntry = privateEntries.find((e: BaichuanManifestEntry) => e.name === BAICHUAN_SECURITY_IMAGE);
    if (imageEntry === undefined) {
      problems.push('放了 ' + BAICHUAN_SECURITY_IMAGE + '，但 SDK 目录的 ' + BAICHUAN_PRIVATE_MANIFEST + ' 里没有它的摘要');
    } else {
      check(imageEntry, BAICHUAN_PRIVATE_MANIFEST);
    }
  }
  if (problems.length > 0) {
    throw fail('SDK 目录核对不过（' + problems.join('；') + '）');
  }
  const manifestDigest = createHash('sha256').update(manifestText).digest('hex').substring(0, 12);
  return {
    on: true,
    reason: BAICHUAN_VERSION + ', manifest ' + manifestDigest + (hasImage ? ', 安全图片已核' : ', 无安全图片'),
    resourceDir: hasImage ? path.join(sdkDir, 'resources') : ''
  };
}

function baichuanSdkPlugin(): HvigorPlugin {
  return {
    pluginId: 'couliBaichuanSdkPlugin',
    apply(node: HvigorNode): void {
      hvigor.nodesEvaluated(() => {
        const appContext = hvigor.getRootNode().getContext(OhosPluginId.OHOS_APP_PLUGIN) as OhosAppContext;
        const product = appContext.getCurrentProduct().getProductName();
        const param = hvigor.getParameter().getExtParam(BAICHUAN_PARAM);
        // product 不是 staging 时 decideBaichuanSdk 不看 sdkDir；这里照样传进去，单测钉住「传了也不读」。
        const decision = decideBaichuanSdk(product, param, process.env[BAICHUAN_ENV], hvigor.getRootNode().getNodePath());
        if (decision.on) {
          const hapContext = node.getContext(OhosPluginId.OHOS_HAP_PLUGIN) as OhosHapContext;
          const dependencies: Record<string, string> = hapContext.getDependenciesOpt() ?? {};
          if (dependencies[BAICHUAN_DEPENDENCY] === undefined) {
            throw new Error(BAICHUAN_LOG_PREFIX + 'entry 的依赖里没有 ' + BAICHUAN_DEPENDENCY +
              '：带包构建只能经 tools/vendor/hm-baichuan-staging.sh 在它自己的镜像里打（仓库内不写这个依赖，D10-3742 Q3）');
          }
          const profile = hapContext.getBuildProfileOpt();
          const target = (profile.targets ?? []).find((t) => t.name === BAICHUAN_TARGET);
          const roots = target?.source?.sourceRoots ?? [];
          const index = roots.indexOf(BAICHUAN_STUB_ROOT);
          if (target === undefined || index < 0) {
            throw new Error(BAICHUAN_LOG_PREFIX + 'entry/build-profile.json5 的 ' + BAICHUAN_TARGET + ' target 的 sourceRoots 里没有 ' +
              BAICHUAN_STUB_ROOT);
          }
          roots[index] = BAICHUAN_SDK_ROOT;
          if (decision.resourceDir !== '') {
            const directories = target.resource?.directories;
            if (directories === undefined || directories.length === 0) {
              throw new Error(BAICHUAN_LOG_PREFIX + 'entry/build-profile.json5 的 ' + BAICHUAN_TARGET + ' target 没有 resource.directories');
            }
            directories.push(decision.resourceDir); // 放在最后：同名资源以先列出的目录为准，SDK 目录不覆盖我们自己的资源
          }
          hapContext.setBuildProfileOpt(profile);
        }
        console.log(BAICHUAN_LOG_PREFIX + (decision.on ? 'on' : 'off') + ' (' + decision.reason + ')');
      });
    }
  };
}

export default {
  system: hapTasks, /* Built-in plugin of Hvigor. It cannot be modified. */
  plugins: [deepLinkPlugin(), baichuanSdkPlugin()] /* Custom plugin to extend the functionality of Hvigor. */
}
