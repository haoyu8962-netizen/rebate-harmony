#!/usr/bin/env node
// FU-HM-DEVICE-FLAKE：FlakeKit.ets（设备用例共用的有界等待 / 截屏校验重拍 / 现场诊断）的纯逻辑自测。
// 用 SDK typescript 把 entry/src/ohosTest/ets/test/FlakeKit.ets 转写后在 node 里执行；UiTest Driver、ImageKit 用替身（只证明逻辑，
// 不冒充设备截屏）。另核：用到 captureChecked 的设施不再自己调 screenCapture、重拍只吸收「截图不是真截图」不吸收颜色。
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const assert = require('assert/strict');
const root = path.resolve(__dirname, '../../..');
const ts = require(process.env.COULI_HM_TYPESCRIPT ||
  '/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript');
const testDir = path.join(root, 'entry/src/ohosTest/ets/test');

// 替身：截图文件名 → 预设像素。
const images = new Map();
let decodeFails = 0;
const decodedFrom = new WeakMap(); // 解码出的像素缓冲 → 来源文件（核「交的是哪一张」）
const imageKit = {
  image: {
    PixelMapFormat: { RGBA_8888: 3 },
    createImageSource: p => ({
      createPixelMap: async () => {
        if (decodeFails > 0) { decodeFails--; throw new Error('decode failed'); }
        const img = images.get(p);
        assert.ok(img, 'decode of unknown file ' + p);
        return { getImageInfo: async () => ({ size: { width: img.w, height: img.h } }),
          readPixelsToBuffer: async buf => { new Uint8Array(buf).set(img.bytes); decodedFrom.set(buf, p); }, release: async () => {} };
      },
      release: async () => {}
    })
  }
};
function load(file) {
  const result = ts.transpileModule(fs.readFileSync(file, 'utf8'), { fileName: file.replace(/\.ets$/, '.ts'),
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 } });
  const module = { exports: {} };
  const req = name => {
    if (name === '@kit.ImageKit') return imageKit;
    if (name === '@kit.TestKit') return { abilityDelegatorRegistry: { getAbilityDelegator: () => ({ getAppContext: () => ({ cacheDir: '/c' }) }) } };
    throw new Error('FlakeKit must not import ' + name);
  };
  new vm.Script('(function(require,module,exports){' + result.outputText + '\n})', { filename: file }).runInThisContext()(req, module, module.exports);
  return module.exports;
}
const kit = load(path.join(testDir, 'FlakeKit.ets'));

function img(w, h, rgba) {
  const bytes = new Uint8Array(w * h * 4);
  for (let i = 0; i < w * h; i++) bytes.set(rgba, i * 4);
  return { w, h, bytes };
}

(async () => {
  const rect = { left: 10, top: 10, right: 19, bottom: 19 };
  // shotProblem：真截图（不透明）通过；全零（RGBA 全 0）、部分透明、尺寸不符、空图都判不合格。
  const ok = new kit.Shot(9, 9, img(9, 9, [255, 255, 255, 255]).bytes);
  assert.equal(kit.shotProblem(ok, rect), '');
  assert.equal(kit.shotProblem(new kit.Shot(9, 9, img(9, 9, [0, 0, 0, 255]).bytes), rect), '', '真黑色（不透明）是合法截图，由颜色断言判');
  assert.match(kit.shotProblem(new kit.Shot(9, 9, img(9, 9, [0, 0, 0, 0]).bytes), rect), /^alpha<255 81\/81/);
  const half = img(9, 9, [255, 255, 255, 255]); half.bytes.fill(0, 40 * 4);
  assert.match(kit.shotProblem(new kit.Shot(9, 9, half.bytes), rect), /^alpha<255 41\/81/);
  assert.match(kit.shotProblem(new kit.Shot(4, 9, img(4, 9, [255, 255, 255, 255]).bytes), rect), /^size /);
  assert.match(kit.shotProblem(new kit.Shot(0, 0, new Uint8Array(0)), rect), /^empty/);
  console.log('REFERENCE_ONLY shotProblem: opaque (incl. true black) accepted; all-zero / partial-transparent / wrong size / empty rejected');

  // captureChecked：首张合格直接返回、不重拍；不合格重拍（新文件名）；3 次都不合格抛 FLAKE_CAPTURE_INVALID。
  const calls = [];
  const plan = [];
  const driver = {
    screenCapture: async (p, r) => { calls.push(p); const next = plan.shift(); if (next === false) return false; images.set(p, next); return true; },
    waitForIdle: async () => true, delayMs: async () => {}
  };
  plan.push(img(9, 9, [10, 20, 30, 255]));
  let s = await kit.captureChecked(driver, rect, 't');
  assert.equal(calls.length, 1);
  assert.deepEqual([...s.bytes.slice(0, 4)], [10, 20, 30, 255]);
  calls.length = 0;
  plan.push(img(9, 9, [0, 0, 0, 0]), false, img(9, 9, [200, 200, 200, 255]));
  s = await kit.captureChecked(driver, rect, 't');
  assert.equal(calls.length, 3);
  assert.equal(new Set(calls).size, 3, '每次重拍换文件名');
  assert.equal(s.bytes[0], 200);
  assert.match(kit.CAPTURE_RETAKES[kit.CAPTURE_RETAKES.length - 1], /ok@3 after alpha<255 81\/81; screenCapture=false/);
  calls.length = 0;
  plan.push(img(9, 9, [0, 0, 0, 0]), img(9, 9, [0, 0, 0, 0]), img(9, 9, [0, 0, 0, 0]), img(9, 9, [255, 255, 255, 255]));
  await assert.rejects(kit.captureChecked(driver, rect, 't'), /FLAKE_CAPTURE_INVALID t \[10,10,19,19\] alpha<255/);
  assert.equal(calls.length, 3, '有上限：最多 3 次');
  plan.length = 0;
  calls.length = 0;
  decodeFails = 1;
  plan.push(img(9, 9, [1, 2, 3, 255]), img(9, 9, [4, 5, 6, 255]));
  s = await kit.captureChecked(driver, rect, 't');
  assert.equal(s.bytes[0], 4);
  plan.length = 0;
  // 颜色不对（不透明、尺寸对）不重拍：判定留给调用方断言。
  calls.length = 0;
  plan.push(img(9, 9, [255, 0, 0, 255]), img(9, 9, [255, 255, 255, 255]));
  s = await kit.captureChecked(driver, rect, 't');
  assert.equal(calls.length, 1);
  assert.equal(s.bytes[1], 0);
  plan.length = 0;
  console.log('REFERENCE_ONLY captureChecked: valid first shot no retake; invalid/false/decode-error retaken with fresh file; bounded 3; wrong colour NOT retaken');

  // FU-HM-CAPTURE-REGION-BLACK（D10-1021，me12wc_16 胶囊底色 got 0/0/0）：整图合格但取色框（= 截的 rect）整块不透明纯黑 → 同 3 次内重拍；
  // 框里颜色不对（非全黑，含近黑 / 局部黑）不重拍；用尽仍黑把最后一张全黑图交给原断言（不抛、不吞）；整图无效照旧。
  assert.equal(kit.regionBlack(new kit.Shot(9, 9, img(9, 9, [0, 0, 0, 255]).bytes)), true);
  assert.equal(kit.regionBlack(new kit.Shot(9, 9, img(9, 9, [0, 0, 0, 0]).bytes)), false, '全 alpha 0 归 shotProblem 判整图无效');
  const oneLit = img(9, 9, [0, 0, 0, 255]); oneLit.bytes[40 * 4 + 2] = 1;
  assert.equal(kit.regionBlack(new kit.Shot(9, 9, oneLit.bytes)), false, '框里有一个像素不是纯黑就不算');
  assert.equal(kit.regionBlack(new kit.Shot(0, 0, new Uint8Array(0))), false);
  const hilog = [];
  const info = console.info;
  console.info = line => { hilog.push(String(line)); };
  try {
    const BLACK = [0, 0, 0, 255];
    const CHIP = [234, 244, 238, 255]; // status.success.background 浅
    // 框内全黑 → 重拍、第 2 次正常 → 用第 2 次。
    calls.length = 0; hilog.length = 0;
    plan.push(img(9, 9, BLACK), img(9, 9, CHIP), img(9, 9, [255, 255, 255, 255]));
    s = await kit.captureChecked(driver, rect, 'rb');
    assert.equal(calls.length, 2, '全黑重拍一次、第 2 张合格即停');
    assert.equal(new Set(calls).size, 2, '重拍换文件名');
    assert.deepEqual([...s.bytes.slice(0, 4)], CHIP, '用第 2 张');
    assert.deepEqual(hilog, ['FLKRIG capture retake rb #1 region-black 9x9'], 'hilog 现有 capture retake 轨迹、区分 region-black');
    assert.match(kit.CAPTURE_RETAKES[kit.CAPTURE_RETAKES.length - 1], /^rb ok@2 after region-black 9x9$/);
    plan.length = 0;
    // 框内全黑 3 次 → 有上限 3 次，最后一张全黑图交给原断言（不抛 FLAKE_CAPTURE_INVALID；断言照判 got 0/0/0 照红）。
    calls.length = 0; hilog.length = 0;
    const last = img(9, 9, BLACK);
    plan.push(img(9, 9, BLACK), img(9, 9, BLACK), last, img(9, 9, CHIP));
    s = await kit.captureChecked(driver, rect, 'rb');
    assert.equal(calls.length, 3, '全黑也有上限：最多 3 次');
    assert.equal(images.get(calls[2]), last);
    assert.equal(decodedFrom.get(s.bytes.buffer), calls[2], '交的是最后一张');
    assert.deepEqual([...s.bytes.slice(0, 4)], BLACK);
    assert.equal(hilog.filter(l => /^FLKRIG capture retake rb #[123] region-black 9x9$/.test(l)).length, 3);
    assert.match(kit.CAPTURE_RETAKES[kit.CAPTURE_RETAKES.length - 1], /^rb region-black handed@3 after region-black 9x9; region-black 9x9; region-black 9x9$/);
    plan.length = 0;
    // 混合：整图无效与全黑共用同一计数；用尽时有过全黑合格图 → 交最近那张；没有 → 照旧抛（下面「整图无效不回退」）。
    calls.length = 0;
    const mid = img(9, 9, BLACK);
    plan.push(img(9, 9, [0, 0, 0, 0]), mid, false, img(9, 9, CHIP));
    s = await kit.captureChecked(driver, rect, 'rb');
    assert.equal(calls.length, 3, '整图无效 + 全黑共 3 次');
    assert.equal(images.get(calls[1]), mid);
    assert.equal(decodedFrom.get(s.bytes.buffer), calls[1], '交最近一张全黑的合格图');
    plan.length = 0;
    calls.length = 0;
    plan.push(img(9, 9, [0, 0, 0, 0]), img(9, 9, BLACK), img(9, 9, CHIP));
    s = await kit.captureChecked(driver, rect, 'rb');
    assert.equal(calls.length, 3);
    assert.deepEqual([...s.bytes.slice(0, 4)], CHIP, '整图无效 → 全黑 → 正常：用第 3 张');
    plan.length = 0;
    // 框内是错色（非黑）→ 不重拍：错色、近黑 (1,1,1)、局部黑（一半纯黑一半错色）都交给断言。
    for (const wrong of [img(9, 9, [255, 0, 0, 255]), img(9, 9, [1, 1, 1, 255]), img(9, 9, [0, 0, 1, 255]), (() => {
      const half = img(9, 9, [200, 0, 0, 255]); half.bytes.fill(0, 0, 40 * 4); for (let i = 0; i < 40; i++) half.bytes[i * 4 + 3] = 255; return half;
    })()]) {
      calls.length = 0; hilog.length = 0;
      plan.push(wrong, img(9, 9, CHIP));
      s = await kit.captureChecked(driver, rect, 'rb');
      assert.equal(calls.length, 1, '框里颜色不对（非全黑）不重拍');
      assert.deepEqual([...s.bytes], [...wrong.bytes]);
      assert.deepEqual(hilog, []);
      plan.length = 0;
    }
    // 框外黑、框内正常 → 不重拍：替身屏幕整屏纯黑、只有请求的框里是胶囊底色，screenCapture 按 rect 裁。
    const W = 40, H = 40;
    const screen = img(W, H, BLACK);
    for (let y = rect.top; y < rect.bottom; y++) for (let x = rect.left; x < rect.right; x++) screen.bytes.set(CHIP, (y * W + x) * 4);
    const crops = [];
    const screenDriver = {
      screenCapture: async (p, r) => {
        crops.push(r);
        const w = r.right - r.left, h = r.bottom - r.top, out = new Uint8Array(w * h * 4);
        for (let y = 0; y < h; y++) out.set(screen.bytes.subarray(((r.top + y) * W + r.left) * 4, ((r.top + y) * W + r.right) * 4), y * w * 4);
        images.set(p, { w, h, bytes: out });
        return true;
      },
      waitForIdle: async () => true, delayMs: async () => {}
    };
    hilog.length = 0;
    s = await kit.captureChecked(screenDriver, rect, 'rb');
    assert.equal(crops.length, 1, '框外黑、框内正常不重拍');
    assert.deepEqual(hilog, []);
    assert.equal(s.width, 9);
    assert.deepEqual([...s.bytes.slice(0, 4)], CHIP);
    // 同一张屏、框挪到全黑处 → 框内全黑 → 有界 3 次后交给断言。
    crops.length = 0;
    s = await kit.captureChecked(screenDriver, { left: 25, top: 25, right: 34, bottom: 34 }, 'rb');
    assert.equal(crops.length, 3);
    assert.deepEqual([...s.bytes.slice(0, 4)], BLACK);
    // 整图无效不回退：全零 ×3 仍抛 FLAKE_CAPTURE_INVALID（不因新判据改交断言）；返回 false ×3 亦然。
    calls.length = 0;
    plan.push(img(9, 9, [0, 0, 0, 0]), img(9, 9, [0, 0, 0, 0]), img(9, 9, [0, 0, 0, 0]));
    await assert.rejects(kit.captureChecked(driver, rect, 'rb'), /FLAKE_CAPTURE_INVALID rb \[10,10,19,19\] alpha<255 81\/81; alpha<255/);
    assert.equal(calls.length, 3);
    plan.length = 0;
    calls.length = 0;
    plan.push(false, false, false);
    await assert.rejects(kit.captureChecked(driver, rect, 'rb'), /FLAKE_CAPTURE_INVALID rb .*screenCapture=false; screenCapture=false; screenCapture=false$/);
    plan.length = 0;
  } finally {
    console.info = info;
  }
  console.log('REFERENCE_ONLY region-black: all-black box retaken within same 3 (2nd ok used; 3x black handed to assertion, not thrown); wrong / near-black / partial-black colour NOT retaken; black outside box NOT retaken; whole-shot invalid still throws');

  // waitUntil：有上限；条件抛的异常照抛。
  let n = 0;
  const clock = { delayMs: async () => {} };
  assert.equal(await kit.waitUntil(clock, async () => ++n >= 3, 5000, 1), true);
  assert.equal(n, 3);
  const t0 = Date.now();
  assert.equal(await kit.waitUntil({ delayMs: ms => new Promise(r => setTimeout(r, ms)) }, async () => false, 60, 10), false);
  assert.ok(Date.now() - t0 < 1000);
  await assert.rejects(kit.waitUntil(clock, async () => { throw new Error('ASSERT_INSIDE'); }, 1000, 1), /ASSERT_INSIDE/);
  assert.equal(kit.isNoCandidates(new Error('Widget ... dose not exist on current UI! ...(NoCandidates)')), true);
  assert.equal(kit.isNoCandidates(new Error('DS02_UI_TASK_STOPPED')), false);
  assert.equal(kit.isNoCandidates(new Error('expect true, actualValue is false')), false);
  console.log('REFERENCE_ONLY waitUntil bounded, rethrows; isNoCandidates only matches UiTest NoCandidates');

  // waitGone（FU-HM-GONE-CHECK-POLL，D10-4060，只加）：虚拟时钟；替身只有查询与延时，碰别的 driver 方法即 TypeError。
  const realNow = Date.now;
  const every100 = last => Array.from({ length: last / 100 + 1 }, (_v, i) => i * 100);
  let vnow = 0;
  let asked = [];
  const gone = answer => {
    vnow = 0;
    asked = [];
    return kit.waitGone({ findComponent: async () => { asked.push(vnow); return answer(vnow); }, delayMs: async ms => { vnow += ms; } }, {});
  };
  Date.now = () => vnow;
  try {
    // ① 到上限仍在（上限一过才消失）→ 假；每 100 ms 一次，末次恰在 3000 ms。
    assert.equal(await gone(t => t <= 3000 ? {} : null), false, 'waitGone ① 到上限仍在应返回假');
    assert.deepEqual(asked, every100(3000), 'waitGone ① 每 100 ms 查一次、上限 3000 ms');
    // ② 先在后不在 → 真，查到即停（null / undefined 都算不在；恰在上限那次不在也算）。
    for (const none of [null, undefined]) {
      for (const at of [0, 500, 3000]) {
        assert.equal(await gone(t => t < at ? {} : none), true, 'waitGone ② ' + at + ' ms 消失应返回真');
        assert.deepEqual(asked, every100(at), 'waitGone ② 查到不在即停');
      }
    }
    // ③ 恒在 → 假，到上限即止。
    assert.equal(await gone(() => ({})), false, 'waitGone ③ 恒在应返回假');
    assert.equal(vnow, 3000, 'waitGone ③ 到上限即止');
    // ④ 查询抛错（含 NoCandidates）照抛，不当作「不在」，也不再查。
    for (const message of ['FIND_TRANSPORT_ERROR', 'dose not exist on current UI! (NoCandidates)']) {
      await assert.rejects(gone(t => { if (t === 200) throw new Error(message); return {}; }), e => e.message === message);
      assert.deepEqual(asked, every100(200), 'waitGone ④ 抛错后不再查');
    }
  } finally {
    Date.now = realNow;
  }
  console.log('REFERENCE_ONLY waitGone: still there at limit / always there -> false; gone later -> true; 100 ms step, 3000 ms limit; query errors rethrown');

  // FU-HM-GONE-CHECK-POLL（D10-4061，只加）：checkpoint 每次查询前调；它抛错照抛、那次不查（停掉的用例不再碰界面）。
  const order = [];
  let askedTimes = 0;
  const twoQueries = { findComponent: async () => { order.push('find'); return ++askedTimes < 2 ? {} : null; }, delayMs: async () => {} };
  assert.equal(await kit.waitGone(twoQueries, {}, () => { order.push('checkpoint'); }), true);
  assert.deepEqual(order, ['checkpoint', 'find', 'checkpoint', 'find'], 'waitGone 每次查询前须调 checkpoint');
  let finds = 0;
  await assert.rejects(kit.waitGone({ findComponent: async () => { finds++; return {}; }, delayMs: async () => {} }, {},
    () => { if (finds === 1) throw new Error('STOPPED'); }), /^Error: STOPPED$/);
  assert.equal(finds, 1, 'checkpoint 抛错后不再查询');

  // 五处接线（D10-4061，只加）：按语法树判，不看行号与排版；允许把等待结果先存成 const、允许拆成几条同码 check。
  const parse = f => ts.createSourceFile(f.replace(/\.ets$/, '.ts'), fs.readFileSync(path.join(testDir, f), 'utf8'), ts.ScriptTarget.ES2020, true);
  // Skeleton 换行时计时节点可能在定位后失效。直接跑设备用例的两种读取，区分轮询与最终定稿。
  {
    const source = parse('Ds02L2Ui.test.ets');
    const names = ['SkRun', 'skParse', 'skEventsMaybe', 'skEvents'];
    const readers = source.statements.filter(n => names.includes(n.name?.text)).map(n => n.getText()).join('\n');
    let row;
    const reads = vm.runInNewContext(ts.transpile(readers, { target: ts.ScriptTarget.ES2020 }) +
      '\n({ poll: skEventsMaybe, final: skEvents })', {
      driver: { findComponent: async () => row }, ON: { id: id => id }, SK_EVENTS: 'catalog-events/Skeleton/host/gated',
      check: assert.ok, isNoCandidates: kit.isNoCandidates
    });
    row = { getText: async () => { throw new Error('NoCandidates'); } };
    await assert.rejects(reads.final(), /NoCandidates/);
    assert.equal(await reads.poll(), null);
    row = { getText: async () => 'mid|301|604|605' };
    assert.equal((await reads.poll()).back, 605);
    assert.equal((await reads.final()).name, 'mid');
    row = { getText: async () => { throw new Error('TEXT_TRANSPORT_ERROR'); } };
    await assert.rejects(reads.poll(), /TEXT_TRANSPORT_ERROR/);
    row = undefined;
    assert.equal(await reads.poll(), null);
    await assert.rejects(reads.final(), /L2SKEL_NODE_MISSING/);
    console.log('REFERENCE_ONLY skeleton: stale poll rereads, missing final and transport errors stay red');
  }
  const all = (node, want) => {
    const out = [];
    const visit = n => { if (want(n)) out.push(n); ts.forEachChild(n, visit); };
    visit(node);
    return out;
  };
  const bare = n => { while (n && ts.isParenthesizedExpression(n)) n = n.expression; return n; };
  const callName = n => ts.isIdentifier(n.expression) ? n.expression.text : ts.isPropertyAccessExpression(n.expression) ? n.expression.name.text : '';
  const callsOf = (node, name) => all(node, n => ts.isCallExpression(n) && (name === undefined || callName(n) === name));
  const literals = node => all(node, n => ts.isStringLiteralLike(n)).map(n => n.text);
  const flatText = n => n.getText().replace(/\s+/g, '');
  const ancestors = n => { const out = []; for (let p = n.parent; p; p = p.parent) out.push(p); return out; };
  // 先存成 const 的值按初值判（同一函数里的声明）。
  const valueOf = n => {
    n = bare(n);
    if (!ts.isIdentifier(n)) return n;
    const fn = ancestors(n).find(p => ts.isFunctionLike(p)) ?? n.getSourceFile();
    const decl = all(fn, d => ts.isVariableDeclaration(d) && d.name.getText() === n.text && d.initializer !== undefined &&
      (ts.getCombinedNodeFlags(d) & ts.NodeFlags.Const) !== 0);
    return decl.length === 1 ? bare(decl[0].initializer) : n;
  };
  const awaited = (n, name) => {
    n = valueOf(n);
    if (!n || !ts.isAwaitExpression(n)) return null;
    const c = bare(n.expression);
    return ts.isCallExpression(c) && callName(c) === name ? c : null;
  };
  const operands = n => {
    n = valueOf(n);
    return ts.isBinaryExpression(n) && n.operatorToken.kind === ts.SyntaxKind.AmpersandAmpersandToken ? [...operands(n.left), ...operands(n.right)] : [n];
  };
  // 一个合取项 → 'waitGone:ON.id(X)' / 'maybe:ON.id(X):===:毫秒' / 'maybe:ON.id(X):!==:毫秒' / ''（别的）。
  const describeOperand = n => {
    const gone = awaited(n, 'waitGone');
    if (gone) return { kind: 'gone', on: flatText(valueOf(gone.arguments[1])), driver: flatText(gone.arguments[0]) };
    if (!ts.isBinaryExpression(n)) return { kind: '' };
    const sides = [bare(n.left), bare(n.right)];
    const at = sides.findIndex(s => s.kind === ts.SyntaxKind.NullKeyword);
    const found = at < 0 ? null : awaited(sides[1 - at], 'maybe');
    const op = n.operatorToken.kind;
    if (!found || ![ts.SyntaxKind.EqualsEqualsEqualsToken, ts.SyntaxKind.ExclamationEqualsEqualsToken].includes(op)) return { kind: '' };
    return { kind: op === ts.SyntaxKind.EqualsEqualsEqualsToken ? 'absent' : 'present', on: flatText(valueOf(found.arguments[0])),
      ms: found.arguments.length > 1 ? Number(valueOf(found.arguments[1]).getText()) : 0 };
  };
  const me12wc = parse('Me12wcUi.test.ets');
  for (const [code, id, ms] of [['ME12WC_FROZEN_BACK', 'ID_RISK_SCROLL', 1500], ['ME12WC_PUSHED_TWICE', 'ID_APPEAL_SCROLL', 500],
    ['ME12WC_REDLINE1_STACK', 'ID_APPEAL_SCROLL', 800], ['ME12WC_APPEAL_NOT_LEFT', 'ID_APPEAL_SCROLL', 600]]) {
    const checks = callsOf(me12wc, 'check').filter(c => c.arguments.length > 1 && literals(c.arguments[1]).some(t => t.split(' ')[0] === code));
    assert.ok(checks.length > 0, code + ' 断言不见了');
    const terms = checks.flatMap(c => operands(c.arguments[0])).map(describeOperand);
    const on = 'ON.id(' + id + ')';
    const goneAt = terms.findIndex(t => t.kind === 'gone' && t.on === on && t.driver === 'hm07vDriver');
    assert.ok(goneAt >= 0, code + ' 须先 await waitGone(hm07vDriver, ' + on + ')（与其它条件同为「且」）');
    const keptAt = terms.findIndex((t, i) => i > goneAt && t.kind === 'absent' && t.on === on && t.ms >= ms);
    assert.ok(keptAt >= 0, code + ' 等消失之后须保留 maybe(' + on + ', ' + ms + ') === null（「空一下又回来」靠它）');
    if (code === 'ME12WC_PUSHED_TWICE') {
      const back = terms.map((t, i) => t.kind === 'present' && t.on === 'ON.id(backTo)' && t.ms >= 2500 ? i : -1).filter(i => i >= 0);
      assert.ok(back.some(i => i < goneAt) && back.some(i => i > keptAt), code + ' 等消失前、末尾都须查到原页 backTo');
    }
  }
  const r1 = parse('Ds02R1Ui.test.ets');
  const r1Functions = new Map(all(r1, n => ts.isFunctionDeclaration(n) && n.name !== undefined).map(n => [n.name.text, n]));
  const reach = (node, seen = new Set()) => { // 本文件里顺着调用能走到的函数体
    for (const c of callsOf(node)) {
      const fn = ts.isIdentifier(c.expression) ? r1Functions.get(c.expression.text) : undefined;
      if (fn && !seen.has(fn)) { seen.add(fn); reach(fn, seen); }
    }
    return seen;
  };
  const reached = name => { const fn = r1Functions.get(name); assert.ok(fn, 'Ds02R1Ui 缺函数 ' + name); return [fn, ...reach(fn)]; };
  const names = nodes => nodes.flatMap(n => callsOf(n)).map(callName);
  const acts = ['click', 'doubleClick', 'longClick', 'triggerKey', 'triggerCombineKeys', 'inputText', 'clearText', 'pressBack', 'swipe'];
  const none = (list, banned, why) => assert.deepEqual(list.filter(x => banned.includes(x)), [], why);
  const soon = reached('inputsGoneSoon');
  none(names(soon), acts, 'inputsGoneSoon 只查询，不重复点按 / 键入');
  const waits = callsOf(soon[0], 'waitGone');
  assert.ok(waits.length > 0 && ['TextInput', 'TextArea', 'r1-input'].every(t => literals(soon[0]).includes(t)), 'inputsGoneSoon 须等两种输入框都消失');
  assert.equal(all(soon[0], n => ts.isIfStatement(n) || ts.isConditionalExpression(n)).length, 0, 'inputsGoneSoon 不许有条件地跳过');
  const asserted = callsOf(soon[0]).filter(c => (callName(c) === 'assertTrue' || callName(c) === 'assertEqual' && c.arguments[0]?.kind === ts.SyntaxKind.TrueKeyword) &&
    ts.isPropertyAccessExpression(c.expression) && ts.isCallExpression(c.expression.expression) && callName(c.expression.expression) === 'expect')
    .map(c => awaited(c.expression.expression.arguments[0], 'waitGone'));
  for (const w of waits) {
    assert.ok(asserted.includes(w), 'inputsGoneSoon 每个 waitGone 的结果都须被 expect(await …).assertTrue() 断言');
    assert.ok(flatText(w.arguments[0]) === 'driver' && w.arguments[2] !== undefined && /\buiCheckpoint\b/.test(w.arguments[2].getText()),
      'inputsGoneSoon 的 waitGone 须传 uiCheckpoint');
  }
  // 其余核不存在仍是立刻查：readonlyUnchanged 顺着调用走到的函数里没有轮询 / 延时，两种输入框都查。
  const still = reached('readonlyUnchanged');
  none(names(still), ['waitGone', 'waitUntil', 'delayMs', 'inputsGoneSoon', ...acts], 'readonlyUnchanged 须立刻查、只查询（轮询会放宽「一直不出现」）');
  assert.ok(['TextInput', 'TextArea', 'r1-input'].every(t => literals(still[0]).includes(t)) && names(still).includes('findComponent') &&
    names(still).includes('assertTrue'), 'readonlyUnchanged 须断言两种输入框都不在');
  const readonlyCase = callsOf(r1, 'it').filter(c => literals(c.arguments[0])[0] === 'r1_readonly_blocks_focused_keyboard_paste_and_clear');
  assert.equal(readonlyCase.length, 1);
  const body = readonlyCase[0].arguments[2];
  const toggles = all(body, n => ts.isStringLiteralLike(n) && n.text === 'r1-readonly');
  const soonCalls = callsOf(body, 'inputsGoneSoon');
  const stillCalls = callsOf(body, 'readonlyUnchanged');
  assert.equal(toggles.length, 1, '「设为只读」只点一次，不重复点按');
  assert.equal(soonCalls.length, 1, '只有点「设为只读」之后那一次先等消失');
  assert.equal(callsOf(r1, 'inputsGoneSoon').length, 1);
  assert.equal(stillCalls.length, 6, 'readonlyUnchanged 仍是 6 次');
  assert.equal(callsOf(body, 'waitGone').length + callsOf(body, 'waitUntil').length, 0, '用例体里不另外轮询');
  assert.ok([...soonCalls, ...stillCalls].every(c => ts.isAwaitExpression(c.parent)), '两个核对都须 await');
  const pos = n => n.getStart();
  const firstKey = callsOf(body).filter(c => ['triggerKey', 'triggerCombineKeys', 'inputText', 'clearText'].includes(callName(c))).map(pos);
  assert.ok(pos(toggles[0]) < pos(soonCalls[0]) && pos(soonCalls[0]) < Math.min(...stillCalls.map(pos)) && Math.min(...stillCalls.map(pos)) < Math.min(...firstKey),
    '次序：点「设为只读」→ 等消失 → 立刻核 → 才键入');
  const loops = n => ancestors(n).filter(p => ts.isIterationStatement(p, false)).length;
  assert.ok([soonCalls[0], ...stillCalls].every(c => loops(c) === loops(toggles[0])), '点按不许放进另外的循环');

  // check-r1-ui-facilities 的替身有 delayMs，且真过时间（按 Date.now 量，虚拟时钟推进也算）：否则反例红在缺方法或忙等。
  let stand;
  const probed = new Error('PROBED');
  const probe = { find: () => ({ fn: async () => {
    assert.equal(typeof stand?.delayMs, 'function', 'check-r1-ui-facilities 的替身须有 delayMs');
    const from = Date.now();
    await stand.delayMs(60);
    assert.ok(Date.now() - from >= 50, 'check-r1-ui-facilities 的替身 delayMs 须真等');
    throw probed;
  } }) };
  await assert.rejects(require('../ds02/check-r1-ui-facilities.cjs').verify({ cases: probe, driver: d => { stand = d; }, delegator: () => {} }), e => {
    if (e !== probed) throw e;
    return true;
  });
  console.log('REFERENCE_ONLY waitGone wiring: 4 Me12wc sites keep wait + original check (PUSHED_TWICE rechecks backTo); r1 waits once, asserted, with checkpoint; R1 stand-in really delays');

  // 接线：Hm07vHomeRig.capture 经 captureChecked；FlakeKit 不 import 产品。
  const rig = fs.readFileSync(path.join(testDir, 'Hm07vHomeRig.ets'), 'utf8');
  const cap = rig.split('export async function capture(', 2)[1].split('\n}\n', 1)[0];
  assert.ok(cap.includes('captureChecked(driver, r,') && !cap.includes('screenCapture'), 'Hm07vHomeRig.capture 必须经 captureChecked');
  const kitSrc = fs.readFileSync(path.join(testDir, 'FlakeKit.ets'), 'utf8');
  assert.ok(!/from '(core|designsystem|generated)'/.test(kitSrc));
  // 诊断设施不得有让用例崩的可能：不挂 UiTest 原生回调（dev3 me12v_03 App died 后去掉）。
  // 评审 r1 S2-2：递归扫全仓所有 src/ohosTest 下的 .ets（含 pages / testability / testrunner、common/* 的 ohosTest），宽匹配。
  const banned = /\bUIEventObserver\b|createUIEventObserver\s*\(/;
  const ohosTestFiles = [];
  const walk = (dir, inTest) => {
    for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
      if (['node_modules', 'oh_modules', 'build', '.git', '.hvigor'].includes(e.name)) continue;
      const full = path.join(dir, e.name);
      if (e.isDirectory()) walk(full, inTest || (e.name === 'ohosTest' && path.basename(dir) === 'src'));
      else if (inTest && e.name.endsWith('.ets')) ohosTestFiles.push(full);
    }
  };
  walk(root, false);
  assert.ok(ohosTestFiles.some(f => f.endsWith('/testrunner/OpenHarmonyTestRunner.ets')) && ohosTestFiles.length > 40, '扫描范围须覆盖全部 ohosTest');
  for (const f of ohosTestFiles) {
    const code = fs.readFileSync(f, 'utf8').split('\n').filter(l => !/^\s*(\/\/|\*|\/\*)/.test(l)).join('\n');
    assert.ok(!banned.test(code), path.relative(root, f) + ' 不得用 UIEventObserver');
  }
  assert.ok(banned.test('const o: UIEventObserver = d.createUIEventObserver ();'), '匹配式自测');
  for (const f of ['Ds02Ui.test.ets', 'Ds02R1Ui.test.ets', 'Fx05aUi.test.ets']) {
    const src = fs.readFileSync(path.join(testDir, f), 'utf8');
    // 取像素的截屏都经 captureChecked；只存证据图（不取像素）的整屏截屏除外。
    const raw = src.split('\n').filter(l => l.includes('driver.screenCapture(') && !l.includes('screenCapture(evidence)'));
    assert.deepEqual(raw, [], f + ' 仍有直接取像素的 screenCapture');
  }
  // FU-HM-CAPTURE-REGION-BLACK：全仓 ohosTest 里调 screenCapture 的只有 FlakeKit.captureChecked 与 Ds02Ui 的整屏证据图（不取像素）——
  // 取色路径（meanRgb / colorIn / edgeRun / topLine / copyInk / inkLeft / patchShare / Fx05a / Ds02 / Ds02R1）都吃得到取色框全黑判据。
  const rawCaptures = [];
  for (const f of ohosTestFiles) {
    fs.readFileSync(f, 'utf8').split('\n').forEach((l, i) => {
      if (/screenCapture\s*\(/.test(l) && !/^\s*(\/\/|\*|\/\*)/.test(l)) rawCaptures.push(path.relative(root, f) + ':' + l.trim());
    });
  }
  assert.deepEqual(rawCaptures.sort(), ['entry/src/ohosTest/ets/test/Ds02Ui.test.ets:expect(await driver.screenCapture(evidence)).assertTrue();',
    'entry/src/ohosTest/ets/test/FlakeKit.ets:if (await driver.screenCapture(path, rect)) {'], '取像素的截屏只经 captureChecked');
  console.log('REFERENCE_ONLY wiring: pixel captures in Hm07vHomeRig / Ds02Ui / Ds02R1Ui / Fx05aUi go through captureChecked');

  // 接线（静态，只核「只改查找 / 等待、判据原样」）：
  const login = rig.split('export async function loginOnLoginPage(', 2)[1].split('\n}\n', 1)[0];
  assert.ok(login.includes("=== MEMBER_PHONE") && login.includes("settledEnabled(ON.id('login_get_code'), 3000)"), '点【获取验证码】前等输入落框、按钮稳定');
  assert.ok(login.includes('Date.now() + 13000') && login.includes('end = Date.now() + 10000'), '半屏 / 验证码同一轮等待，上限 3+10');
  assert.ok(login.includes("'HM07VA_MISSING 验证码输入 '") && login.includes(".assertEqual('验证码输入')"), '验证码输入框判据原样');
  assert.ok(login.includes("gone(ON.id('login_code'), 10000)") && login.includes("'HM07VA_LOGIN_NOT_FINISHED'"), '登录完成判据原样');
  assert.equal((login.match(/tap\(ON\.id\('login_get_code'\)/g) || []).length, 1, '【获取验证码】只点一次（不靠重试掩盖）');
  const me = fs.readFileSync(path.join(testDir, 'Me12vRig.ets'), 'utf8');
  const once = me.split('export async function opensExactlyOnce(', 2)[1].split('\n}\n', 1)[0];
  assert.equal((once.match(/pressBack\(\)/g) || []).length, 1, '「恰好打开一页」仍只按一次返回');
  assert.ok(once.includes("'ME12V_PUSHED_TWICE ' + what + ' 一次返回没回到「我的」页（打开了不止一页）'") && once.includes('navDepth()'));
  assert.ok(!once.split('pressBack()')[0].includes('navDepth('), '评审 r1 S2-5：按返回前不取组件树（成功路径不插延时）');
  const heal = rig.split('export async function ensureMemberHome(', 2)[1].split('\n}\n', 1)[0];
  assert.ok(heal.indexOf('await scrollTop();') >= 0 && heal.indexOf('await scrollTop();') < heal.indexOf("home_guest_value_login"), '补登录前先回顶部');
  assert.ok(heal.includes("console.info('HM07VA_SELF_HEAL"), '补登录留痕');
  assert.ok(heal.includes("maybe(ON.id('login_close'))") && heal.includes('throw e as Error'), '补登录失败关登录页再照样报红');
  const ds = fs.readFileSync(path.join(testDir, 'Ds02Ui.test.ets'), 'utf8');
  const before = ds.split('beforeAll(async', 2)[1].split('afterAll(', 1)[0];
  assert.ok(before.includes('attempt < 8') && before.includes('poll < 16') && before.includes('tries < 3'), 'beforeAll 有界：8 轮 × 16 次等首页、点入口 3 次');
  assert.ok(before.includes("isNoCandidates(e as Object)") && before.includes("await node('catalog-index')"), 'NoCandidates 计入本轮未找到；终点仍是真实目录');
  // v4（verify5）：容器消失计入本轮未找到；吸收只经 searchMiss（容器消失 / NoCandidates / 仅首页的 exhausted），其余照抛。
  assert.ok(before.includes('searchMiss(e as Object, true)') && before.includes("trail.push(attempt + ':' + miss)"), '首页查找：容器消失计本轮未找到并记 trail');
  assert.equal((before.match(/if \(miss === ''\) \{ throw /g) || []).length, 3, '三处吸收点其余异常照抛');
  const miss = ds.split('function searchMiss(', 2)[1].split('\n}\n', 1)[0];
  assert.ok(miss.includes("'DS02_UI_CONTAINER_GONE'") && miss.includes("return '';"), 'searchMiss 只认三类码');
  // v5（评审 r4 S2-1）：绿跑留痕只打印，在目录点击判定之后、终点之前。
  const log = before.indexOf("trace('DS02_BEFOREALL_TRAIL container_gone=");
  assert.ok(log > before.indexOf("'DS02_CATALOG_NOT_CLICKED '") && log < before.indexOf("await node('catalog-index')"), 'beforeAll 绿跑留痕');
  const sess = fs.readFileSync(path.join(testDir, 'Ds02UiSession.ets'), 'utf8');
  assert.equal((sess.match(/throw new Error\('DS02_UI_CONTAINER_GONE: /g) || []).length, 2, '容器找不到 / 零面积仍抛错（对其它调用方不放宽）');
  const trav = fs.readFileSync(path.join(testDir, 'Ds02Traversal.ets'), 'utf8');
  assert.ok(trav.includes("expect(seen.has(id) ? id : 'MISSING:' + id + how).assertEqual(id)"), 'MISSING 判据原样，只多带轨迹');
  assert.ok(trav.includes('Date.now() + 120000'), '遍历预算不变');
  console.log('REFERENCE_ONLY wiring: login waits only (single tap, same verdicts); one back press; DS beforeAll bounded; traversal verdict unchanged');
  console.log('FLAKE logic: all passed');
})().catch(e => { console.error(e); process.exit(1); });
