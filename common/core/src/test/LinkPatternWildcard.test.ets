// 统一规则写法的解释：path_patterns 是通配符，不是正则（specs/link-patterns.yaml 文件头）。两个星号匹配任意字符（含斜杠与换行），
// 一个星号匹配不含斜杠的任意字符，其余按字面、区分大小写，整条路径匹配。用例全在 specs/link-pattern-vectors.json，三端同一份。
import { describe, expect, it } from '@ohos/hypium';
import { LINK_PATTERN_VECTORS_JSON } from './LinkPatternVectorsData';
import { ExternalNavPolicy, LinkRuleTable, NormalizedHttpsUrl } from '../main/ets/bridge/Bridge';
import { ConfigResolver } from '../main/ets/clientcore/ConfigResolver';

interface PatternCase {
  name: string;
  pattern: string;
  path: string;
  match: boolean;
}

interface UrlCase {
  name: string;
  url: string;
  table: string;
  categories: string[];
  action: string;
}

interface RealTable {
  version: string;
  rules: Object[];
}

interface SupplementTable {
  note: string;
  table: Object;
}

interface SupplementTables {
  jd_mobile_product: SupplementTable;
}

interface LinkPatternVectors {
  real_table: RealTable;
  supplement_tables: SupplementTables;
  pattern_cases: PatternCase[];
  invalid_patterns: (Object | null)[];
  valid_patterns: string[];
  url_cases: UrlCase[];
}

const HOST: string = 'item.example.test';
/** 包内表替身里唯一的平台域名，当前表里没有，用来分辨这次判定用的是哪一层。 */
const BUNDLED_HOST: string = 'bundled-only.example.test';
const CATEGORIES: string[] = ['product', 'promo', 'union_host'];
const PATH_CATEGORIES: string[] = ['product', 'promo'];

function vectors(): LinkPatternVectors {
  return JSON.parse(LINK_PATTERN_VECTORS_JSON) as LinkPatternVectors;
}

/** 一条规则的 JSON；patterns 每项是模式的 JSON 文本。 */
function rule(category: string, host: string, patterns: string[]): string {
  return '{"platform":"taobao","category":"' + category + '","hosts":["' + host + '"],"path_patterns":[' +
    patterns.join(',') + ']}';
}

function table(version: string, rules: string[]): string {
  return '{"version":"' + version + '","rules":[' + rules.join(',') + ']}';
}

/** 一层配置。 */
function layer(patterns: string): string {
  return '{"link_patterns":' + patterns + '}';
}

/** 结果与 JSON 文本表示同一张表（取层结果由 JSON.stringify 重新写出）。 */
function same(text: string): string {
  return JSON.stringify(JSON.parse(text));
}

function named(root: LinkPatternVectors, name: string): string {
  if (name === 'real_table') {
    return JSON.stringify(root.real_table);
  }
  if (name === 'jd_mobile_product') {
    return JSON.stringify(root.supplement_tables.jd_mobile_product.table);
  }
  throw new Error('不认识的规则表 ' + name);
}

/** 命中的全部类别（按 CATEGORIES 的顺序，逗号相连）；地址或规则表不可用时为说明文字。 */
function hitCategories(url: string, patterns: string): string {
  const target: NormalizedHttpsUrl | null = NormalizedHttpsUrl.parse(url);
  const parsed: LinkRuleTable | null = LinkRuleTable.parse(patterns);
  if (target === null || parsed === null) {
    return target === null ? '地址解析不了' : '规则表不合格';
  }
  return CATEGORIES.filter((category: string): boolean => parsed.matchUrl(target, [category]) !== null).join(',');
}

export default function linkPatternWildcardTest(): void {
  describe('LinkPatternWildcard', () => {
    const root: LinkPatternVectors = vectors();
    const bundled: string = table('bundled', [rule('union_host', BUNDLED_HOST, [])]);
    const policy: ExternalNavPolicy = new ExternalNavPolicy(bundled);

    it('vector_file_has_all_cases', 0, () => {
      expect(root.pattern_cases.length).assertEqual(99);
      expect(root.invalid_patterns.length).assertEqual(41);
      expect(root.valid_patterns.length).assertEqual(26);
      expect(root.url_cases.length).assertEqual(43);
    });

    it('path_patterns_are_wildcards_matched_against_the_whole_path', 0, () => {
      const wrong: string[] = [];
      for (const category of PATH_CATEGORIES) {
        for (const row of root.pattern_cases) {
          const parsed: LinkRuleTable | null =
            LinkRuleTable.parse(table('t', [rule(category, HOST, [JSON.stringify(row.pattern)])]));
          if (parsed === null || (parsed.firstMatch(HOST, row.path, [category]) !== null) !== row.match) {
            wrong.push(category + ' ' + row.name);
          }
        }
      }
      expect(wrong.join('\n')).assertEqual('');
    });

    // 任何一条模式不合格，整张表都算坏表；union_host 的模式不参与匹配，但写了也要合格。取层时同一条件，回落到下一层。
    it('any_invalid_pattern_makes_the_whole_table_bad_and_falls_back', 0, () => {
      const wrong: string[] = [];
      for (const category of CATEGORIES) {
        const lkg: string = table('lkg', [rule(category, HOST, ['"/lkg/**"'])]);
        for (const pattern of root.invalid_patterns) {
          const label: string = category + ' ' + JSON.stringify(pattern);
          const bad: string = table('bad',
            [rule('union_host', 'good.example.test', []), rule(category, HOST, ['"/ok"', JSON.stringify(pattern)])]);
          if (LinkRuleTable.parse(bad) !== null) {
            wrong.push('parse ' + label);
          }
          if (ConfigResolver.linkPatterns(layer(bad), layer(lkg), layer(bundled)) !== same(lkg)) {
            wrong.push('lkg ' + label);
          }
          if (ConfigResolver.linkPatterns(layer(bad), layer(bad), layer(bundled)) !== same(bundled)) {
            wrong.push('bundled ' + label);
          }
          if (ConfigResolver.linkPatterns(layer(bad), null, layer(bad)) !== null) {
            wrong.push('none ' + label);
          }
        }
      }
      expect(wrong.join('\n')).assertEqual('');
    });

    it('valid_patterns_keep_the_current_layer', 0, () => {
      const wrong: string[] = [];
      for (const category of CATEGORIES) {
        for (const pattern of root.valid_patterns) {
          const good: string = table('current', [rule(category, HOST, [JSON.stringify(pattern)])]);
          if (LinkRuleTable.parse(good) === null
            || ConfigResolver.linkPatterns(layer(good), null, layer(bundled)) !== same(good)) {
            wrong.push(category + ' ' + pattern);
          }
        }
      }
      expect(wrong.join('\n')).assertEqual('');
    });

    it('a_table_with_an_invalid_pattern_is_not_merged_with_the_bundled_table', 0, () => {
      const bad: string = table('bad', [rule('union_host', HOST, []), rule('product', HOST, ['"^/item$"'])]);
      expect(policy.decide('https://' + BUNDLED_HOST + '/', true, false, bad).actionRaw).assertEqual('block');
      expect(policy.decide('https://' + HOST + '/item', true, false, bad).actionRaw).assertEqual('load');
    });

    // 真实规则表整表可用：取当前层，不回落到上一次成功或包内表。
    it('the_real_table_is_accepted_and_used_as_the_current_layer', 0, () => {
      const real: string = named(root, 'real_table');
      const parsed: LinkRuleTable | null = LinkRuleTable.parse(real);
      expect(parsed === null ? 0 : parsed.rules.length).assertEqual(root.real_table.rules.length);
      const lkg: string = table('lkg', [rule('product', HOST, ['"/item.htm"'])]);
      expect(ConfigResolver.linkPatterns(layer(real), layer(lkg), layer(bundled))).assertEqual(same(real));
      const url: string = 'https://' + BUNDLED_HOST + '/';
      expect(policy.decide(url, true, false, real).actionRaw).assertEqual('load');
      expect(policy.decide(url, true, false, null).actionRaw).assertEqual('block');
    });

    it('url_cases_hit_the_expected_categories', 0, () => {
      const wrong: string[] = [];
      for (const row of root.url_cases) {
        const patterns: string = named(root, row.table);
        const expected: string =
          CATEGORIES.filter((category: string): boolean => row.categories.indexOf(category) >= 0).join(',');
        const actual: string = hitCategories(row.url, patterns);
        if (actual !== expected) {
          wrong.push(row.name + '：类别 ' + actual);
        }
        const action: string = policy.decide(row.url, true, false, patterns).actionRaw;
        if (action !== row.action) {
          wrong.push(row.name + '：去向 ' + action);
        }
        if (policy.canOpenInBrowser(row.url, patterns) !== (row.categories.length === 0)) {
          wrong.push(row.name + '：系统浏览器出口');
        }
      }
      expect(wrong.join('\n')).assertEqual('');
    });

    // product、promo 的 path_patterns 为空数组时仍是整域命中。
    it('empty_path_patterns_still_mean_the_whole_host', 0, () => {
      for (const category of PATH_CATEGORIES) {
        expect(hitCategories('https://' + HOST + '/any/path', table('t', [rule(category, HOST, [])])))
          .assertEqual(category);
      }
    });
  });
}
