/** 分享链接自查，直接加载应用逻辑。模拟系统编解码与分享回调，不联网、不启动分享应用。 */
'use strict'
const fs = require('node:fs')
const path = require('node:path')
const vm = require('node:vm')
const assert = require('node:assert/strict')
const devEco = process.env.DEVECO_HOME || '/Applications/DevEco-Studio.app/Contents'
const ts = require(path.join(devEco, 'sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'))
const root = path.resolve(__dirname, '../..')
const read = file => fs.readFileSync(path.join(root, file + '.ets'), 'utf8')
const app = 'entry/src/main/ets/web/'
function run(file, modules, source = read(file), timers = {}) {
  const exports = {}
  const js = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 }
  }).outputText
  vm.runInNewContext(js, {
    ...timers, exports, Uint8Array, require(key) {
      assert.ok(Object.hasOwn(modules, key), 'Unexpected dependency ' + key)
      return modules[key]
    }
  }, { filename: file + '.ets', timeout: 4000 })
  return exports
}
const { PublicPhotoUrl } = run('common/core/src/main/ets/share/PublicPhotoUrl', {})
const { PublicImage } = run('entry/src/main/ets/network/PublicImages', {
  core: { PublicPhotoUrl }, '@kit.RemoteCommunicationKit': {}, '@kit.ImageKit': {}
})
const valid = 'https://cdn.couliapp.com/thumb.jpg'
const link = { type: 'link', url: 'https://l.couliapp.com/i/AAAAAA', title: 'Card 🐾', desc: 'short' }
const tick = () => new Promise(resolve => setImmediate(resolve))
function gate() {
  const out = {}
  out.promise = new Promise(resolve => { out.resolve = resolve })
  return out
}
function fixture(config = {}) {
  const a = {
    requests: [], close: 0, crops: [], qualities: [], released: [], records: [], sizes: [],
    timers: new Map(), valid: true, fail: [], toasts: [], tapped: false
  }
  let next = 0
  const timers = {
    setTimeout(fn, ms) { a.timers.set(++next, { fn, ms }); return next },
    clearTimeout(id) { a.timers.delete(id) }
  }
  const release = k => async () => { a.released.push(k) }
  const files = {
    PublicImage,
    RcpShareImageFetcher: class {
      async read(url) {
        a.requests.push(url)
        if (config.wait) await config.wait.promise
        if (config.fail === 'network') throw new Error('offline')
        return { body: config.fail === 'empty' ? null : new ArrayBuffer(16) }
      }
      close() { a.close++ }
    }
  }
  const image = {
    createImageSource() {
      return {
        release: release('source'),
        async getImageInfo() { return { size: config.size || { width: 1800, height: 1200 } } },
        async createPixelMap(options) {
          if (config.fail === 'decode') throw new Error('invalid')
          let size = { ...(config.output || options.desiredSize) }
          a.sizes.push({ ...options.desiredSize, editable: options.editable })
          return {
            release: release('map'),
            async getImageInfo() { return { size } },
            async crop(region) {
              a.crops.push([region.x, region.y, region.size.width, region.size.height])
              if (config.fail === 'crop') throw new Error('invalid')
              if (config.fail !== 'ignored') size = region.size
            }
          }
        }
      }
    },
    createImagePacker() {
      return {
        release: release('packer'),
        async packToData(map, options) {
          if (options.format !== 'image/jpeg' || options.needsPackProperties !== false) a.fail.push('unsafe properties')
          const { size } = await map.getImageInfo()
          if (size.width !== size.height || size.width > 192) a.fail.push('not square')
          const i = a.qualities.push(options.quality) - 1
          if (config.encoding) await config.encoding.promise
          if (config.fail === 'encode') throw new Error('failed')
          const data = new Uint8Array(config.lengths?.[i] ?? 5000)
          if (data.byteLength >= 4 && config.fail !== 'invalid') {
            data.set([255, 216], 0)
            data.set([255, 217], data.length - 2)
          }
          return data.buffer
        }
      }
    }
  }
  const kit = {
    SharePreviewMode: { DEFAULT: 0 }, SelectionMode: { SINGLE: 0 },
    SharedData: class { constructor(record) { a.records.push(record) } },
    ShareController: class {
      events = {}
      on(name, fn) { this.events[name] = fn }
      off(name) { delete this.events[name] }
      async show() {
        a.tapped = true
        this.events.shareCompleted()
      }
    }
  }
  const thumb = run(app + 'LinkThumbnail', {
    '@kit.ImageKit': { image }, '../network/PublicImages': files
  }, undefined, timers)
  const source = read(app + 'WebMedia')
  const onlyShare = source.split('/**')[0] + source.slice(source.indexOf('export class WebShare'))
  const { WebShare } = run(app + 'WebMedia', {
    './LinkThumbnail': thumb, '../network/PublicImages': files,
    '@kit.ShareKit': { systemShare: kit },
    '@kit.ArkData': { uniformTypeDescriptor: { UniformDataType: { HYPERLINK: 1 } } },
    'core': {
      BridgeCode: { OK: 0, CANCELLED: 1, NATIVE_ERROR: 2 },
      BridgeResult: { fail: code => ({ code }) },
      BridgeDevice: { flag: (name, value) => ({ code: 0, [name]: value }) },
      BridgeSchema: { objectOf: x => x }
    },
    'designsystem': { CouliToast: { show: (_, s) => a.toasts.push(s) } },
    './WebDraftTexts': { WebDraftTexts: { SYSTEM_SHARE: 'fallback' } },
    '../share/AppShare': {}, '@kit.CoreFileKit': {}, '@kit.ArkTS': {}
  }, onlyShare, timers)
  const session = new WebShare()
  a.cancel = () => session.cancel()
  a.run = (url, channel = 'system') => session.run({}, {}, {
    valid: () => a.valid, params: { content: { ...link, thumb: url }, channel }
  })
  return a
}
function verified(a, out, length) {
  assert.equal(out.code, 0)
  assert.equal(out.shared, true)
  assert.equal(a.records.length, 1)
  const record = a.records[0]
  assert.equal(record.content, link.url)
  assert.equal(record.title, link.title)
  assert.equal(record.description, link.desc)
  assert.equal(record.thumbnail?.byteLength, length)
  assert.equal(record.thumbnailUri, undefined)
  assert.equal(a.timers.size, 0)
  assert.deepEqual(a.fail, [])
}

async function main() {
  const wide = fixture({ lengths: [80000, 32769, 32768] })
  verified(wide, await wide.run(valid), 32768)
  assert.deepEqual(wide.requests, [valid])
  assert.deepEqual(wide.crops, [[48, 0, 192, 192]])
  assert.deepEqual(wide.sizes, [{ width: 288, height: 192, editable: true }])
  assert.deepEqual(wide.qualities, [88, 72, 55])
  assert.deepEqual(wide.released, ['packer', 'map', 'source'])
  const tall = fixture({ size: { width: 65, height: 98 } })
  verified(tall, await tall.run(valid, 'wechat_session'), 5000)
  assert.deepEqual(tall.toasts, ['fallback'])
  assert.deepEqual(tall.crops, [[0, 16, 65, 65]])
  const long = fixture({ size: { width: 16000, height: 2000 } })
  verified(long, await long.run(valid), 5000)
  assert.deepEqual(long.crops, [[336, 0, 96, 96]])
  const square = fixture({ size: { width: 63, height: 63 } })
  verified(square, await square.run(valid), 5000)
  assert.deepEqual(square.crops, [])
  const round = fixture({ output: { width: 220, height: 188 } })
  verified(round, await round.run(valid), 5000)
  assert.deepEqual(round.crops, [[16, 0, 188, 188]])
  console.log('PASS link fields, center crop from decoded size, no upscale, privacy and exact 32 KiB limit')
  for (const url of [undefined, '', 'http://cdn.couliapp.com/a', 'https://10.0.0.1/a',
    'https://local.home/a', 'https://user@cdn.couliapp.com/a', 'file:///data/private', 'https://abc.local/a']) {
    const blocked = fixture()
    verified(blocked, await blocked.run(url))
    assert.deepEqual(blocked.requests, [])
  }
  for (const fail of ['network', 'empty', 'decode', 'crop', 'ignored', 'encode', 'invalid']) {
    const broken = fixture({ fail })
    verified(broken, await broken.run(valid))
    if (['encode', 'invalid'].includes(fail)) assert.deepEqual(broken.released, ['packer', 'map', 'source'])
    if (['crop', 'ignored'].includes(fail)) assert.deepEqual(broken.released, ['map', 'source'])
    if (fail === 'decode') assert.deepEqual(broken.released, ['source'])
  }
  for (const config of [{ size: { width: 20000, height: 10 } }, { size: { width: NaN, height: 99 } },
    { size: { width: 10000, height: 5000 } }, { output: { width: 1024, height: 99 } },
    { lengths: [65536, 65536, 65536, 65536, 65536] }]) {
    const broken = fixture(config)
    verified(broken, await broken.run(valid))
    if (config.lengths) assert.deepEqual(broken.qualities, [88, 72, 55, 36, 20])
  }
  console.log('PASS local and invalid URLs never requested, failed or oversized images preserve the link')
  const wait = gate()
  const slow = fixture({ wait })
  const result = slow.run(valid)
  await tick()
  const timer = [...slow.timers.values()][0]
  assert.equal(timer.ms, 1800)
  timer.fn()
  verified(slow, await result)
  wait.resolve()
  await tick()
  assert.deepEqual(slow.sizes, [])
  assert.equal(slow.records.length, 1)
  for (const kind of ['stale', 'cancel', 'late']) {
    const encoding = gate()
    const during = fixture({ encoding })
    const pending = during.run(valid)
    await tick()
    assert.deepEqual(during.qualities, [88])
    if (kind === 'cancel') during.cancel()
    if (kind === 'stale') during.valid = false
    if (kind === 'late') [...during.timers.values()][0].fn()
    if (kind === 'late') verified(during, await pending)
    if (kind === 'cancel') assert.equal((await pending).code, 1)
    encoding.resolve()
    await tick()
    if (kind !== 'late') {
      assert.equal((await pending).code, 1)
      assert.equal(during.tapped, false)
    } else assert.equal(during.records[0].thumbnail, undefined)
    assert.equal(during.timers.size, 0)
    assert.deepEqual(during.released, ['packer', 'map', 'source'])
  }
  console.log('PASS fetch deadline, navigation, cancellation and late encoder release with no duplicate delivery')
}
const watchdog = setTimeout(() => { throw new Error('share did not settle') }, 12000)
main().catch(e => { console.error(e); process.exitCode = 1 }).finally(() => clearTimeout(watchdog))
