// FU-HM-PDD-INSTALLED（D10-2818）：安装检测接上生成的查询表（BR-ATTR-27 ①、G05）。
// InstalledState.detect(table, platform, canOpen)：table 是 generated AppQueries.HARMONY_SCHEMES 的同形状注入表，
// canOpen 是 bundleManager.canOpenLink 的替身。
// - 表里有拼多多 scheme：canOpenLink 可打开 → true，明确不可打开 → false；抛异常（17700055 / 17700056）→ unknown；
// - 空表 / 表里没有该平台 → unknown，且不调 canOpenLink；
// - 当前锁定快照（三家 candidate）生成的 AppQueries.HARMONY_SCHEMES 为空 → 三家都是 unknown（行为零变化）。
// 接入：List.test.ets 导入并调用 pddInstalledTest()。
import { describe, it, expect } from '@ohos/hypium';
import { AppQueries } from 'generated';
import { InstalledState } from '../../Index';

class FakeCanOpen {
  readonly links: string[] = [];
  private readonly answer: Map<string, boolean | null> = new Map<string, boolean | null>();

  /** link → true / false；null = 抛异常（模拟 17700056 漏声明）。没登记的 link 也抛异常。 */
  on(link: string, v: boolean | null): FakeCanOpen {
    this.answer.set(link, v);
    return this;
  }

  fn(): (link: string) => boolean {
    return (link: string): boolean => {
      this.links.push(link);
      const v: boolean | null | undefined = this.answer.get(link);
      if (v === undefined || v === null) {
        throw new Error('17700056');
      }
      return v;
    };
  }
}

function pddTable(): Record<string, string[]> {
  const table: Record<string, string[]> = {};
  table['pdd'] = ['pinduoduo'];
  return table;
}

export default function pddInstalledTest() {
  describe('FuHmPddInstalled', () => {
    it('pdd_scheme_openable_is_true', 0, () => {
      const fake: FakeCanOpen = new FakeCanOpen().on('pinduoduo://', true);
      expect(InstalledState.detect(pddTable(), 'pdd', fake.fn())).assertEqual(InstalledState.TRUE);
      expect(fake.links.join(',')).assertEqual('pinduoduo://');
    });

    it('pdd_scheme_not_openable_is_false', 0, () => {
      const fake: FakeCanOpen = new FakeCanOpen().on('pinduoduo://', false);
      expect(InstalledState.detect(pddTable(), 'pdd', fake.fn())).assertEqual(InstalledState.FALSE);
    });

    it('pdd_scheme_throws_is_unknown_not_false', 0, () => {
      const fake: FakeCanOpen = new FakeCanOpen().on('pinduoduo://', null);
      expect(InstalledState.detect(pddTable(), 'pdd', fake.fn())).assertEqual(InstalledState.UNKNOWN);
    });

    it('any_scheme_true_wins_false_only_when_all_false', 0, () => {
      const table: Record<string, string[]> = {};
      table['pdd'] = ['a', 'b'];
      const oneTrue: FakeCanOpen = new FakeCanOpen().on('a://', null).on('b://', true);
      expect(InstalledState.detect(table, 'pdd', oneTrue.fn())).assertEqual(InstalledState.TRUE);
      const allFalse: FakeCanOpen = new FakeCanOpen().on('a://', false).on('b://', false);
      expect(InstalledState.detect(table, 'pdd', allFalse.fn())).assertEqual(InstalledState.FALSE);
      const falseAndThrow: FakeCanOpen = new FakeCanOpen().on('a://', false).on('b://', null);
      expect(InstalledState.detect(table, 'pdd', falseAndThrow.fn())).assertEqual(InstalledState.UNKNOWN);
    });

    it('empty_table_or_missing_platform_is_unknown_without_query', 0, () => {
      const fake: FakeCanOpen = new FakeCanOpen().on('pinduoduo://', true);
      const empty: Record<string, string[]> = {};
      expect(InstalledState.detect(empty, 'pdd', fake.fn())).assertEqual(InstalledState.UNKNOWN);
      expect(InstalledState.detect(pddTable(), 'taobao', fake.fn())).assertEqual(InstalledState.UNKNOWN);
      const blank: Record<string, string[]> = {};
      blank['pdd'] = [];
      expect(InstalledState.detect(blank, 'pdd', fake.fn())).assertEqual(InstalledState.UNKNOWN);
      expect(fake.links.length).assertEqual(0);
    });

    it('locked_snapshot_generates_no_queries_all_unknown', 0, () => {
      expect(Object.keys(AppQueries.HARMONY_SCHEMES).length).assertEqual(0);
      const fake: FakeCanOpen = new FakeCanOpen().on('pinduoduo://', true);
      for (const platform of ['taobao', 'jd', 'pdd']) {
        expect(InstalledState.detect(AppQueries.HARMONY_SCHEMES, platform, fake.fn())).assertEqual(InstalledState.UNKNOWN);
      }
      expect(fake.links.length).assertEqual(0);
    });
  });
}
