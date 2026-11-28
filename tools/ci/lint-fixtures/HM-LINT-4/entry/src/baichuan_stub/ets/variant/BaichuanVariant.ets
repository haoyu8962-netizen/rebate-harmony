// 反例 2（HM-17，D10-3742 Q2）：文件名同是 BaichuanVariant.ets，但不在放行的完整路径里（这里是桩目录）。
// 放行按完整仓库相对路径，不按文件名：第 12 行必须报 HM-LINT-4（tools/ci/hm17/test_hm17.py 核对文件与行号）。
declare class Alibc {
  static init(option: object): Promise<boolean>;
}

declare class AlibcModule {
  readonly Alibc: typeof Alibc;
}

export async function initQualified(ns: AlibcModule): Promise<boolean> {
  return await ns.Alibc.init({});
}
