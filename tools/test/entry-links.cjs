/** 宿主自查。执行真实 AppOrders 构造的回调和热词加载器。仅模拟界面、路由出口与传输，不发送网络请求。 */
'use strict'
const fs = require('node:fs')
const path = require('node:path')
const assert = require('node:assert/strict')
const vm = require('node:vm')
const devEco = process.env.DEVECO_HOME || '/Applications/DevEco-Studio.app/Contents'
const ts = require(path.join(devEco, 'sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'))
const root = path.resolve(__dirname, '../..')
const core = 'common/core/src/main/ets/'
const app = 'entry/src/main/ets/'
const read = name => fs.readFileSync(path.join(root, name + '.ets'), 'utf8')
function run(name, dependencies, body = read(name), globals = {}) {
  const js = ts.transpileModule(body, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 }
  }).outputText
  const exports = {}
  vm.runInNewContext(js, {
    exports, ...globals,
    require(key) {
      assert.ok(Object.hasOwn(dependencies, key), 'Unexpected dependency ' + key)
      return dependencies[key]
    }
  }, { filename: name + '.ets', timeout: 4000 })
  return exports
}

function part(name, declarations) {
  const file = ts.createSourceFile(name + '.ts', read(name), ts.ScriptTarget.ES2020, true)
  const selected = file.statements.filter(item => declarations.includes(item.name?.text))
  assert.equal(selected.length, declarations.length)
  return selected.map(item => item.getText(file)).join('\n')
}

function orderEntries() {
  const json = run(core + 'orders/OrderJson', { '@kit.PerformanceAnalysisKit': {} })
  const actions = run(core + 'orders/OrderPresentation', {
    './OrderJson': json, '../network/ErrorActionMapper': {}, '../router/RouteParamValidator': {},
    '../search/SearchController': {}, generated: {}
  })
  const entries = run(core + 'orders/OrderEntries', { './OrderJson': json, './OrderPresentation': actions })
  const pending = run(core + 'orders/PendingTrackController', {}, part(core + 'orders/PendingTrackController',
    ['PendingTrackController', 'PendingTrackSnapshot']))
  // 只取完整方法体，执行三处注入的 open 回调。业务层的历史路由在应用装配时按页面用途确定。
  const name = app + 'orders/AppOrders'
  const source = ts.createSourceFile(name + '.ts', read(name), ts.ScriptTarget.ES2020, true)
  const cls = source.statements.find(item => item.name?.text === 'AppOrders')
  const methods = cls.members.filter(method => ['listConfig', 'detailConfig', 'pendingHost'].includes(method.name?.text))
  assert.equal(methods.length, 3)
  class Stub {}
  let alive = true
  const opened = []
  const { AppOrders } = run(name, {}, 'export class AppOrders {\n' +
    methods.map(method => method.getText(source)).join('\n') + '\n}', {
    ...entries, OrderListPageConfig: Stub, OrderDetailDeps: Stub, OrderDetailPageConfig: Stub,
    OrderDetailController: class { alive() { return alive } }, Routes: {}, routeString: (arg, key) => arg[key],
    AgentAskEntry: Stub, AgentEntryVisibility: {}, AgentDraftTexts: { text: () => '' },
    AppAgent: { shared: { contextSource() {} } },
    AppLogin: { openCustomerService() { assert.fail('unexpected customer service invocation') } },
    PendingTrackDeps: class { static pushVia() {} }, PendingTrackUi: class { bind() {} },
    PendingTrackPosition: Stub, PendingTrackHost: class { constructor(controller) { this.controller = controller } },
    PendingTrackController: class {
      constructor(d) {
        return Object.assign(Object.create(pending.PendingTrackController.prototype), {
          d, left: false, state: { cards: [{ id: 2, claimEntry: true }] }
        })
      }
    },
    AppRouting: { shared: { openInApp(route, params) { opened.push([route, JSON.parse(JSON.stringify(params))]) } } }
  })
  const orders = Object.assign(new AppOrders(), {
    listConfigInstance: null, listInstance: {}, hub: { attachPending() {}, addPending() {}, attachDetail() {}, addDetail() {} }
  })
  const list = orders.listConfig()
  list.entries.findOrder()
  list.entries.openDetail({ order_id: 'example' })
  list.entries.goHome()
  const detail = orders.detailConfig({ order_id: 'example' }, () => {}).entries
  const item = { reason_action: ['CLAIM', 'REAUTH'], order_status: 'INVALID', platform: 'taobao' }
  assert.equal(detail.action(item, 'claim'), true)
  assert.equal(detail.action({ reason_action: ['REAUTH'] }, 'claim'), false)
  assert.equal(detail.action(item, 'reauth'), true)
  alive = false
  assert.equal(detail.action(item, 'claim'), false)
  const controller = orders.pendingHost().controller
  assert.equal(controller.claim({ id: 1, claimEntry: true }), false)
  assert.equal(controller.claim({ id: 2, claimEntry: false }), false)
  assert.equal(controller.claim(controller.state.cards[0]), true)
  assert.deepEqual(opened, [
    ['Help', {}], ['OrderDetail', { order_id: 'example' }], ['Home', {}], ['Help', {}],
    ['AuthManage', {}], ['Help', {}]
  ])
  console.log('PASS AppOrders list, detail and pending card -> Help with empty params, stale and unrelated actions')
}

async function hotWords() {
  const api = run(core + 'network/ApiClient', {}, part(core + 'network/ApiClient', ['ApiRequest', 'ApiOutcome']))
  const code = run(core + 'text/CodePoints', {})
  const { SearchHotWords } = run(app + 'search/SearchHotWords', { core: { ...api, ...code } })
  const isKeyword = word => word !== 'not-a-keyword'
  const data = {
    default_word: ' 示例 ',
    hot_words: [' 热词 ', '热词', '🍐'.repeat(20), '🍐'.repeat(21), 'not-a-keyword', 'bad://url', '茶']
      .map(text => ({ text }))
  }
  const displayed = []
  let complete
  let canceled = false
  const hot = new SearchHotWords({
    request(req) {
      assert.equal(req.operationId, 'getSearchHotWords')
      assert.equal(req.singleShot, true)
      assert.equal(req.autoRetry, false)
      assert.equal(req.query, '')
      return new Promise(resolve => { complete = () => resolve({ outcome: 'success', code: 0, data }) })
    },
    cancelOwned(owner) { assert.equal(owner(), false); canceled = true }
  }, () => true, isKeyword)
  const publish = (words, hint) => displayed.push([[...words], hint])
  const first = hot.load(publish)
  complete()
  await first
  assert.deepEqual(displayed, [[['热词', '🍐'.repeat(20), '茶'], '示例']])
  assert.equal(hot.canSelect('示例'), false)
  assert.equal(hot.canSelect('热词'), true)
  const late = hot.load(publish)
  hot.cancel()
  complete()
  await late
  assert.equal(canceled, true)
  assert.equal(hot.canSelect('热词'), false)
  assert.equal(displayed.length, 1)
  assert.equal(SearchHotWords.placeholder({ default_word: 'https://invalid.example' }, isKeyword), '')
  console.log('PASS search hot words, Unicode lengths, default hint, invalid links and stale responses')
}
orderEntries()
hotWords().catch(error => { console.error(error); process.exitCode = 1 })
