'use strict';

// Execute the real ArkTS store and entry checks with synthetic config replies, no bridge data.
const path = require('node:path');
const fs = require('node:fs');
const { test } = require('node:test');
const assert = require('node:assert/strict');
const loader = path.join(process.env.DEVECO_SDK_HOME || '/Applications/DevEco-Studio.app/Contents/sdk',
  'default/openharmony/ets/build-tools/ets-loader');
const ts = require(process.env.COULI_HM_TYPESCRIPT || path.join(loader, 'node_modules/typescript'));
const root = path.resolve(__dirname, '../../..');
const core = path.join(root, 'common/core/src/main/ets/clientcore');
const app = path.join(root, 'entry/src/main/ets/agent');

function load(source) {
  const exports = {};
  const text = fs.readFileSync(source, 'utf8');
  const { outputText } = ts.transpileModule(text, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
  });
  Function('exports', 'require', outputText)(exports, id => {
    if (['../bridge/BridgeOriginsVerifier', '../bridge/LinkRules', '../config/EnvironmentSwitchGate'].includes(id)) return {};
    if (id === 'core') return { ConfigStore, SessionState: load(path.join(core, '../router/GuardState.ets')).SessionState };
    if (!id.startsWith('.')) throw new Error('Unexpected import ' + id);
    return load(path.resolve(path.dirname(source), id + '.ets'));
  });
  return exports;
}
const { ConfigStore, ConfigReply } = load(path.join(core, 'ConfigStore.ets'));
const { AgentEntryConfirmation } = load(path.join(app, 'AgentEntryConfirmation.ets'));
const grant = '{"features":{"flags":{"agent.entry.visible":true}},"agent":{"enabled":true}}';

function rig() {
  const replies = [];
  const store = new ConfigStore(() => null, () => {}, (_, done) => replies.push(done), () => 1, grant);
  const gate = new AgentEntryConfirmation();
  let current;
  const switchTo = id => { current = id; gate.sync(store, id); };
  const visible = () => gate.visible(store, current);
  const reply = (body = grant, kind = ConfigReply.OK) => replies.shift()(new ConfigReply(kind, body, 'v'));
  return { store, gate, switchTo, visible, reply };
}

test('No authority from bundle, previous account or unconfirmed session', () => {
  const h = rig();
  h.switchTo('A/bound');
  assert.equal(h.visible(), false);
  assert.equal(h.store.issuedFetchId, 0);
  h.store.onColdStart();
  h.reply();
  assert.equal(h.visible(), true);
  h.switchTo('B/bound');
  assert.equal(h.visible(), false);
  h.switchTo('B/bound');
  h.reply();
  assert.equal(h.store.issuedFetchId, 2);
  assert.equal(h.visible(), true);
});

test('Logout with a delayed previous reply, then a failed new request, stays hidden until recovery', () => {
  const h = rig();
  h.switchTo('A/bound');
  h.store.onColdStart();
  h.switchTo('B/bound');
  h.switchTo('guest');
  h.reply();
  assert.equal(h.visible(), false);
  assert.equal(h.store.issuedFetchId, 2);
  h.reply(null, ConfigReply.FAILURE);
  assert.equal(h.visible(), false);
  h.store.onForeground();
  h.reply();
  assert.equal(h.visible(), true);
});

test('Binding on the same account requires a new confirmation, including valid 304', () => {
  const h = rig();
  h.switchTo('A/pending');
  h.store.onColdStart();
  h.reply();
  h.switchTo('A/bound');
  assert.equal(h.visible(), false);
  assert.equal(h.store.issuedFetchId, 2);
  h.reply(null, ConfigReply.NOT_MODIFIED);
  assert.equal(h.visible(), true);
});

test('Missing, malformed, and disabled switches cannot open the entry', () => {
  const h = rig();
  h.switchTo('A/bound');
  h.store.onColdStart();
  for (const body of ['{}', '{"agent":{"enabled":true}}', grant.replace('enabled":true', 'enabled":false'),
    grant.replace('visible":true', 'visible":"true"'), grant.replace('visible":true', 'visible":false')]) {
    h.reply(body);
    assert.equal(h.visible(), false);
    h.store.onForeground();
  }
  h.reply();
  assert.equal(h.visible(), true);
});

test('A late owner cannot use the previous grant between identity change and sync', () => {
  const h = rig();
  h.switchTo('A');
  h.store.onColdStart();
  h.reply();
  assert.equal(h.gate.visible(h.store, 'B'), false);
});

test('Resolving an existing binding stays visible. Only a successful bind or a different scope refreshes', () => {
  const h = rig();
  const scope = { epoch: 1, loginSerial: 2, sessionGeneration: 3, account: 'member',
    privacy: 'initial', credentialsAllowed: false, apiBase: 'initial' };
  const owner = (state, bound = 0) => AgentEntryConfirmation.owner('staging', 'consented', scope, state, bound);
  h.switchTo(owner('logged_in'));
  h.store.onColdStart();
  h.reply();
  assert.equal(h.visible(), true);
  Object.assign(scope, { credentialsAllowed: true, privacy: 'settled', apiBase: 'resolved' });
  h.switchTo(owner('phone_bound'));
  assert.equal(h.store.issuedFetchId, 1);
  assert.equal(h.visible(), true);
  h.switchTo(owner('phone_bound', 1));
  assert.equal(h.store.issuedFetchId, 2);
  assert.equal(h.visible(), false);
  h.reply(null, ConfigReply.NOT_MODIFIED);
  assert.equal(h.visible(), true);
  h.switchTo(owner('restricted', 1));
  assert.equal(h.visible(), false);
  h.reply();
  scope.loginSerial++;
  assert.equal(h.gate.visible(h.store, owner('restricted', 1)), false);
});

test('AppAgent wires scope changes and confirmed updates to both entry surfaces', () => {
  const code = fs.readFileSync(path.join(app, 'AppAgent.ets'), 'utf8');
  assert.match(code, /entryConfirmation\.sync\(/);
  assert.match(code, /entryConfirmation\.visible\(/);
  assert.match(code, /AgentEntryVisibility\.shared\.refresh\(\)/);
  assert.match(code, /ShellState\.shared\.agentEntryVisible = AppAgent\.entryVisible\(\)/);
});
