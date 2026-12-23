#!/usr/bin/env node
// HM-17 第 1 个提交（build：注入）：entry/hvigorfile.ts 里 couliBaichuanSdkPlugin 的判定单测（plan.md §4.8「构建」行；D10-3742 Q4）。
// 不跑 hvigor：用鸿蒙 SDK 自带的 typescript 把真实的 entry/hvigorfile.ts 转成 CommonJS，@ohos/hvigor、@ohos/hvigor-ohos-plugin 换成替身，
// fs 包一层记录调用，process.env 由每个用例单独给（不改本进程的环境变量）。SDK 目录、摘要清单都是临时目录里的合成文件。
// 另核真实的 entry/build-profile.json5：三个 target 都挂 ./src/baichuan_stub，没有 ./src/baichuan_sdk；两个目录各有 BaichuanVariant.ets。
//
// 用法：node tools/ci/hm17/baichuan-plugin-test.cjs        退出码：0 全过；1 有用例失败。
// 环境变量：COULI_HM_TYPESCRIPT（typescript 模块路径）、DEVECO_HOME（取 json5）。
'use strict';
const assert = require('assert/strict');
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const vm = require('vm');

const ROOT = path.resolve(__dirname, '../../..');
const DEVECO_HOME = process.env.DEVECO_HOME || '/Applications/DevEco-Studio.app/Contents';
const ts = require(process.env.COULI_HM_TYPESCRIPT ||
  '/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript');
const JSON5 = require(path.join(DEVECO_HOME, 'tools/hvigor/hvigor-ohos-plugin/node_modules/json5'));

const HVIGORFILE = path.join(ROOT, 'entry/hvigorfile.ts');
const PROFILE = JSON5.parse(fs.readFileSync(path.join(ROOT, 'entry/build-profile.json5'), 'utf8'));
const REPO_MANIFEST = fs.readFileSync(path.join(ROOT, 'tools/vendor/baichuan-harmony-1.0.1.sha256'), 'utf8');
const MANIFEST_REL = 'tools/vendor/baichuan-harmony-1.0.1.sha256';
const TGZ = 'alibc-default-1.0.1.tgz';
const IMAGE = 'resources/base/media/yw_1222.jpg';
const STUB = './src/baichuan_stub';
const SDK = './src/baichuan_sdk';

const compiled = ts.transpileModule(fs.readFileSync(HVIGORFILE, 'utf8'), {
  fileName: HVIGORFILE,
  reportDiagnostics: true,
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2016, esModuleInterop: true, strict: true }
});
if (compiled.diagnostics && compiled.diagnostics.length > 0) {
  console.error('entry/hvigorfile.ts 转译有语法错误：' + compiled.diagnostics.map((d) => ts.flattenDiagnosticMessageText(d.messageText, '\n')).join('；'));
  process.exit(1);
}
const wrapped = vm.runInThisContext('(function (exports, require, module, process, console) {' + compiled.outputText + '\n})',
  { filename: HVIGORFILE });

const sha = (data) => crypto.createHash('sha256').update(data).digest('hex');
const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'hm17-plugin-'));
let tmpSeq = 0;
function tmpDir(name) {
  const dir = path.join(tmpRoot, String(tmpSeq++) + '-' + name);
  fs.mkdirSync(dir, { recursive: true });
  return dir;
}
function write(file, data) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, data);
}

/** 合成工程根：只有摘要清单。manifest 为 null 时用仓库里的真实清单。 */
function project(manifest) {
  const dir = tmpDir('project');
  write(path.join(dir, MANIFEST_REL), manifest === null ? REPO_MANIFEST : manifest);
  return dir;
}

/** 合成 SDK 目录：tgz 内容任意；image 为 true 时放安全图片；privateManifest 为字符串时写仓库外清单。 */
function sdkDir(opts) {
  const dir = tmpDir('sdk');
  if (opts.tgz !== false) write(path.join(dir, TGZ), 'fake tgz bytes');
  if (opts.image) write(path.join(dir, IMAGE), 'fake image bytes');
  if (typeof opts.privateManifest === 'string') write(path.join(dir, 'MANIFEST.sha256'), opts.privateManifest);
  return dir;
}
const GOOD_TGZ_LINE = sha('fake tgz bytes') + '  ' + TGZ + '\n';
const GOOD_IMAGE_LINE = sha('fake image bytes') + '  ' + IMAGE + '  ops 放置\n';

/** 跑一次插件：返回 { logs, saved（setBuildProfileOpt 收到的配置，没调用为 null）, error, fsCalls }。 */
function runPlugin(c) {
  const logs = [];
  const fsCalls = [];
  let saved = null;
  let savedModule = null;
  const callbacks = [];
  const fakeFs = new Proxy(fs, {
    get(target, key) {
      const v = target[key];
      if (typeof v !== 'function') return v;
      return function (...args) {
        fsCalls.push(String(key) + ' ' + String(args[0]));
        return v.apply(target, args);
      };
    }
  });
  const hapContext = {
    getDependenciesOpt: () => (c.deps === undefined ? { core: 'file:../common/core', '@ohos/alibc': 'file:../vendor/' + TGZ } : c.deps),
    getBuildProfileOpt: () => JSON.parse(JSON.stringify(c.profile || PROFILE)),
    setBuildProfileOpt: (p) => { saved = p; },
    getModuleJsonOpt: () => ({ module: { abilities: [{ name: 'EntryAbility', skills: c.skills || [] }] } }),
    setModuleJsonOpt: (m) => { savedModule = m; }
  };
  const hvigor = {
    nodesEvaluated: (fn) => callbacks.push(fn),
    getRootNode: () => ({
      getContext: (id) => {
        assert.equal(id, 'com.ohos.app');
        return { getCurrentProduct: () => ({ getProductName: () => c.product }) };
      },
      getNodePath: () => c.projectRoot || project(null)
    }),
    getParameter: () => ({ getExtParam: (key) => (key === 'couliBaichuan' ? c.param : undefined) })
  };
  const fakes = {
    '@ohos/hvigor': { hvigor: hvigor },
    '@ohos/hvigor-ohos-plugin': { hapTasks: {}, OhosPluginId: { OHOS_APP_PLUGIN: 'com.ohos.app', OHOS_HAP_PLUGIN: 'com.ohos.hap' } },
    fs: fakeFs
  };
  const mod = { exports: {} };
  const req = (name) => (Object.prototype.hasOwnProperty.call(fakes, name) ? fakes[name] : require(name));
  const env = {};
  if (c.env !== undefined) env.COULI_BAICHUAN_HM_DIR = c.env;
  wrapped(mod.exports, req, mod, { env: env }, { log: (m) => logs.push(String(m)), error: (m) => logs.push(String(m)) });
  const plugins = mod.exports.default.plugins;
  const plugin = plugins.find((p) => p.pluginId === (c.pluginId || 'couliBaichuanSdkPlugin'));
  assert.ok(plugin, '找不到 couliBaichuanSdkPlugin');
  assert.ok(plugins.some((p) => p.pluginId === 'couliDeepLinkPlugin'), '原有的 couliDeepLinkPlugin 不见了');
  const node = { getContext: (id) => { assert.equal(id, 'com.ohos.hap'); return hapContext; } };
  fsCalls.length = 0;
  plugin.apply(node);
  let error = null;
  try {
    callbacks.forEach((fn) => fn());
  } catch (e) {
    error = e;
  }
  return { logs: logs, saved: saved, savedModule: savedModule, error: error, fsCalls: fsCalls.slice() };
}

function targetOf(profile, name) {
  return profile.targets.find((t) => t.name === name);
}
function expectOff(r, reason) {
  assert.equal(r.error, null, r.error && r.error.message);
  assert.equal(r.saved, null, '编桩时不该改 buildProfile');
  assert.deepEqual(r.logs.filter((l) => l.startsWith('COULI baichuan sdk: ')), ['COULI baichuan sdk: off (' + reason + ')']);
}
function expectFail(r, ...parts) {
  assert.ok(r.error, '应当构建失败，实际：' + JSON.stringify(r.logs));
  assert.equal(r.saved, null, '失败时不该改 buildProfile');
  assert.ok(r.error.message.startsWith('COULI baichuan sdk: '), r.error.message);
  for (const p of parts) assert.ok(r.error.message.includes(p), '报错里应有「' + p + '」：' + r.error.message);
  assert.ok(!r.logs.some((l) => l.includes('sdk: on')), '失败时不该打 on');
}
function expectOn(r, withImage) {
  assert.equal(r.error, null, r.error && r.error.message);
  assert.ok(r.saved, '判定 on 时应 setBuildProfileOpt');
  const on = r.logs.filter((l) => l.startsWith('COULI baichuan sdk: '));
  assert.equal(on.length, 1, JSON.stringify(r.logs));
  assert.match(on[0], /^COULI baichuan sdk: on \(1\.0\.1, manifest [0-9a-f]{12}, /);
  assert.ok(on[0].includes(withImage ? '安全图片已核' : '无安全图片'), on[0]);
  const stg = targetOf(r.saved, 'staging');
  assert.deepEqual(stg.source.sourceRoots, ['./src/staging', SDK]);
  // 只换 staging；default（Release）与 ohosTest 原样。
  assert.deepEqual(targetOf(r.saved, 'default'), targetOf(PROFILE, 'default'));
  assert.deepEqual(targetOf(r.saved, 'ohosTest'), targetOf(PROFILE, 'ohosTest'));
  return stg;
}

const cases = [];
const test = (name, fn) => cases.push([name, fn]);

// ---------------------------------------------------------------- 真实配置
// ---- 深链声明（couliDeepLinkPlugin）
const LINK = 'couliDeepLinkPlugin';
const APPS_REL = 'contracts/snapshot/contracts/apps.json';
const OWN = { kind: 'custom_scheme', scheme: 'couli', source_sdk: null, platforms: ['harmony'] };
function runLink(product, inbound, skills) {
  const root = project(null);
  write(path.join(root, APPS_REL), inbound === null ? fs.readFileSync(path.join(ROOT, APPS_REL)) : JSON.stringify({ inbound: inbound }));
  return runPlugin({ pluginId: LINK, product: product, projectRoot: root, skills: skills });
}
const declared = (scheme) => [{ actions: ['ohos.want.action.viewData'], uris: [{ scheme: scheme, host: 'r' }] }];

test('深链：正式包按真实契约只声明 couli，测试包只声明 couli-debug', () => {
  for (const [product, scheme] of [['default', 'couli'], ['staging', 'couli-debug']]) {
    const r = runLink(product, null);
    assert.equal(r.error, null, r.error && r.error.message);
    assert.deepEqual(r.savedModule.module.abilities[0].skills, declared(scheme));
  }
});
test('深链：正式 scheme 跟着契约走，别的端和 SDK 回调不算', () => {
  const r = runLink('default', [Object.assign({}, OWN, { scheme: 'couli-next' }), Object.assign({}, OWN, { scheme: 'other', platforms: ['ios'] }),
    Object.assign({}, OWN, { scheme: 'wx1', source_sdk: 'wechat' }), { kind: 'verified_link', source_sdk: null, platforms: ['harmony'] }]);
  assert.equal(r.error, null, r.error && r.error.message);
  assert.deepEqual(r.savedModule.module.abilities[0].skills, declared('couli-next'));
});
test('深链：契约没登记给鸿蒙或取值不合法，正式包构建失败', () => {
  for (const inbound of [[], [Object.assign({}, OWN, { platforms: ['ios'] })], [Object.assign({}, OWN, { scheme: 'https' })],
    [Object.assign({}, OWN, { scheme: undefined })]]) {
    const r = runLink('default', inbound);
    assert.ok(r.error, '应当失败：' + JSON.stringify(inbound));
    assert.equal(r.savedModule, null);
  }
});
test('深链：源文件手写了自有 scheme，两种包都构建失败', () => {
  for (const product of ['default', 'staging']) {
    for (const scheme of ['couli', 'COULI', 'couli-debug']) {
      const r = runLink(product, null, [{ actions: ['ohos.want.action.viewData'], uris: [{ scheme: scheme }] }]);
      assert.ok(r.error && r.error.message.includes('不得手写'), product + ' ' + scheme);
      assert.equal(r.savedModule, null);
    }
  }
});

test('真实 build-profile：三个 target 都静态挂桩，不挂 baichuan_sdk', () => {
  for (const name of ['default', 'staging', 'ohosTest']) {
    const roots = targetOf(PROFILE, name).source.sourceRoots;
    assert.ok(roots.includes(STUB), name + ' 没有 ' + STUB);
    assert.ok(!roots.includes(SDK), name + ' 不该静态挂 ' + SDK);
  }
  assert.deepEqual(targetOf(PROFILE, 'default').source.sourceRoots, ['./src/release', STUB]);
  assert.deepEqual(targetOf(PROFILE, 'staging').source.sourceRoots, ['./src/staging', STUB]);
  assert.deepEqual(targetOf(PROFILE, 'ohosTest').source.sourceRoots, ['./src/staging', STUB]);
  for (const dir of ['baichuan_stub', 'baichuan_sdk']) {
    assert.ok(fs.existsSync(path.join(ROOT, 'entry/src', dir, 'ets/variant/BaichuanVariant.ets')), dir);
  }
});
test('真实清单：只有一行，是锁内对 ops 放好的包实算的摘要（D10-3742 / D10-3784）', () => {
  const lines = REPO_MANIFEST.split('\n').filter((l) => l.trim() !== '' && !l.startsWith('#'));
  assert.deepEqual(lines, ['517fb749d5ee3b9f6acdb5386a36341e725ff11b3a64f11bc16b2372b55e1efa  ' + TGZ]);
});

// ---------------------------------------------------------------- 编桩（off）
test('product=default 一律编桩，参数 on、路径也设了也不读任何文件', () => {
  const r = runPlugin({ product: 'default', param: 'on', env: sdkDir({}) });
  expectOff(r, 'product=default 一律编桩');
  assert.deepEqual(r.fsCalls, [], '不该碰文件：' + r.fsCalls.join(', '));
});
test('product=default、路径指向不存在的目录：照样编桩', () => {
  expectOff(runPlugin({ product: 'default', param: 'on', env: '/nonexistent/bc' }), 'product=default 一律编桩');
});
test('staging 没传参数：编桩（verify.sh 的 Debug / Staging），环境变量设了也不读', () => {
  const r = runPlugin({ product: 'staging', param: undefined, env: sdkDir({}) });
  expectOff(r, '没有 -p couliBaichuan=on');
  assert.deepEqual(r.fsCalls, []);
});
test('staging、-p couliBaichuan=off：编桩', () => {
  expectOff(runPlugin({ product: 'staging', param: 'off', env: undefined }), '没有 -p couliBaichuan=on');
});
test('staging、参数是空串：编桩', () => {
  expectOff(runPlugin({ product: 'staging', param: '', env: undefined }), '没有 -p couliBaichuan=on');
});

// ---------------------------------------------------------------- 失败（参数开了但核不过）
test('参数值不是 on / off：失败（staging 与 default 都拦）', () => {
  expectFail(runPlugin({ product: 'staging', param: 'yes' }), '只能是 on 或 off', 'yes');
  expectFail(runPlugin({ product: 'default', param: 'ON' }), '只能是 on 或 off');
});
test('参数 on、没设环境变量：失败', () => {
  expectFail(runPlugin({ product: 'staging', param: 'on', env: undefined }), '没有设环境变量 COULI_BAICHUAN_HM_DIR');
  expectFail(runPlugin({ product: 'staging', param: 'on', env: '' }), '没有设环境变量 COULI_BAICHUAN_HM_DIR');
});
test('参数 on、相对路径 / 非 ASCII 路径 / 目录不存在：失败', () => {
  expectFail(runPlugin({ product: 'staging', param: 'on', env: 'couli-private/bc' }), '绝对路径');
  expectFail(runPlugin({ product: 'staging', param: 'on', env: '/Users/x/我的/bc' }), 'ASCII');
  expectFail(runPlugin({ product: 'staging', param: 'on', env: path.join(tmpRoot, 'missing') }), '目录不存在');
});
test('参数 on、仓库清单还是 pending：失败，写明 pending', () => {
  expectFail(runPlugin({ product: 'staging', param: 'on', env: sdkDir({}), projectRoot: project('pending  ' + TGZ + '\n') }),
    'pending', TGZ);
});
test('参数 on、缺 tgz：失败，写明缺哪个', () => {
  expectFail(runPlugin({ product: 'staging', param: 'on', env: sdkDir({ tgz: false }), projectRoot: project(GOOD_TGZ_LINE) }),
    '缺 ' + TGZ);
});
test('参数 on、tgz 摘要不符：失败，写明哪个不符', () => {
  const bad = sha('other bytes') + '  ' + TGZ + '\n';
  expectFail(runPlugin({ product: 'staging', param: 'on', env: sdkDir({}), projectRoot: project(bad) }), TGZ + ' 的摘要和');
});
test('参数 on、清单格式不对 / 文件名带 .. / 清单为空：失败', () => {
  expectFail(runPlugin({ product: 'staging', param: 'on', env: sdkDir({}), projectRoot: project('abc  ' + TGZ + '\n') }), '格式不对');
  expectFail(runPlugin({ product: 'staging', param: 'on', env: sdkDir({}),
    projectRoot: project(sha('x') + '  ../' + TGZ + '\n') }), '格式不对');
  expectFail(runPlugin({ product: 'staging', param: 'on', env: sdkDir({}), projectRoot: project('# 只有注释\n') }), '没有任何文件');
});
test('参数 on、找不到仓库清单：失败', () => {
  expectFail(runPlugin({ product: 'staging', param: 'on', env: sdkDir({}), projectRoot: tmpDir('empty-project') }), '找不到摘要清单');
});
test('参数 on、放了安全图片但仓库外清单没有它：失败', () => {
  expectFail(runPlugin({ product: 'staging', param: 'on', env: sdkDir({ image: true }), projectRoot: project(GOOD_TGZ_LINE) }),
    'MANIFEST.sha256 里没有它的摘要');
  expectFail(runPlugin({ product: 'staging', param: 'on', env: sdkDir({ image: true, privateManifest: GOOD_TGZ_LINE }),
    projectRoot: project(GOOD_TGZ_LINE) }), 'MANIFEST.sha256 里没有它的摘要');
});
test('参数 on、安全图片摘要和仓库外清单不符：失败', () => {
  const bad = sha('other image') + '  ' + IMAGE + '\n';
  expectFail(runPlugin({ product: 'staging', param: 'on', env: sdkDir({ image: true, privateManifest: bad }),
    projectRoot: project(GOOD_TGZ_LINE) }), IMAGE + ' 的摘要和 MANIFEST.sha256 不符');
});
test('参数 on、核对通过但 entry 依赖里没有 @ohos/alibc（不是经带包脚本打的）：失败', () => {
  expectFail(runPlugin({ product: 'staging', param: 'on', env: sdkDir({}), projectRoot: project(GOOD_TGZ_LINE),
    deps: { core: 'file:../common/core' } }), '@ohos/alibc', 'hm-baichuan-staging.sh');
});
test('参数 on、staging target 的 sourceRoots 里没有桩目录：失败', () => {
  const profile = JSON.parse(JSON.stringify(PROFILE));
  targetOf(profile, 'staging').source.sourceRoots = ['./src/staging'];
  expectFail(runPlugin({ product: 'staging', param: 'on', env: sdkDir({}), projectRoot: project(GOOD_TGZ_LINE), profile: profile }),
    'sourceRoots 里没有 ' + STUB);
});

// ---------------------------------------------------------------- 启用（on）
test('三件都满足、没有安全图片：on，只把 staging 的桩换成 baichuan_sdk，资源目录不动', () => {
  const stg = expectOn(runPlugin({ product: 'staging', param: 'on', env: sdkDir({}), projectRoot: project(GOOD_TGZ_LINE) }), false);
  assert.deepEqual(stg.resource, targetOf(PROFILE, 'staging').resource);
});
test('三件都满足、安全图片与仓库外清单对得上：on，SDK 的 resources 追加在资源目录最后', () => {
  const sdk = sdkDir({ image: true, privateManifest: '# ops\n' + GOOD_TGZ_LINE + GOOD_IMAGE_LINE });
  const stg = expectOn(runPlugin({ product: 'staging', param: 'on', env: sdk, projectRoot: project(GOOD_TGZ_LINE) }), true);
  assert.deepEqual(stg.resource.directories, targetOf(PROFILE, 'staging').resource.directories.concat([path.join(sdk, 'resources')]));
});
test('on 日志里的清单摘要是仓库清单全文 sha256 的前 12 位', () => {
  const r = runPlugin({ product: 'staging', param: 'on', env: sdkDir({}), projectRoot: project('# x\n' + GOOD_TGZ_LINE) });
  expectOn(r, false);
  assert.ok(r.logs.some((l) => l.includes('manifest ' + sha('# x\n' + GOOD_TGZ_LINE).substring(0, 12))), JSON.stringify(r.logs));
});

let failed = 0;
for (const [name, fn] of cases) {
  try {
    fn();
    console.log('PASS ' + name);
  } catch (e) {
    failed++;
    console.log('FAIL ' + name + '\n  ' + (e && e.message));
  }
}
fs.rmSync(tmpRoot, { recursive: true, force: true });
if (failed > 0) {
  console.log('HM17_BAICHUAN_PLUGIN_FAIL ' + failed + '/' + cases.length);
  process.exit(1);
}
console.log('HM17_BAICHUAN_PLUGIN_OK ' + cases.length + ' 个用例');
