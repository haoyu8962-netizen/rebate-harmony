// HM-08 / APP-10。node tools/test/agent-card-schema.cjs
// 只读锁定的契约与样例，运行真实 SSE、帧和卡片解码、消息归约及历史页解析。
'use strict'
const fs = require('node:fs')
const path = require('node:path')
const vm = require('node:vm')
const assert = require('node:assert/strict')
const test = require('node:test')
const root = path.resolve(__dirname, '../..')
const devEco = process.env.DEVECO_HOME || (process.platform === 'win32' ?
  'C:/Program Files/Huawei/DevEco Studio' : '/Applications/DevEco-Studio.app/Contents')
const sdk = process.env.DEVECO_SDK_HOME || path.join(devEco, 'sdk')
const loader = path.join(sdk, 'default/openharmony/ets/build-tools/ets-loader')
const ts = require(process.env.COULI_HM_TYPESCRIPT || path.join(loader, 'node_modules/typescript'))

const read = file => fs.readFileSync(path.join(root, file), 'utf8')
const contract = file => read('contracts/snapshot/contracts/' + file)
const schema = JSON.parse(contract('agent-stream.schema.json')).$defs
const fixture = name => contract('fixtures/agent-streams/' + name + '.ndjson').trim().split(/\r?\n/).map(line => JSON.parse(line))
const loaded = new Map()
function load(name) {
  const file = path.resolve(root, name + '.ets')
  if (loaded.has(file)) return loaded.get(file)
  const exports = {}
  loaded.set(file, exports)
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS }
  }).outputText
  function dependency(id) {
    if (id === 'generated/ets/DebugOnly') return load('common/generated/src/release/ets/DebugOnly')
    if (id === 'generated') return load('common/generated/Index')
    return new Proxy({}, { get(_, key) {
      assert.ok(id.startsWith('.'), 'Unexpected dependency ' + id)
      return load(path.resolve(path.dirname(file), id))[key]
    } })
  }
  vm.compileFunction(code, ['require', 'exports'], { filename: file })(dependency, exports)
  return exports
}

const agent = name => load('common/core/src/main/ets/agent/' + name)
const { AgentFrameDecoder, AgentCardDecoder } = agent('AgentDecoder')
const { AgentSse } = agent('AgentSse')
const { StreamReducer } = agent('StreamReducer')
const { AgentHistory } = agent('AgentHistory')
const { Routes } = load('common/generated/Index')
const normal = fixture('normal')
const cardOf = (events, type) => events.find(e => e.event === 'card' && e.data.type === type).data
const list = cardOf(normal, 'product_list')
const quote = cardOf(normal, 'rebate_quote')

const { AgentController, AgentDeps, AgentIdentity, AgentRunTicket } = agent('AgentController')
const { RetryAfterGate } = load('common/core/src/main/ets/network/RetryAfterGate')
const identity = new AgentIdentity('test', AgentIdentity.MEMBER, 'demo', 's1', 0, 1)
const key = () => identity.key
const controller = new AgentController(new AgentDeps(identity, key, new RetryAfterGate(() => 0, key, false)))
function view(card) {
  return controller.cardView({ run: new AgentRunTicket(1, 1, 'sample', 'local'), revoked: false, products: new Map() }, card, false)
}

const routes = Routes.all
const clone = value => JSON.parse(JSON.stringify(value))
const products = card => card.type === 'product_list' ? card.data.items : [card.data.product]
const historyCard = ({ seq, ...card }) => card
const parse = raw => AgentCardDecoder.parse(raw, 'stream', routes)

// 真正的 SSE 帧按块输入。保留原 fixture 的 meta、工具、ping、正文、相邻卡、建议和 done。
function stream(events) {
  const wire = events.map(e => AgentSse.sseTextOfNdjsonLine(JSON.stringify(e))).join('')
  const sse = new AgentSse()
  let state = StreamReducer.initial()
  for (let i = 0; i < wire.length; i += 89) {
    for (const item of sse.feed(wire.slice(i, i + 89))) {
      if (item.kindRaw === 'ping') continue
      const frame = AgentFrameDecoder.frame(item)
      assert.equal(frame.result, 'ok')
      state = StreamReducer.frame(state, frame, routes)
    }
  }
  assert.equal(state.status, 'done')
  assert.equal(state.lastSeq, events.at(-1).id)
  return state.cards
}
function history(raw) {
  const page = AgentHistory.page({
    items: [{ message_id: normal[0].data.message_id, role: 'assistant', text: '样例回复',
      created_at: '2026-10-06T10:00:00+08:00', finish_reason: 'stop', cards: raw.map(historyCard) }],
    expired: false, next_cursor: null
  }, routes)
  assert.equal(page.dropped, 0)
  assert.equal(page.items.length, 1)
  return page.items[0].cards
}
function decode(raw) {
  return raw.map(parse)
}
function reduce(raw) {
  let index = 0
  return stream(normal.map(e => e.event === 'card' ? { ...e, data: raw[index++] } : e))
}
function known(card, expected, origin) {
  assert.equal(card.kind, 'known', expected.type + ' 应保留为已知卡')
  assert.equal(card.origin, origin)
  assert.equal(card.type, expected.type)
  assert.equal(card.cardId, expected.card_id)
  const rendered = view(card)
  const source = products(expected)
  assert.equal(rendered.products.length, source.length)
  for (const [index, p] of source.entries()) {
    const shown = rendered.products[index]
    // 缺省按 null，不从 spec_text、价格、match_tag 推断；商品归属和金额一律沿用契约样例。
    const canonical = product => ({ ...product, price_spec_hint: product.price_spec_hint ?? null })
    assert.deepEqual(canonical(shown.json), canonical(p))
    assert.equal(shown.detail.route, 'ProductDetail')
    assert.deepEqual(shown.detail.params, { platform: p.platform, product_key: p.product_key, item_ref: p.item_ref })
    assert.equal(shown.buy.linkId, p.link_id)
    assert.deepEqual(canonical(shown.buy.product), canonical(p))
  }
}
function fallback(card, expected, reason) {
  assert.equal(card.kind, 'fallback', reason)
  assert.equal(card.fallbackText, expected.fallback_text)
  assert.deepEqual(card.data, {}, reason)
  const v = view(card)
  assert.ok(v.fallbackPlain.trim())
  assert.doesNotMatch(v.fallbackPlain, /:\/\/|www\.|￥AbCdEfGh12￥/)
  assert.deepEqual([v.products, v.chips, v.earningsTaps], [[], [], []], reason)
  assert.deepEqual([v.guide, v.order, v.rule, v.auth, v.handoff, v.claim], Array(6).fill(null), reason)
}
const flows = { decode, reduce, history }

test('locked_product_card_is_closed_with_one_nullable_optional_price_qualifier', () => {
  const card = schema.product_card
  const openapi = JSON.parse(contract('openapi.json')).components.schemas
  assert.equal(schema.card_product_list.properties.items.items.$ref, '#/$defs/product_card')
  assert.equal(schema.card_rebate_quote.properties.product.$ref, '#/$defs/product_card')
  assert.equal(card.additionalProperties, false)
  assert.deepEqual(Object.keys(card.properties).filter(k => !card.required.includes(k)), ['price_spec_hint'])
  assert.deepEqual(new Set(card.properties.price_spec_hint.enum), new Set(['price_from', 'spec_uncertain', null]))
  assert.deepEqual(new Set(card.properties.price_spec_hint.enum), new Set(openapi.ProductCard.properties.price_spec_hint.enum))
  assert.equal(openapi.AgentHistoryCard.additionalProperties, false)
  assert.deepEqual(Object.keys(historyCard(list)).sort(), openapi.AgentHistoryCard.required.slice().sort())
})

for (const [flow, run] of Object.entries(flows)) {
  const origin = flow === 'history' ? 'history' : 'stream'
  for (const hint of [undefined, null, 'price_from', 'spec_uncertain']) {
    test(flow + '_product_list_and_rebate_quote_' + (hint === undefined ? 'absent' : String(hint)), () => {
      const raw = clone([list, quote])
      for (const card of raw) for (const p of products(card)) {
        if (hint !== undefined) p.price_spec_hint = hint
      }
      const expected = clone(raw)
      const result = run(raw)
      assert.deepEqual(result.map(c => c.kind), ['known', 'known'], '两种商品卡都必须保留')
      result.forEach((card, i) => known(card, expected[i], origin))
    })
  }

  test(flow + '_qualifier_is_per_item_independent_of_match_and_layout', () => {
    const raw = clone([list, quote])
    raw[0].data.layout = 'grid'
    products(raw[0])[0].price_spec_hint = 'spec_uncertain'
    products(raw[0])[1].price_spec_hint = 'price_from'
    const expected = clone(raw)
    const result = run(raw)
    assert.equal(result.length, 2)
    result.forEach((card, i) => known(card, expected[i], origin))
  })
}

// 带合法新字段的坏数据与旧格式坏数据都必须降级。列表中的一项坏掉时不拼接其余商品。
const malformed = {
  extra: p => { p.new_key = null },
  missing: p => { delete p.link_id },
  bad_match: p => { p.match_tag = 'price_from' },
  bad_source: p => { p.source = 'other' },
  bad_platform: p => { p.platform = 'new_market' },
  bad_price: p => { p.price_fen = 1.25 },
  unsafe_price: p => { p.final_price_fen = Number.MAX_SAFE_INTEGER + 1 },
  wrong_type: p => { p.coupon_fen = '3' },
  null_rebate: p => { p.rebate_min_fen = null },
  unknown_with_amount: p => { p.rebate_basis = 'amount_unknown' },
  missing_tlj: p => { p.benefit_tags = ['taolijin'] },
  invalid_tlj_amount: p => { p.tlj = { amount_fen: 0.5, remain: 1, kind: 'ours' } },
  no_price_basis: p => { p.disclaimer_keys = ['rebate_estimate'] },
  direct_jump: p => { p.jump = { type: 'scheme', value: 'demo://open' } },
  direct_route: p => { p.route = 'OrderList' },
  cta_route: p => { p.cta.route = 'Wallet' },
  cta_url: p => { p.cta.url = 'https://example.invalid/x' },
  bad_text_key: p => { p.cta.text_key = 'demo://open' }
}
for (const invalid of ['price_range', 'matched', '', false, 1, [], { route: 'Help' }]) {
  malformed['hint=' + JSON.stringify(invalid)] = p => { p.price_spec_hint = invalid }
}

for (const [flow, run] of Object.entries(flows)) {
  for (const withHint of [false, true]) {
    test(flow + '_malformed_product_and_actions_' + (withHint ? 'with_hint' : 'legacy'), () => {
      for (const [reason, mutate] of Object.entries(malformed)) {
        const raw = clone([list, quote])
        for (const card of raw) {
          const item = products(card).at(-1)
          if (withHint) item.price_spec_hint = 'price_from'
          mutate(item)
        }
        const result = run(raw)
        assert.equal(result.length, 2, reason)
        result.forEach((card, i) => fallback(card, raw[i], reason))
      }
    })
  }
  test(flow + '_strict_parent_shapes_and_neighbor_isolation', () => {
    const raw = clone([list, quote])
    raw[0].data.price_spec_hint = 'price_from'
    const first = run(raw)
    fallback(first[0], raw[0], '字段只能属于每件商品')
    assert.equal(first[1].kind, 'known')
    const next = clone([list, quote])
    next[1].data.material.price_spec_hint = 'spec_uncertain'
    const second = run(next)
    assert.equal(second[0].kind, 'known')
    fallback(second[1], next[1], '素材对象保持封闭')
  })
  test(flow + '_future_type_or_version_has_only_restricted_fallback', () => {
    const future = cardOf(fixture('unknown-card'), 'future_card')
    future.schema_version = 1
    future.data = { route: 'Help', url: 'https://example.invalid/x' }
    future.fallback_text = '版本暂不支持 https://example.invalid/x demo://open ￥AbCdEfGh12￥'
    const newer = { ...clone(quote), schema_version: 2 }
    const input = [future, newer]
    const cards = run(input)
    assert.equal(cards.length, 2)
    cards.forEach((card, i) => fallback(card, input[i], '未知卡或高版本'))
  })
}

test('invalid_envelope_is_dropped_instead_of_becoming_a_fallback_action', () => {
  const bad = { ...list, price_spec_hint: 'price_from' }
  assert.equal(parse(bad).kind, 'invalid')
  const item = AgentSse.fromNdjsonLine(JSON.stringify({ id: list.seq, event: 'card', data: bad }))
  const frame = AgentFrameDecoder.frame(item)
  assert.equal(frame.result, 'invalid_frame')
  const meta = AgentFrameDecoder.frame(AgentSse.fromNdjsonLine(JSON.stringify(normal[0])))
  const state = StreamReducer.frame(StreamReducer.initial(), meta, routes)
  assert.deepEqual(StreamReducer.frame(state, frame, routes), state)
  assert.deepEqual(history([bad, quote]).map(c => c.type), ['rebate_quote'])
})

test('page_guide_stays_route_limited_without_product_extensions', () => {
  const guide = cardOf(fixture('normal-page-guide'), 'page_guide')
  assert.equal(view(parse(guide)).guide.route, guide.data.route)
  for (const patch of [{ price_spec_hint: null }, { params: {} }, { route: 'demo://open' }, { route: 'NotRegistered',
    text_key: 'agent.guide.NotRegistered' }]) {
    const bad = { ...guide, data: { ...guide.data, ...patch } }
    fallback(parse(bad), bad, '页面引导不接收附加字段或未授权路由')
    fallback(history([bad])[0], bad, '历史引导保持相同限制')
  }
})

// 按 UTF-8 字节分片，与上方按字符串分块的宿主交叉核对。
function makeHintProduct(baseItem, seqIndex, patch = {}) {
  const item = clone(baseItem)
  delete item.price_spec_hint
  item.card_id = 'c' + (200 + seqIndex)
  item.product_key = item.platform + ':hint-' + seqIndex
  item.item_ref = 'hint-ref-' + seqIndex
  item.link_id = '019a0000-0000-7000-8000-' + String(seqIndex).padStart(12, '0')
  item.title = '演示规格商品-' + seqIndex
  for (const [k, v] of Object.entries(patch)) {
    if (v === undefined) delete item[k]
    else item[k] = v
  }
  return item
}

function buildHintStream(cards, { duplicate = false } = {}) {
  const metaData = clone(normal[0].data)
  if (duplicate) metaData.duplicate = true
  const doneData = clone(normal.find(e => e.event === 'done').data)
  const events = [{ id: 1, event: 'meta', data: metaData }]
  let seq = 2
  for (const card of cards) {
    events.push({ id: seq, event: 'card', data: { ...clone(card), seq } })
    seq++
  }
  events.push({ id: seq, event: 'done', data: doneData })
  return events
}

function reduceBytes(events, step = 37) {
  const wire = events.map(e => AgentSse.sseTextOfNdjsonLine(JSON.stringify(e))).join('')
  const rawBytes = new TextEncoder().encode(wire)
  const sse = new AgentSse()
  let state = StreamReducer.initial()
  for (let i = 0; i < rawBytes.length; i += step) {
    const chunk = rawBytes.slice(i, i + step)
    for (const item of sse.feedBytes(chunk.buffer)) {
      if (item.kindRaw === 'ping') continue
      const frame = AgentFrameDecoder.frame(item)
      assert.equal(frame.result, 'ok')
      state = StreamReducer.frame(state, frame, routes)
    }
  }
  assert.equal(sse.finish().length, 0)
  assert.equal(state.status, 'done')
  assert.equal(state.lastSeq, events.at(-1).id)
  return state
}

function assertExactHint(card, expected) {
  const rendered = view(card)
  const source = products(expected)
  assert.equal(rendered.products.length, source.length)
  source.forEach((p, i) => {
    const shown = rendered.products[i]
    const wanted = Object.hasOwn(p, 'price_spec_hint') ? p.price_spec_hint : null
    assert.equal(shown.json.price_spec_hint ?? null, wanted)
    assert.equal(shown.buy.product.price_spec_hint ?? null, wanted)
    if (wanted === null) {
      assert.ok(!Object.hasOwn(shown.json, 'price_spec_hint') || shown.json.price_spec_hint === null)
      assert.ok(!Object.hasOwn(shown.buy.product, 'price_spec_hint') || shown.buy.product.price_spec_hint === null)
    } else {
      assert.equal(shown.json.price_spec_hint, wanted)
      assert.equal(shown.buy.product.price_spec_hint, wanted)
    }
    assert.equal(shown.detail.cardId, expected.card_id)
    assert.equal(shown.buy.cardId, expected.card_id)
    assert.equal(shown.buy.itemCardId, p.card_id)
    assert.equal(shown.buy.linkId, p.link_id)
  })
}

test('price_spec_hint_enum_null_and_absent_via_byte_stream_decoder_and_history_card', () => {
  for (const hint of [undefined, null, 'price_from', 'spec_uncertain']) {
    const singleList = clone(list)
    singleList.card_id = 'c310'
    singleList.data.items = [makeHintProduct(list.data.items[0], 1, { price_spec_hint: hint })]
    const bareQuote = clone(quote)
    bareQuote.card_id = 'c311'
    bareQuote.data.material = null
    bareQuote.data.product = makeHintProduct(quote.data.product, 2, {
      price_spec_hint: hint,
      benefit_tags: ['taolijin'],
      tlj: { amount_fen: 300, remain: 2, kind: 'ours' }
    })
    const expected = clone([singleList, bareQuote])

    for (const origin of ['stream', 'history']) {
      for (const rawCard of expected) {
        assert.deepEqual(AgentCardDecoder.decode(rawCard, origin, routes), {
          kindRaw: 'known',
          type: rawCard.type,
          cardId: rawCard.card_id,
          fallbackText: null,
          blockedRoute: null
        })
      }
    }

    const streamed = reduceBytes(buildHintStream(expected))
    assert.equal(streamed.cards.length, 2)
    assert.deepEqual(StreamReducer.normalize(streamed).cards.map(c => [c.cardId, c.kind, c.fallbackText]), [
      ['c310', 'known', null],
      ['c311', 'known', null]
    ])
    streamed.cards.forEach((card, i) => {
      known(card, expected[i], 'stream')
      assertExactHint(card, expected[i])
    })

    let histState = StreamReducer.initial()
    for (const rawCard of expected) histState = StreamReducer.historyCard(histState, rawCard, routes)
    assert.equal(histState.status, 'history')
    assert.equal(histState.cards.length, 2)
    histState.cards.forEach((card, i) => {
      known(card, expected[i], 'history')
      assertExactHint(card, expected[i])
    })
  }
})


const subtleInvalidHints = [
  'PRICE_FROM', 'Price_From', 'SPEC_UNCERTAIN', ' price_from', 'price_from ', 'spec_uncertain\n',
  'spec_unconfirmed', 'relaxed', 'null', 'none', 'unknown', 0, true,
  ['price_from'], { price_spec_hint: 'price_from' }
]

for (const [flow, run] of Object.entries(flows)) {
  test(flow + '_subtle_invalid_price_spec_hint_falls_back_and_strips_unsafe_fallback_text', () => {
    for (const invalid of subtleInvalidHints) {
      const raw = clone([list, quote])
      raw[0].fallback_text = '列表暂无法展示 https://example.invalid/list www.example.invalid demo://open ￥AbCdEfGh12￥'
      raw[1].fallback_text = '报价暂无法展示 https://example.invalid/quote www.example.invalid demo://open ￥AbCdEfGh12￥'
      raw[0].data.items[0].price_spec_hint = invalid
      raw[0].data.items[1].price_spec_hint = 'price_from'
      raw[1].data.product.price_spec_hint = invalid
      const reason = 'invalid price_spec_hint=' + JSON.stringify(invalid)
      const result = run(raw)
      assert.equal(result.length, 2, reason)
      result.forEach((card, i) => {
        fallback(card, raw[i], reason)
        assert.equal(AgentCardDecoder.decode(raw[i], flow === 'history' ? 'history' : 'stream', routes).kindRaw, 'fallback', reason)
        assert.ok(!view(card).fallbackPlain.includes(products(raw[i])[0].title), reason)
      })
    }
  })
}

test('four_qualifiers_may_mix_without_reusing_another_product_or_replaying_a_duplicate', () => {
  const mixed = clone(list)
  mixed.data.items = [undefined, null, 'price_from', 'spec_uncertain'].map((price_spec_hint, i) =>
    makeHintProduct(list.data.items[i % 2], 40 + i, { price_spec_hint }))
  const streamed = reduceBytes(buildHintStream([mixed]))
  known(streamed.cards[0], mixed, 'stream')
  known(history([mixed])[0], mixed, 'history')
  const duplicate = reduceBytes(buildHintStream([mixed], { duplicate: true }))
  assert.equal(duplicate.duplicate, true)
  assert.equal(duplicate.mergeIntoMessage, false)
  assert.deepEqual(duplicate.cards, [])
})

test('price_spec_hint_rejects_quote_data_cta_and_tlj_even_for_null', () => {
  for (const value of [null, 'price_from']) {
    for (const where of ['data', 'cta', 'tlj']) {
      const q = clone(quote)
      const p = q.data.product
      p.benefit_tags = ['taolijin']
      p.tlj = { amount_fen: 300, remain: 2, kind: 'ours' }
      assert.equal(parse(q).kind, 'known')
      const container = where === 'data' ? q.data : p[where]
      container.price_spec_hint = value
      assert.equal(parse(q).kind, 'fallback', where)
      assert.equal(history([q])[0].kind, 'fallback', where)
    }
  }
})
