// #9 对话的历史布局和共用组件。用 DevEco 的 ArkTS 解析器读取真实组件，忽略注释。
'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const loader = path.join(process.env.DEVECO_SDK_HOME || '/Applications/DevEco-Studio.app/Contents/sdk',
  'default/openharmony/ets/build-tools/ets-loader');
const ts = require(process.env.COULI_HM_TYPESCRIPT || path.join(loader, 'node_modules/typescript'));
const options = { ets: ts.readConfigFile(path.join(loader, 'tsconfig.json'), ts.sys.readFile).config.compilerOptions.ets,
  etsLoaderPath: loader };
function source(rel) {
  const filename = path.resolve(__dirname, '../../..', rel);
  const file = ts.createSourceFile(filename, fs.readFileSync(filename, 'utf8'), ts.ScriptTarget.Latest, true, ts.ScriptKind.ETS, options);
  assert.equal(file.parseDiagnostics.length, 0, rel);
  return (struct, method) => {
    const cls = file.statements.find(s => ts.isStructDeclaration(s) && s.name.text === struct);
    const body = cls.members.find(n => ts.isMethodDeclaration(n) && n.name.text === method).body;
    // 只取语法树上的词元。即使注释里提到旧网格，也不影响判定。
    const tokens = [];
    function visit(n) {
      const children = n.getChildren(file);
      if (!children.length) tokens.push(n.getText(file));
      else children.forEach(visit);
    }
    visit(body);
    return tokens.join('');
  };
}
const agent = source('features/agent/src/main/ets/AgentCards.ets');
const card = source('common/designsystem/src/main/ets/components/ProductCard.ets');

test('所有商品按原始顺序逐个交给列表卡，旧布局不能选择网格或折叠', () => {
  const list = agent('AgentCardItem', 'build');
  assert.match(list, /ForEach\(this\.view\.products,/);
  assert.doesNotMatch(list, /\.layout|gridColumns\(|calc\(50%/);
  const item = agent('AgentProductItem', 'build');
  assert.match(item, /variant:ProductCardVariant\.AI,/);
  assert.doesNotMatch(item, /ProductCardVariant\.GRID/);
  for (const callback of ['.buy(buy)', '.tap(detail)', '.couponGone', '.refresh']) assert.ok(item.includes(callback), callback);
});

test('条件提示跟在主价旁可换行，规格提示仍保留', () => {
  const item = agent('AgentProductItem', 'build');
  assert.doesNotMatch(item, /MatchBadge\(/);
  const block = card('ProductCard', 'priceBlock');
  assert.match(block, /FlexWrap\.Wrap.*PriceTag\(.*MatchBadge\(/);
  assert.match(block, /[sS]pec/);
});

test('AI 列表不沿用券前副行和单独的金额标签，普通列表继续展示', () => {
  const block = card('ProductCard', 'priceBlock');
  assert.match(block, /if\(this\.variant!==ProductCardVariant\.AI[^)]*\)\{RebateTag\(/);
  assert.match(block, /if\(this\.variant!==ProductCardVariant\.AI\)\{this\.subLines\(\)/);
  assert.match(card('ProductCard', 'buyButton'), /onTap:\(\)=>\{this\.onBuy\(\)/);
});
