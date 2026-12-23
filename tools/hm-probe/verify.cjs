// 使用 DevEco 自带的 TypeScript 校验真实探测代码。没有联网、系统跳转或读取真实剪贴板。
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const sdk = process.env.DEVECO_SDK_HOME || '/Applications/DevEco-Studio.app/Contents/sdk';
const ts = require(path.join(sdk, 'default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'));
const base = path.join(__dirname, 'entry/src/main');
const read = (file) => fs.readFileSync(path.join(base, file), 'utf8');
const manifest = JSON.parse(read('module.json5')).module;
const specs = JSON.parse(fs.readFileSync(path.resolve(__dirname, '../../contracts/snapshot/specs/events.json'), 'utf8'));
const parse = (source, imports = {}) => {
  const js = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.CommonJS,
    target: ts.ScriptTarget.ES2021, experimentalDecorators: true } }).outputText;
  const exports = {};
  new Function('exports', 'require', 'ObservedV2', 'Trace', js)(exports, (id) => {
    assert(Object.hasOwn(imports, id), 'unexpected native import ' + id);
    return imports[id];
  }, (c) => c, () => {});
  return exports;
};
const rules = parse(read('ets/ProbeRules.ets'));
const { ProbeRules: R } = rules;
const text = parse(read('ets/ProbeText.ets'));
const native = { result: 'requested', linked: true, async onConsented() { return native.result; } };
const events = [];
let installed = true, response = 0, count = 0;
const { ProbeJump } = parse(read('ets/ProbeJump.ets'), {
  './ProbeRules': rules, './ProbeText': text, './PrivacyGate': { PrivacyGate: native },
  '@kit.AbilityKit': { bundleManager: { canOpenLink: () => installed } },
  '@kit.ArkTS': { util: { generateRandomUUID: () => 'test-' + (++count) } },
  '@kit.RemoteCommunicationKit': { rcp: {
    Request: class { constructor(url, method, headers, payload) { events.push({ url, method, headers, payload }); } },
    createSession: (opts) => {
      assert.equal(opts.requestConfiguration.transfer.autoRedirect, false);
      return { close() {}, async fetch() {
        return { statusCode: 200, toJSON: () => ({ code: 0, data: { dropped_count: response } }) };
      }};
    }
  }}
});
const id = '0199a3b4-5c6d-7e8f-9a0b-1c2d3e4f5a70', next = id.slice(0, -1) + '1';
const app = 'https://l-stg.couliapp.cn/r/LinkLanding?link_id=' + id;
const result = (platform, primary, fallbacks = []) => ({
  platform, link_id: id, data: { attempt_id: next, price_changed: false, new_link_id: next,
    jump: { primary, fallbacks, expire_at: new Date(Date.now() + 100000).toISOString() } }
});
const run = async () => {
  assert.equal(manifest.requestPermissions.length, 1);
  assert.equal(manifest.requestPermissions[0].name, 'ohos.permission.INTERNET');
  const skills = manifest.abilities[0].skills;
  assert.deepEqual(skills.find((m) => m.actions.includes('ohos.want.action.sendData')).uris.map((u) => u.utd),
    ['general.plain-text', 'general.hyperlink', 'general.image']);
  assert.equal(skills.find((m) => m.domainVerify).uris[0].host, 'l-stg.couliapp.cn');
  assert.equal(R.callback(app), 'app_link');
  assert.equal(R.callback('couli-probe://callback?test=1'), 'callback');
  for (const invalid of [app + '&target=Wallet', app + '#foo', app.replace('l-stg.', 'l.'), app.replace('https:', 'http:'),
    'couli://callback', 'couli-probe://callback.evil', app.replace('.cn/', '.cn.evil/'), app.replace(id, '../Login')]) {
    assert.equal(R.callback(invalid), '');
  }
  assert.equal(R.accepts('pdd', 'scheme', 'pinduoduo://test'), true);
  assert.equal(R.accepts('jd', 'scheme', 'openApp.jdMobile://test'), true);
  assert.equal(R.accepts('taobao', 'sdk', 'https://s.click.taobao.com/path'), true);
  for (const invalid of ['javascript:void(0)', 'https://jd.com.evil/', 'https://jd.com@other.net', 'http://jd.com/',
    'https://jd.com\\@other.net', 'https://jd.com:80/abc', 'https://jd.com\n/', 'https://taobao.com/']) {
    assert.equal(R.accepts('jd', 'h5', invalid), false);
  }
  const scheme = { type: 'scheme', value: 'openApp.jdMobile://probe?params=sample' };
  const universal = { type: 'universal_link', value: 'https://item.jd.com/sample' };
  const h5 = { type: 'h5', value: 'https://u.jd.com/sample' };
  const plan = result('jd', scheme, [universal, h5]);
  assert.equal(R.plan(JSON.stringify(plan), Date.now() + 999999), null);
  assert.equal(R.plan('x'.repeat(32769), 1), null);
  assert.equal(R.plan(JSON.stringify({ ...plan, data: { ...plan.data, price_changed: true } }), 1), null);
  const calls = [];
  const context = {
    async openLink(url, options) { calls.push(options.appLinkingOnly ? 'universal_link' : 'scheme'); throw Error('failed'); },
    async startAbility() { calls.push('h5'); }
  };
  const flow = new ProbeJump();
  flow.edit(JSON.stringify(plan));
  flow.review();
  assert(flow.ready);
  await flow.start(context, () => true);
  assert.equal(calls.length, 0);
  flow.allowed = true;
  await flow.start(context, () => true);
  assert.deepEqual(calls, ['scheme', 'universal_link', 'h5']);
  assert.equal(events.length, 0);
  assert.equal(flow.pending, true);
  const rows = JSON.parse(flow.preview);
  assert.deepEqual(rows.map((x) => x.result), ['failed', 'failed', 'requested']);
  assert.equal(new Set(rows.map((x) => x.event_id)).size, 3);
  const fields = { ...specs.common_fields, ...specs.events.link_jump.fields };
  for (const row of rows) {
    assert.equal(row.link_id, next);
    assert.equal(row.attempt_id, next);
    assert.equal(row.installed, 'true');
    for (const [key, value] of Object.entries(row)) {
      assert(Object.hasOwn(fields, key), 'unapproved field ' + key);
      if (fields[key].values) assert(fields[key].values.includes(value), key);
    }
  }
  response = 1;
  await flow.send();
  assert.equal(flow.pending, true);
  response = 0;
  await flow.send();
  assert.equal(events.length, 2);
  assert(!events[0].payload.includes('sample'));
  assert.equal(events[0].payload, events[1].payload);
  assert.equal(events[0].url, 'https://api-stg.couliapp.cn/v1/events');
  assert.equal(flow.pending, false);
  const sdk = { type: 'sdk', value: 'https://untrusted.net/', sdk: { open_by: 'url', url: 'https://s.click.taobao.com/ok' } };
  const taobao = result('taobao', sdk, [{ type: 'h5', value: 'https://taobao.com/' }]);
  assert.equal(R.plan(JSON.stringify(taobao), 1).steps[0].url, sdk.sdk.url);
  assert.equal(R.plan(JSON.stringify(result('taobao', { type: 'sdk', value: sdk.sdk.url })), 1), null);
  flow.edit(JSON.stringify(taobao));
  flow.review();
  flow.allowed = true;
  native.result = 'unknown';
  await flow.start(context, () => true);
  assert.equal(JSON.parse(flow.preview).length, 1);
  assert.equal(JSON.parse(flow.preview)[0].sdk_open_by, 'url');
  assert.equal(calls.length, 3);
  flow.clear();
  assert.equal(flow.preview, '');
  assert.equal(flow.pending, false);
  console.log('PASS HM-09 manifest, incoming URLs, plan validation, explicit consent, fallback, reporting, SDK timeout');
};
run().catch((e) => { console.error(e); process.exitCode = 1; });
