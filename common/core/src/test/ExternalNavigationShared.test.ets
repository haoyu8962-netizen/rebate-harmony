// 三端共用的第三方页导航向量（specs/external-navigation.vectors.json，原样拷自 rebate-platform）里，ExternalNavPolicy 的两个判定函数
// 能表达的用例。notice 与 parse_url 不在返回值里，不比。
// 不跑的用例都在 INEXPRESSIBLE 与 NORMALISATION_CASES 里具名列出并逐条复核，条数固定，不静默跳过。
import { describe, expect, it } from '@ohos/hypium';
import { EXTERNAL_NAVIGATION_VECTORS_JSON } from './ExternalNavigationVectorsData';
import { ExternalNavPolicy } from '../main/ets/bridge/Bridge';

interface Switches {
  union_host_block: boolean | null;
  product_intercept: boolean | null;
}

interface NavigationExpected {
  action: string;
  table_used: string;
}

interface NavigationCase {
  note: string;
  url: string;
  frame: string;
  switches: Switches;
  basic_mode: boolean;
  download: boolean;
  tables: string[];
  expected: NavigationExpected;
}

interface BrowserExpected {
  can_open_in_browser: boolean;
}

interface BrowserCase {
  note: string;
  url: string;
  tables: string[];
  expected: BrowserExpected;
}

interface RuleTables {
  current: Object;
  last_good: Object;
  bundled: Object;
}

interface NavigationVectors {
  rule_tables: RuleTables;
  navigation_cases: NavigationCase[];
  open_in_browser_cases: BrowserCase[];
}

/** 一条具名跳过：备注的开头 + 缺的输入或去向。 */
interface Skipped {
  note: string;
  value: string;
}

const SWITCHES: string = '开关不是默认值';
const BASIC_MODE: string = '基本模式';
const DOWNLOAD: string = '下载';
const FRAMES: string[] = ['initial', 'main', 'subframe', 'new_window'];

/** 需要签名以外的输入（由容器接线另判）：value 是缺的输入。 */
const INEXPRESSIBLE: Skipped[] = [
  { note: 'product_intercept off: product page is blocked', value: SWITCHES },
  { note: 'basic mode: no parsing', value: BASIC_MODE },
  { note: 'union_host_block unreadable', value: SWITCHES },
  { note: 'union_host_block off (only after option B)', value: SWITCHES },
  { note: 'union_host_block off governs only', value: SWITCHES },
  { note: 'both switches off', value: SWITCHES },
  { note: 'basic mode new window', value: BASIC_MODE },
  { note: 'download response on an allowed page', value: DOWNLOAD },
  { note: 'download from a platform domain', value: DOWNLOAD },
  { note: 'download from a malformed https URL', value: DOWNLOAD },
  { note: 'blob: download', value: DOWNLOAD },
  { note: 'data: download', value: DOWNLOAD }
];

/** URL 规范化由各端现行实现决定，不在本次写法统一的范围；这里按备注开头列出，value 是去向。 */
const NORMALISATION_CASES: Skipped[] = [
  { note: 'user info in the URL', value: 'block' },
  { note: 'user info on a brand host', value: 'block' },
  { note: 'invalid port', value: 'block' }
];

/** 向量的动作 → 客户端的去向。 */
function clientAction(action: string): string {
  switch (action) {
    case 'allow':
      return 'load';
    case 'parse':
      return 'to_native_product';
    case 'block':
      return 'block';
    case 'cancel':
      return 'cancel_report';
    default:
      throw new Error('不认识的动作 ' + action);
  }
}

/** 判定函数的签名里没有的输入；都是默认值时为空串。 */
function missingInput(row: NavigationCase): string {
  if (row.download) {
    return DOWNLOAD;
  }
  if (row.basic_mode) {
    return BASIC_MODE;
  }
  return row.switches.union_host_block === true && row.switches.product_intercept === true ? '' : SWITCHES;
}

/** 用例声明了哪几层就给第一层；只剩包内快照时传 null，由被测策略自行回落。 */
function current(root: NavigationVectors, tables: string[]): string | null {
  switch (tables[0]) {
    case 'current':
      return JSON.stringify(root.rule_tables.current);
    case 'last_good':
      return JSON.stringify(root.rule_tables.last_good);
    case 'bundled':
      return null;
    default:
      throw new Error('不认识的规则表 ' + tables[0]);
  }
}

/** 按备注的开头找用例，必须恰好一条。 */
function named(root: NavigationVectors, note: string): NavigationCase {
  const found: NavigationCase[] =
    root.navigation_cases.filter((row: NavigationCase): boolean => row.note.startsWith(note));
  if (found.length !== 1) {
    throw new Error('备注以「' + note + '」开头的用例有 ' + found.length + ' 条');
  }
  return found[0];
}

export default function externalNavigationSharedTest(): void {
  describe('ExternalNavigationShared', () => {
    const root: NavigationVectors = JSON.parse(EXTERNAL_NAVIGATION_VECTORS_JSON) as NavigationVectors;
    const policy: ExternalNavPolicy = new ExternalNavPolicy(JSON.stringify(root.rule_tables.bundled));

    const decide = (row: NavigationCase): string => {
      if (FRAMES.indexOf(row.frame) < 0) {
        throw new Error('不认识的框架 ' + row.frame);
      }
      return policy.decide(row.url, row.frame !== 'subframe', row.frame === 'new_window', current(root, row.tables))
        .actionRaw;
    };

    it('every_expressible_navigation_case_matches', 0, () => {
      expect(root.navigation_cases.length).assertEqual(54);
      const skipped: string[] = INEXPRESSIBLE.concat(NORMALISATION_CASES)
        .map((skip: Skipped): string => named(root, skip.note).note);
      expect(skipped.length).assertEqual(15);
      const run: NavigationCase[] =
        root.navigation_cases.filter((row: NavigationCase): boolean => skipped.indexOf(row.note) < 0);
      expect(run.length).assertEqual(39);
      const wrong: string[] = [];
      for (const row of run) {
        const actual: string = decide(row);
        if (actual !== clientAction(row.expected.action) || row.tables[0] !== row.expected.table_used) {
          wrong.push(row.note + ' = ' + actual);
        }
      }
      expect(wrong.join('\n')).assertEqual('');
    });

    // 清单里的每一条确实带着判定函数没有的输入，且没有漏列。
    it('inexpressible_cases_really_need_inputs_outside_the_signature', 0, () => {
      for (const skip of INEXPRESSIBLE) {
        expect(skip.note + ' = ' + missingInput(named(root, skip.note))).assertEqual(skip.note + ' = ' + skip.value);
      }
      expect(root.navigation_cases.filter((row: NavigationCase): boolean => missingInput(row) !== '').length)
        .assertEqual(INEXPRESSIBLE.length);
    });

    // 按现行 URL 规范化逐条核对；清单须与向量保持同步。
    it('normalisation_cases_follow_the_listed_actions', 0, () => {
      for (const skip of NORMALISATION_CASES) {
        const row: NavigationCase = named(root, skip.note);
        expect(skip.note + ' = ' + decide(row)).assertEqual(skip.note + ' = ' + skip.value);
        expect(clientAction(row.expected.action) !== skip.value).assertTrue();
      }
    });

    it('open_in_browser_cases_match', 0, () => {
      expect(root.open_in_browser_cases.length).assertEqual(9);
      const wrong: string[] = [];
      for (const row of root.open_in_browser_cases) {
        if (policy.canOpenInBrowser(row.url, current(root, row.tables)) !== row.expected.can_open_in_browser) {
          wrong.push(row.note);
        }
      }
      expect(wrong.join('\n')).assertEqual('');
    });
  });
}
