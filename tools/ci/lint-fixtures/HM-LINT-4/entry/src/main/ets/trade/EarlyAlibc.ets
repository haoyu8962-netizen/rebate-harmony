// 反例 1（HM-17，D10-3742 Q2）：放行文件以外写 Alibc.init(。裸写（第 12 行）和经模块对象限定（第 16 行）都必须报 HM-LINT-4
// （tools/ci/hm17/test_hm17.py 核对文件与行号）。
declare class Alibc {
  static init(option: object): Promise<boolean>;
}

declare class AlibcModule {
  readonly Alibc: typeof Alibc;
}

export function bootBare(): Promise<boolean> {
  return Alibc.init({});
}

export async function bootQualified(ns: AlibcModule): Promise<boolean> {
  return await ns.Alibc.init({});
}
