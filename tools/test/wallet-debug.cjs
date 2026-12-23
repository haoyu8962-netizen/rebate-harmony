/** 在宿主机执行调试包的钱包模拟服务。仅替换无关的 ArkTS 模块，不经过任何网络端点。 */
'use strict'
const fs = require('node:fs')
const path = require('node:path')
const vm = require('node:vm')
const assert = require('node:assert/strict')
const devEco = process.env.DEVECO_HOME || '/Applications/DevEco-Studio.app/Contents'
const ts = require(path.join(devEco, 'sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'))
const root = path.resolve(__dirname, '../..')
const staging = path.join(root, 'entry/src/staging/ets/variant')
function compile(file, deps, slice) {
  const source = fs.readFileSync(file, 'utf8')
  const result = ts.transpileModule(slice ? slice(source) : source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 }
  })
  const exports = {}
  vm.runInNewContext(result.outputText, { exports, require: name => {
    assert.ok(Object.hasOwn(deps, name), 'unexpected dependency ' + name)
    return deps[name]
  } }, { filename: file, timeout: 3000 })
  return exports
}
const generated = compile(path.join(root, 'common/generated/src/main/ets/ContractEnums.ets'), {})
const answers = compile(path.join(staging, 'DebugFakeSearch.ets'), {}, text =>
  text.match(/export class FakeAnswer\s*\{[\s\S]*?\n\}/)[0])
const { DebugFakeWallet: service } = compile(path.join(staging, 'DebugFakeWallet.ets'),
  { core: {}, generated, './DebugFakeSearch': answers })
function post(url, data, key, token) {
  return service.answer('/v1/' + url, 'POST', JSON.stringify(data), token, 'test-session', () => true, key)
}
const pay = (amount, key, token) => post('withdrawals', { amount_fen: amount }, key, token)
service.reset('')
const first = pay(1000, 'A')
assert.equal(first.code, 0)
assert.equal(JSON.parse(first.data).amount_fen, 1000)
assert.equal(pay(1000, 'A').data, first.data)
assert.equal(pay(500, 'A').code, 20901)
assert.notEqual(pay(1000, 'B').data, first.data)
assert.equal(pay(-1, 'C').code, 20001)
assert.equal(pay(1.1, 'C').code, 20001)
assert.equal(post('auth/step-up', { action: 'withdraw', code: '123456' }).code, 20001)
assert.equal(post('auth/sms-codes', { purpose: 'step_up', action: 'withdraw' }).code, 20001)
for (const action of ['phone_change', 'account_deletion', 'payout_account_change']) {
  assert.equal(post('auth/sms-codes', { purpose: 'step_up', action }).code, 0)
}
assert.equal(post('auth/step-up', { action: 'payout_account_change', code: '123456' }).code, 20001)
const save = (key, token) => service.answer('/v1/me/payout-account', 'PUT',
  '{"payout_method":"alipay","alipay_logon_id":"13800135678","payee_name":"测试三"}',
  token, 'test-session', () => true, key)
assert.equal(save('A').code, 10003)
const grant = post('auth/step-up', { action: 'payout_account_change', code: '123456',
  summary: { payout_method: 'alipay', alipay_logon_id: '13800135678' } })
assert.equal(grant.code, 0)
const token = JSON.parse(grant.data).step_up_token
assert.equal(pay(500, 'C', token).code, 0)
assert.equal(save('D', token).code, 0)
assert.equal(save('D', token).code, 0)
assert.equal(save('E', token).code, 10003)
for (const [scene, code] of [['pending', -1], ['blocked', 44001], ['amount_rejected', 30303]]) {
  service.reset(scene)
  assert.equal(pay(1000, 'A').code, code)
}
console.log('PASS D38 — DebugFakeWallet, retry, conflict, step-up boundaries and failure scenarios')
